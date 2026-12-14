#!/usr/bin/env node
// Headless one-shot: run one .pi file on the webasm runtime under node,
// with a fresh interpreter module (like a page load).
//
//   node headless/run_pi.js <file.pi>
//
// Prints one line:
//   rc=<rc> instantiate_ms=<N> boot_ms=<N> run_ms=<N>
// where
//   instantiate_ms  node + wasm instantiation + preload (one-time)
//   boot_ms         browser_boot = initialize_bprolog (one-time)
//   run_ms          the run itself (file write + browser_rerun)
// Output goes to node's stdout/stderr as usual; exit status 0 iff the
// run ended with status 1 (rc=1 means "ran to a successful end").
// A program that YIELDS (wait/wait_key/wait_click, examine2d, any
// frame loop -- everything calling bp.gfx_sleep) makes the
// browser_rerun ccall return a Promise (Asyncify); it is awaited, and
// the suspend resumes on node's own event loop (emscripten implements
// emscripten_sleep as a setTimeout-backed Promise), so run_ms covers
// the whole run including the yields.  Without the await the runner
// read the Promise as the rc and exited before the first yield.
'use strict';
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const file = process.argv[2] ? path.resolve(process.argv[2]) : '';
if (!file || !fs.existsSync(file)) {
  console.error('usage: node headless/run_pi.js <file.pi>');
  process.exit(2);
}
process.chdir(path.join(ROOT, 'dist'));  // picat.data is resolved from CWD
const t0 = Date.now();
const PicatWasm = require(path.join(ROOT, 'dist', 'picat.js'));
PicatWasm({
  print: (s) => { process.stdout.write(s + '\n'); },
  printErr: (s) => { process.stderr.write(s + '\n'); },
}).then(async (M) => {
  const instantiate_ms = Date.now() - t0;
  M.FS.writeFile('/user_code.pi',
    fs.readFileSync(file, 'utf8')
      .replace(/^\s*module\s+[A-Za-z_]\w*\s*\./m, 'module user_code.'));
  const b0 = Date.now();
  M.ccall('browser_boot', 'null', ['string'], ['/lib2']);
  function flushTty(M) {
  var st;
  try {
    if ((st = M.FS.getStream(1)) && st.tty) st.tty.ops.fsync(st.tty);
    if ((st = M.FS.getStream(2)) && st.tty) st.tty.ops.fsync(st.tty);
  } catch (e) { /* best effort */ }
}
flushTty(M);
  const boot_ms = Date.now() - b0;
  const r0 = Date.now();
  let rc = -1, failed = false;
  // PI_ARGS carries the rest of the command line (e.g. "-g goal2(2)"),
  // exactly like the page's arguments box.  A yielding program makes
  // the ccall return a Promise (Asyncify): await it (the page's doRun
  // awaits it the same way); a synchronous program resolves at once
  try { rc = await M.ccall('browser_rerun', 'number', ['string'],
                     [process.env.PI_ARGS || '']); }
  catch (e) { failed = true; }
  flushTty(M);
  const run_ms = Date.now() - r0;
  // the lint runs after every run (like the page's doRun): it dumps
  // the captured stderr (the run's error messages) and prints the
  // *** lint: diagnostics; kept outside the measured run_ms window
  try { M.ccall('browser_lint', 'null'); } catch (e2) { /* best effort */ }
  flushTty(M);
  console.log('rc=' + rc + (failed ? ' threw' : '') +
              ' instantiate_ms=' + instantiate_ms +
              ' boot_ms=' + boot_ms +
              ' run_ms=' + run_ms);
  process.exit(rc === 1 && !failed ? 0 : 1);
}).catch((e) => { console.error('LOADFAIL ' + e); process.exit(1); });
