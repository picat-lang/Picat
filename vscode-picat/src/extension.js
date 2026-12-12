/* Picat extension: editing and running Picat code.
   - The tab completion is the engine shared with the webasm
     playground (webasm/browser/completion.js, copied into vendor/ by
     the extension's make): the same pools, the same four contexts
     (plain / import / module-qualified / object-dot method), the same
     candidate logic.  Tab cycling comes from VS Code's
     editor.tabCompletion setting, contributed "on" for .pi files.
     Every module completes from its own source scan: the workspace
     .pi files at any depth (the user's own libraries), PICATPATH, and
     the lib2/lib dirs next to the picat binary; a few core libs are
     also curated in the engine for the no-binary case.
   - The runtime: a native `picat` on the PATH (main or experimental)
     runs the active file as a child process when present; otherwise
     the bundled webassembly runtime (vendor/picat.js + picat.wasm +
     picat.data) runs it in a node child, driven by runner-wasm.js
     with the same protocol the browser page uses. */
'use strict';

const vscode = require('vscode');
const path = require('path');
const fs = require('fs');
const cp = require('child_process');
const os = require('os');
const watches = require('./watches');
const { stackArgs, gateStack } = require('./picatLaunch');
const { PicatDebugSession } = require('./picatDebugSession');

let out = null;        /* the "Picat" output channel */
let status = null;     /* the status bar item */
let runtime = null;    /* { kind: 'native', cmd, version } | { kind: 'wasm' } */
let engine = null;     /* the shared completion engine */
let wsPiFiles = [];    /* workspace + standard-library .pi basenames */
let piSourceMap = {};  /* .pi basename -> full path (the source scan) */

function activate(context) {
  out = vscode.window.createOutputChannel('Picat');
  status = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 60);
  status.command = 'picat.selectRuntime';
  context.subscriptions.push(out, status);

  engine = loadEngine();
  refreshPiFiles();

  context.subscriptions.push(
    vscode.languages.registerCompletionItemProvider(
      { language: 'picat' }, complete, '.'));

  context.subscriptions.push(
    vscode.commands.registerCommand('picat.run', runFile),
    vscode.commands.registerCommand('picat.debugFile', debugFile),
    vscode.commands.registerCommand('picat.showOutput', () => out.show(true)),
    vscode.commands.registerCommand('picat.selectRuntime', selectRuntime),
    vscode.commands.registerCommand('picat.addWatch', addWatch),
    vscode.commands.registerCommand('picat.toggleWatches', toggleWatchesCmd));

  context.subscriptions.push(vscode.workspace.onDidChangeWorkspaceFolders(refreshPiFiles));

  /* the Run and Debug registration: Picat as a runner and a debugger
     type, with launch configurations for the runtime arguments */
  context.subscriptions.push(vscode.debug.registerDebugAdapterDescriptorFactory('picat', {
    createDebugAdapterDescriptor(session) {
      return new vscode.DebugAdapterInlineImplementation(new PicatDebugSession());
    }
  }));

  detectRuntime();
}

function deactivate() {}

/* ---- the shared completion engine ------------------------------------ */

function loadEngine() {
  try {
    return require(path.join(__dirname, '..', 'vendor', 'completion.js'));
  } catch (e) {
    try {
      /* dev mode: the repo checkout next to the extension folder */
      return require(path.join(__dirname, '..', '..', 'webasm',
                               'browser', 'completion.js'));
    } catch (e2) {
      vscode.window.showErrorMessage(
        'Picat: the completion engine is missing. Run `make` in the ' +
        'vscode-picat folder (it copies webasm/browser/completion.js ' +
        'into vendor/).');
      return null;
    }
  }
}

/* the standard-library dirs: PICATPATH, plus the dirs next to the
   picat binary -- the symlink is FOLLOWED first (which picat often
   returns a link, e.g. ~/bin/picat -> .../emu/picat, and the lib2/lib
   dirs sit next to the REAL binary).  The repo layout emu/picat with
   lib2/ and lib/ as siblings; the release layout bin/picat with lib2/
   one level up.  Every module in them completes from its own source
   scan. */
function picatLibDirs() {
  const dirs = [];
  const pp = process.env.PICATPATH;
  if (pp) {
    pp.split(path.delimiter).forEach((d) => {
      if (d) { try { if (fs.statSync(d).isDirectory()) dirs.push(d); } catch (e) { /* absent */ } }
    });
  }
  if (runtime && runtime.kind === 'native' && runtime.cmd) {
    /* follow the symlink: `which picat` often returns a link (e.g.
       ~/bin/picat -> .../emu/picat), and the lib2/lib dirs sit next
       to the REAL binary, not next to the link */
    let real = runtime.cmd;
    try { real = fs.realpathSync(runtime.cmd); } catch (e) { /* keep the raw path */ }
    const bin = path.dirname(real);
    [path.join(bin, '..', 'lib2'), path.join(bin, '..', 'lib'),
     path.join(bin, 'lib2'), path.join(bin, 'lib')].forEach((d) => {
      try { if (fs.statSync(d).isDirectory()) dirs.push(d); } catch (e) { /* absent */ }
    });
  }
  return dirs;
}

