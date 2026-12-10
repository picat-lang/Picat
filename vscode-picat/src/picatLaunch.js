/* picatLaunch.js -- the pure launch resolution for the Run and Debug
   registration: given a launch configuration and a host (the runtime
   lookups), decide which runtime runs the program and with which
   command line.  No VS Code imports, so the unit tests drive it.

   A launch configuration (type "picat", request "launch"):
     program  the Picat file to run (required)
     args     command-line arguments after the file name, exactly like
              the native CLI: a run with arguments calls main/1,
              without them main/0; an argument naming an existing file
              makes its content available to the program under its
              name (the playground's input.txt flow)
      runtime  "auto" | "native" | "wasm" ("webasm" is accepted as an
               alias) -- overrides the picat.runtime setting for this
               launch
     noDebug  VS Code sets it for Run Without Debugging (Ctrl+F5):
              without it the native runtime is started with -d (the
              tracer)

   The session always sets PICAT_NO_ERRHOOK=1 for the native runtime:
   the ERRHOOK build buffers stderr until exit, which would hide both
   the live trace and the streaming output of a debug session. */
'use strict';

/* "webasm" is accepted as an alias of "wasm" (a natural spelling) */
function normMode(mode) {
  return mode === 'webasm' ? 'wasm' : mode;
}

/* the -s stack argument for the native runtime: the picat.stackSize
   setting value in CELLS (what -s takes); 0 or missing means "picat's
   own default", i.e. no flag at all */
function stackArgs(n) {
  return (typeof n === 'number' && n > 0) ? ['-s', String(n)] : [];
}

/* "if the RAM allows": -s n makes the engine malloc n CELLS, i.e. n*8
   bytes of stack reservation, so a huge default stack is only passed
   when the machine's total RAM is at least twice the reservation (the
   running system keeps the other half).  Returns 0 -- no -s -- when it
   does not fit.  The callers feed the gated value to stackArgs. */
function gateStack(n, totalMem) {
  return (typeof n === 'number' && n > 0 && totalMem >= 2 * n * 8) ? n : 0;
}

function resolveLaunch(config, host) {
  config = config || {};
  const mode = normMode(config.runtime || host.settings('runtime') || 'auto');
  const explicit = host.settings('nativePath') || '';
  const trace = !config.noDebug;
  const program = config.program;
  const args = Array.isArray(config.args) ? config.args : [];
  if (!program) return { error: 'the launch configuration needs a "program" (the Picat file to run)' };

  let cmd = explicit || null;
  if (!cmd && mode !== 'wasm') cmd = host.which();

  if (mode === 'wasm' || !cmd) {
    const dist = host.dist();
    if (!dist) {
      return { error: 'no native picat on the PATH and no webassembly dist -- ' +
                      'build ../webasm and run make in vscode-picat/, or set picat.wasmDistPath' };
    }
    return {
      kind: 'wasm',
      runner: host.runnerPath(),
      argv: [dist, program].concat(args),
      env: {},
      trace: trace,
      warn: trace ? 'the webassembly runtime has no interactive tracer; running without -d' : null
    };
  }
  return {
    kind: 'native',
    cmd: cmd,
    argv: (trace ? ['-d'] : []).concat(stackArgs(host.settings('stackSize')),
                                        [program], args),
    env: { PICAT_NO_ERRHOOK: '1' },
    trace: trace,
    warn: null
  };
}

module.exports = { resolveLaunch, stackArgs, gateStack };
