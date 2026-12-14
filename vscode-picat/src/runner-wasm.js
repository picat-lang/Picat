/* runner-wasm.js -- runs a Picat program with the webassembly runtime
   (the repo's webasm/dist build) in a plain node process.  The same
   protocol the browser page uses: the program is written into the
   emulated FS as /user_code.pi (with an existing module line
   retargeted to match, since the file is /user_code.pi), the runtime
   boots against /lib2, and browser_rerun executes it with the
   native-style command line; output flows through the print callbacks,
    and a tty fsync drains the last partial line.  Arguments that name
    existing files are written into the emulated FS under their
    basename, so a program can read them with the regular Picat file
    predicates (the playground's input.txt flow).

    A program that YIELDS (wait/wait_key/wait_click, examine2d, any
    frame loop -- everything that calls bp.gfx_sleep) makes the
    browser_rerun ccall return a Promise that resolves when the run
    finishes, so it is awaited (the page's doRun does the same).  The
    suspend resumes on node's own event loop: emscripten implements
    emscripten_sleep as a setTimeout-backed Promise, so nothing
    browser-specific pumps it.  Without the await the runner read the
    Promise as the exit code and died with ERR_INVALID_ARG_TYPE.  An
    unbounded wait (wait(-1), wait_key()) therefore runs until the
    child is stopped, exactly as in the browser.
    Usage: node runner-wasm.js <distDir> <file.pi> [args...] */
'use strict';

const fs = require('fs');
const path = require('path');

const distDir = path.resolve(process.argv[2]);
const file = path.resolve(process.argv[3]);
const args = process.argv.slice(4);

function die(msg) {
  process.stderr.write(msg + '\n');
  process.exit(-1);
}

if (!distDir || !file) die('usage: runner-wasm.js <distDir> <file.pi> [args...]');
if (!fs.existsSync(file)) die('no such file: ' + file);
if (!fs.existsSync(path.join(distDir, 'picat.js'))) die('no picat.js in ' + distDir);

const createPicat = require(path.join(distDir, 'picat.js'));

createPicat({
  /* emscripten loads picat.data relative to the process cwd: point it
     at the dist directory */
  locateFile: function (f) { return path.join(distDir, f); },
  print: function (s) { process.stdout.write(s + '\n'); },
  printErr: function (s) { process.stderr.write(s + '\n'); }
}).then(async function (M) {
  flush(M);
  /* the module name must match the file name, and the file is always
     /user_code.pi: retarget an existing module line (a module line is
     NOT added when absent -- programs may omit it) */
  const src = fs.readFileSync(file, 'utf8')
    .replace(/^\s*module\s+[A-Za-z_]\w*\s*\./m, 'module user_code.');
  M.FS.writeFile('/user_code.pi', src);
  /* an argument naming an existing file is written into the emulated
     FS under its basename (the playground's input.txt flow) */
  args.forEach(function (a) {
    if (a.charAt(0) === '-') return;
    try {
      if (fs.existsSync(a)) {
        M.FS.writeFile('/' + path.basename(a), fs.readFileSync(a));
        process.stdout.write('[input file /' + path.basename(a) + ' written]\n');
      }
    } catch (e) { /* best effort */ }
  });
  M.ccall('browser_boot', 'null', ['string'], ['/lib2']);
  flush(M);
  /* browser_rerun tokenizes the native-style command line and runs.
     A yielding program makes this ccall return a Promise (Asyncify):
     await it -- a synchronous program resolves immediately (the ccall
     returns the number), a yielding one settles when the run ends
     (the page's doRun awaits it the same way) */
  let rc = -1, threw = false;
  try {
    rc = await M.ccall('browser_rerun', 'number', ['string'], [args.join(' ')]);
    flush(M);
  } catch (e) {
    /* picat calls exit(1) on an uncaught error; NO_EXIT_RUNTIME keeps
       the runtime alive.  The native CLI prints the error and exits 0,
       so this case maps to 0 as well */
    threw = true;
    flush(M);
  }
  try { M.ccall('browser_lint', 'null'); flush(M); } catch (e2) { /* best effort */ }
  /* browser_rerun returns the Prolog-style call status (1 = the goal
     succeeded), not a process exit code: map to the native CLI's exit
     codes (0 = ran fine, 1 = the main goal failed outright) */
  if (threw) process.exit(0);
  process.exit(rc === 1 ? 0 : rc === 0 ? 1 : (rc || 1));
}).catch(function (e) {
  process.stderr.write('cannot start the wasm runtime: ' + e + '\n');
  process.exit(-1);
});

/* drain emscripten's tty buffer (the layer between fd 1/2 and the
   print callbacks): characters accumulate there until a '\n' or an
   fsync, and under NO_EXIT_RUNTIME nothing exits -- a program whose
   output has no trailing newline would lose its last line */
function flush(M) {
  let st;
  try {
    if ((st = M.FS.getStream(1)) && st.tty) st.tty.ops.fsync(st.tty);
    if ((st = M.FS.getStream(2)) && st.tty) st.tty.ops.fsync(st.tty);
  } catch (e) { /* best effort only */ }
}