/* the workspace .pi files at ANY depth (the user's own libraries) plus
   the standard-library modules: their basenames feed the
   importable-modules completion and their full paths the source scan */
function refreshPiFiles() {
  const folders = vscode.workspace.workspaceFolders;
  if (!folders || !folders.length) { wsPiFiles = []; piSourceMap = {}; return; }
  vscode.workspace.findFiles('**/*.pi', null, 500).then((uris) => {
    wsPiFiles = [];
    piSourceMap = {};
    uris.forEach((u) => {
      const b = path.basename(u.fsPath);
      wsPiFiles.push(b);
      if (!piSourceMap[b]) piSourceMap[b] = u.fsPath;
    });
    picatLibDirs().forEach((d) => {
      try {
        fs.readdirSync(d).forEach((f) => {
          if (f.endsWith('.pi')) {
            wsPiFiles.push(f);
            if (!piSourceMap[f]) piSourceMap[f] = path.join(d, f);
          }
        });
      } catch (e) { /* the dir is absent */ }
    });
  }, () => { wsPiFiles = []; piSourceMap = {}; });
}

/* the engine contract: readSource('/' + mod + '.pi') -> source or null
   (the engine passes the module's FILE PATH, leading slash included);
   the source comes from the cached workspace/standard-library paths */
