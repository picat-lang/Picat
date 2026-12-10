/* picatDebugSession.js -- a minimal inline Debug Adapter Protocol
   session for Picat.  VS Code speaks DAP to this object (registered
   via a DebugAdapterDescriptorFactory returning a
   DebugAdapterInlineImplementation), so Picat appears as a runner and
   a debugger type in the Run and Debug view, with launch
   configurations for the runtime arguments.

   Behavior:
   - launch: resolve the runtime (the pure resolveLaunch in
     picatLaunch.js: native picat, or the bundled webassembly runtime
     through runner-wasm.js), spawn it, and stream stdout/stderr as DAP
     output events into the debug console;
   - while debugging (the native runtime started with -d), the debug
     console's REPL is piped to the tracer's stdin: typing a tracer
     command (c, l, s, r, a) or any term runs it in the tracer, and the
     tracer's answers come back as output events -- that is the
     variable inspection of a trace stop;
   - breakpoints are accepted but not mapped (compiled clauses carry no
     line info): the tracer's spy (spy/1) is the breakpoint mechanism;
   - Run Without Debugging (noDebug) runs the program plainly. */
'use strict';

const vscode = require('vscode');
const path = require('path');
const cp = require('child_process');
const fs = require('fs');
const { resolveLaunch, gateStack } = require('./picatLaunch');
const os = require('os');

class PicatDebugSession {
  constructor() {
    this.child = null;
    this.seq = 1;
    this._emitter = new vscode.EventEmitter();
    this.onDidSendMessage = this._emitter.event;
  }

  /* ---- the DAP plumbing ------------------------------------------------ */
  _fire(msg) { msg.seq = this.seq++; this._emitter.fire(msg); }
  /* DAP events carry their fields nested under "body" */
  _event(name, body) {
    this._fire(body
      ? { type: 'event', seq: 0, event: name, body: body }
      : { type: 'event', seq: 0, event: name });
  }
  _ok(request, body) {
    this._fire({ type: 'response', seq: 0, request_seq: request.seq,
                 success: true, command: request.command, body: body || {} });
  }
  _err(request, message) {
    this._fire({ type: 'response', seq: 0, request_seq: request.seq,
                 success: false, command: request.command, message: message });
  }

  handleMessage(message) {
    if (message.type !== 'request') return;
    switch (message.command) {
      case 'initialize':
        this._ok(message, { capabilities: {
          supportsConfigurationDoneRequestHandling: true,
          supportsTerminateRequest: true
        } });
        break;
      case 'launch': this._launch(message); break;
      case 'setBreakpoints':
        this._ok(message, { breakpoints:
          ((message.arguments && message.arguments.breakpoints) || [])
            .map((b) => ({ verified: false, line: b.line,
                           message: 'not mapped: use the tracer spy (spy/1)' })) });
        break;
      case 'configurationDone': this._ok(message, {}); break;
      case 'threads': this._ok(message, { threads: [{ id: 1, name: 'picat' }] }); break;
      case 'stackTrace': this._ok(message, { stackFrames: [], totalFrames: 0 }); break;
      case 'evaluate': this._evaluate(message); break;
      case 'terminate': this._kill(); this._ok(message, {}); break;
      case 'disconnect':
        this._kill(); this._ok(message, {});
        this._event('terminated', {});
        break;
      default: this._err(message, 'not supported');
    }
  }

  /* ---- launch ----------------------------------------------------------- */
  _launch(request) {
    const config = request.arguments || {};
    const settings = vscode.workspace.getConfiguration('picat');
    const cfg = vscode.workspace.getConfiguration('picat');
    const res = resolveLaunch(config, {
      which: () => whichPicat(),
      settings: (k) => (k === 'stackSize'
        ? gateStack(cfg.get('stackSize', 1234567890), os.totalmem())
        : cfg.get(k)),
      dist: () => wasmDist(),
      runnerPath: () => path.join(__dirname, 'runner-wasm.js')
    });
    if (res.error) {
      this._event('output', { category: 'console', output: 'Picat: ' + res.error + '\n' });
      this._event('terminated', {});
      this._err(request, res.error);
      return;
    }
    if (res.warn) {
      this._event('output', { category: 'console', output: 'Picat: ' + res.warn + '\n' });
    }
    const env = Object.assign({}, process.env, res.env);
    if (res.kind === 'native') {
      this.child = cp.spawn(res.cmd, res.argv,
                            { env: env, cwd: cwdFor(config.program) });
    } else {
      this.child = cp.spawn(process.execPath,
        [res.runner].concat(res.argv),
        { env: Object.assign(env, { ELECTRON_RUN_AS_NODE: '1' }),
          cwd: cwdFor(config.program) });
    }
    this._event('process', { name: res.kind + ' picat', isLocalProcess: true,
                             systemProcessId: this.child.pid });
    this.child.stdout.on('data', (d) =>
      this._event('output', { category: 'stdout', output: d.toString() }));
    this.child.stderr.on('data', (d) =>
      this._event('output', { category: 'stderr', output: d.toString() }));
    this.child.on('error', (e) => {
      this._event('output', { category: 'console', output: 'Picat: ' + e.message + '\n' });
    });
    this.child.on('close', (code) => {
      this._event('exited', { exitCode: code });
      this._event('terminated', {});
      this.child = null;
    });
    this._ok(request, {});
  }

  /* ---- the debug console REPL: pipe to the tracer's stdin --------------- */
  _evaluate(request) {
    const expr = request.arguments ? request.arguments.expression : '';
    if (this.child && this.child.stdin && this.child.stdin.writable) {
      this.child.stdin.write(expr.replace(/\\n$/, '') + '\n');
      this._ok(request, { result: '', variablesReference: 0 });
    } else {
      this._ok(request, { result: '(no running picat)', variablesReference: 0 });
    }
  }

  _kill() {
    if (this.child) {
      try { this.child.kill(); } catch (e) { /* already gone */ }
      this.child = null;
    }
  }

  dispose() { this._kill(); this._emitter.dispose(); }
}

function whichPicat() {
  const cmd = process.platform === 'win32' ? 'where' : 'which';
  try {
    const out = cp.execSync(cmd + ' picat 2>/dev/null || true',
                            { shell: process.platform === 'win32' ? undefined : '/bin/bash' });
    const line = out.toString().trim().split(/\r?\n/)[0];
    return line || null;
  } catch (e) {
    return null;
  }
}

/* the run's working directory: the file's own folder, exactly like
   the native CLI run from that folder (so a relative CLI argument and
   the program's relative file predicates resolve against the folder
   the file lives in) */
function cwdFor(file) {
  return path.dirname(file);
}

function wasmDist() {
  const p = vscode.workspace.getConfiguration('picat').get('wasmDistPath', '');
  if (p && fs.existsSync(path.join(p, 'picat.js'))) return p;
  const here = path.join(__dirname, '..', 'vendor');
  if (fs.existsSync(path.join(here, 'picat.js'))) return here;
  return null;
}

module.exports = { PicatDebugSession };