function readModuleSource(p) {
  const name = p.replace(/^\//, '');
  const full = piSourceMap[name];
  if (full) {
    try { return fs.readFileSync(full, 'utf8'); } catch (e) { /* stale */ }
  }
  return null;
}

/* where a completed name is defined: the module's cached source path and
   the line of its first definition clause.  The resolution follows the ?
   help in the CLI line editor (helpline.c): a qualified name comes from
   the module's own source, a plain name from the first of the buffer's
   imported modules whose source defines the head.  null when nothing is
   found (a language keyword, a buffer word). */
function definitionOf(name, mod) {
  if (!mod) return null;
  const full = piSourceMap[mod + '.pi'];
  if (!full) return null;
  let src;
  try { src = fs.readFileSync(full, 'utf8'); } catch (e) { return null; }
  /* [ \t]* not \s*: the match must not cross a line (a blank line in
     front of the clause would land the jump one line early) */
  const m = new RegExp('^[ \\t]*' + name + '[ \\t]*[\\(=]', 'm').exec(src);
  if (!m) return null;
  return { path: full, line: src.slice(0, m.index).split('\n').length - 1 };
}

function jumpTarget(name, ctx, text, mods) {
  if (ctx.kind === 'qualified') return definitionOf(name, ctx.mod);
  if (ctx.kind === 'import') {
    const full = piSourceMap[name + '.pi'];
    return full ? { path: full, line: 0 } : null;
  }
  /* a method call: no unambiguous source (the METHOD_POOL heads are
     compiled-in, bp's cpreds have no .pi file) */
  if (ctx.kind !== 'plain') return null;
  const ire = /^\s*import\s+([A-Za-z_]\w*)\s*\./gm;
  let im;
  while ((im = ire.exec(text))) {
    if (mods.indexOf(im[1]) < 0) continue;
    const loc = definitionOf(name, im[1]);
    if (loc) return loc;
  }
  return null;
}

const complete = {
  provideCompletionItems(document, position) {
    if (!engine) return [];
    const text = document.getText();
    const offset = document.offsetAt(position);
    const word = engine.wordAtCaret(text, offset);
    if (!word.prefix) return [];
    const mods = engine.importableModules(text, wsPiFiles);
    const ctx = engine.completionContext(text, word.start, mods);
    const cands = engine.candidatesFor(text, word.prefix, ctx, {
      mode: 'src',
      moduleNames: mods,
      readSource: readModuleSource
    });
    return cands.map((name) => {
      const item = new vscode.CompletionItem(
        name, vscode.CompletionItemKind.Function);
      /* the jump to the source: VS Code runs the command after the item
         is accepted, opening the module at its definition line */
      const loc = jumpTarget(name, ctx, text, mods);
      if (loc) {
        item.command = {
          command: 'vscode.open',
          arguments: [vscode.Uri.file(loc.path),
                      { selection: new vscode.Range(loc.line, 0, loc.line, 0) }],
          title: 'jump to the source'
        };
      }
      return item;
    });
  }
};

/* ---- the runtime ------------------------------------------------------ */

function whichPicat() {
  return new Promise((resolve) => {
    const cmd = process.platform === 'win32' ? 'where' : 'which';
    cp.execFile(cmd, ['picat'], (err, stdout) => {
      if (err || !stdout.trim()) return resolve(null);
      resolve(stdout.trim().split(/\r?\n/)[0]);
    });
  });
}

function picatVersion(cmd) {
  return new Promise((resolve) => {
    cp.execFile(cmd, ['-v'], { timeout: 5000 }, (err, stdout) => {
      const line = (stdout || '').split(/\r?\n/)
        .find((l) => /^Picat/.test(l.trim()));
      resolve(line || null);
    });
  });
}

async function detectRuntime() {
  const cfg = vscode.workspace.getConfiguration('picat');
  let mode = cfg.get('runtime', 'auto');
  if (mode === 'webasm') mode = 'wasm';   /* a natural alias */
  const explicit = cfg.get('nativePath', '');
  let cmd = explicit || null;
  if (!cmd && mode !== 'wasm') cmd = await whichPicat();
  if (mode === 'wasm' || !cmd) {
    runtime = { kind: 'wasm' };
  } else {
    runtime = { kind: 'native', cmd: cmd, version: await picatVersion(cmd) };
  }
  /* the standard-library dirs depend on the resolved binary */
  refreshPiFiles();
  updateStatus();
}

function updateStatus() {
  if (runtime && runtime.kind === 'native') {
    status.text = '$(play) Picat: native';
    status.tooltip = runtime.version || runtime.cmd;
  } else {
    status.text = '$(play) Picat: webassembly';
    status.tooltip = 'the bundled webassembly runtime (no native picat on the PATH)';
  }
  status.show();
}

async function selectRuntime() {
  const cfg = vscode.workspace.getConfiguration('picat');
  const pick = await vscode.window.showQuickPick(
    ['auto', 'native', 'wasm'],
    { placeHolder: 'Picat runtime (auto prefers a native picat on the PATH)' });
  if (!pick) return;
  await cfg.update('runtime', pick, vscode.ConfigurationTarget.Global);
  await detectRuntime();
}

/* ---- run -------------------------------------------------------------- */

function shellish(a) { return /\s/.test(a) ? JSON.stringify(a) : a; }

async function runFile() {
  const ed = vscode.window.activeTextEditor;
  if (!ed || ed.document.languageId !== 'picat') {
    vscode.window.showWarningMessage('Picat: open a .pi file to run it.');
    return;
  }
  if (!runtime) await detectRuntime();
  await ed.document.save();
  const file = ed.document.uri.fsPath;
  const args = vscode.workspace.getConfiguration('picat').get('runArgs', []) || [];
  out.show(true);
  if (runtime.kind === 'native') {
    runNative([file].concat(args));
  } else {
    runWasm(file, args);
  }
}

/* the working directory of a run: the file's own folder, exactly like
   the native CLI run from that folder (so a relative CLI argument,
   e.g. "input.txt", and the program's relative file predicates
   resolve against the folder the file lives in) */
function cwdFor(file) {
  return path.dirname(file);
}

/* the output window at the START of a run: cleared by default
   (picat.clearOutputOnRun), so what is on screen is always this run's
   output; with the setting off the old behaviour stays -- every run
   appends below the previous ones */
function beginRun() {
  const cfg = vscode.workspace.getConfiguration('picat');
  if (cfg.get('clearOutputOnRun', true)) out.clear();
}

/* the -s stack argument for this run: the picat.stackSize setting (in
   cells, picat's own unit) gated by the machine's RAM -- the reservation
   is value*8 bytes and is only passed when total RAM is at least twice
   it; 0 means picat's own default (no flag) */
function stackArg() {
  const cfg = vscode.workspace.getConfiguration('picat');
  return stackArgs(gateStack(cfg.get('stackSize', 1234567890), os.totalmem()));
}

function runNative(argv) {
  beginRun();
  const t0 = Date.now();
  const cwd = cwdFor(argv[0]);
  argv = stackArg().concat(argv);
  out.appendLine('$ picat ' + argv.map(shellish).join(' '));
  const p = cp.spawn(runtime.cmd, argv, { cwd: cwd });
  p.stdout.on('data', (d) => out.append(d.toString()));
  p.stderr.on('data', (d) => out.append(d.toString()));
  p.on('error', (e) => out.appendLine('cannot run ' + runtime.cmd + ': ' + e.message));
  p.on('close', (code) => {
    out.appendLine('[finished in ' + (Date.now() - t0) + ' ms, status ' + code + ']');
  });
}

/* debugging: Picat's own tracer, started with -d, in the integrated
   terminal (interactive).  Trace traffic is stderr and the ERRHOOK
   build buffers stderr until exit, so the session sets
   PICAT_NO_ERRHOOK=1 (the capture's own opt-out).  Needs a native
   picat: the webassembly runtime has no interactive tracer. */
async function debugFile() {
  const ed = vscode.window.activeTextEditor;
  if (!ed || ed.document.languageId !== 'picat') {
    vscode.window.showWarningMessage('Picat: open a .pi file to debug it.');
    return;
  }
  if (!runtime) await detectRuntime();
  if (runtime.kind !== 'native') {
    vscode.window.showWarningMessage(
      'Picat: debugging needs a native picat on the PATH ' +
      '(the webassembly runtime has no interactive tracer).');
    return;
  }
  await ed.document.save();
  const file = ed.document.uri.fsPath;
  const term = vscode.window.createTerminal({ name: 'Picat debug' });
  term.show();
  const env = process.platform === 'win32'
    ? 'set PICAT_NO_ERRHOOK=1 && ' : 'PICAT_NO_ERRHOOK=1 ';
  term.sendText(env + shellish(runtime.cmd) + ' -d ' + shellish(file));
}

/* ---- the watch helper -------------------------------------------------
   A watch is a debug println inserted after the current line instead
   of a manually written one; the text surgery (comma rules, tags) is
   in watches.js, pure and unit-tested. */

function addWatch() {
  const ed = vscode.window.activeTextEditor;
  if (!ed || ed.document.languageId !== 'picat') {
    vscode.window.showWarningMessage('Picat: open a .pi file to add a watch.');
    return;
  }
  const sel = ed.selection;
  let term;
  if (sel.isEmpty) {
    /* the identifier under the caret */
    const text = ed.document.getText();
    const offset = ed.document.offsetAt(sel.active);
    let start = offset;
    while (start > 0 && /[A-Za-z0-9_]/.test(text.charAt(start - 1))) start--;
    term = text.slice(start, offset);
  } else {
    term = ed.document.getText(sel).replace(/\s+/g, ' ').trim();
  }
  const idx = sel.active.line;
  const lines = ed.document.getText().split(/\r?\n/);
  const res = watches.addWatch(lines, idx, term);
  if (res.error) {
    vscode.window.showWarningMessage('Picat: ' + res.error);
    return;
  }
  const cur = lines[idx];
  const newTwo = res.lines[idx] + '\n' + res.lines[idx + 1];
  ed.edit((b) => b.replace(ed.document.lineAt(idx).range, newTwo));
}

function toggleWatchesCmd() {
  const ed = vscode.window.activeTextEditor;
  if (!ed || ed.document.languageId !== 'picat') {
    vscode.window.showWarningMessage('Picat: open a .pi file to toggle watches.');
    return;
  }
  const lines = ed.document.getText().split(/\r?\n/);
  const res = watches.toggleWatches(lines);
  if (!res.n) {
    vscode.window.showInformationMessage('Picat: no watches in this file.');
    return;
  }
  ed.edit((b) => b.replace(
    new vscode.Range(ed.document.positionAt(0),
                     ed.document.positionAt(ed.document.getText().length)),
    res.lines.join('\n')));
}

/* the wasm fallback: a node child (ELECTRON_RUN_AS_NODE, so no system
   node is needed) driving the bundled dist through runner-wasm.js */function wasmDist() {
  const cfg = vscode.workspace.getConfiguration('picat');
  const p = cfg.get('wasmDistPath', '');
  if (p && fs.existsSync(path.join(p, 'picat.js'))) return p;
  const here = path.join(__dirname, '..', 'vendor');
  if (fs.existsSync(path.join(here, 'picat.js'))) return here;
  return null;
}

function runWasm(file, args) {
  const dist = wasmDist();
  if (!dist) {
    out.appendLine('Picat: no webassembly dist. Run `make` in the vscode-picat ' +
      'folder (it copies webasm/dist into vendor/), or set picat.wasmDistPath.');
    return;
  }
  beginRun();
  const t0 = Date.now();
  const runner = path.join(__dirname, 'runner-wasm.js');
  const env = Object.assign({}, process.env, { ELECTRON_RUN_AS_NODE: '1' });
  out.appendLine('$ picat (webassembly) ' + shellish(file) + ' ' +
                 args.map(shellish).join(' '));
  const p = cp.spawn(process.execPath, [runner, dist, file].concat(args),
                     { env: env, cwd: cwdFor(file) });
  p.stdout.on('data', (d) => out.append(d.toString()));
  p.stderr.on('data', (d) => out.append(d.toString()));
  p.on('error', (e) => out.appendLine('cannot run the wasm runtime: ' + e.message));
  p.on('close', (code) => {
    out.appendLine('[finished in ' + (Date.now() - t0) + ' ms, status ' + code + ']');
  });
}

module.exports = { activate, deactivate };
