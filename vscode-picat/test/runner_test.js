/* Runner tests: hello-world through the webassembly runner (needs
   vendor/, built by make) and through the native picat when one is on
   the PATH.  Fixtures live in test/scratch (gitignored, cleaned up). */
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const cp = require('child_process');

let fails = 0;
function check(name, cond, extra) {
  if (cond) { console.log('  ok: ' + name); }
  else {
    console.log('  FAIL: ' + name + (extra ? ' ' + extra : ''));
    fails++;
  }
}

/* the fixture directory: os.tmpdir via a scratch subfolder is what a
   test needs; removed again at the end */
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'picat-vscode-test-'));
const hello = path.join(scratch, 'hello.pi');
fs.writeFileSync(hello, 'main => println("hello from picat").\n');
const input = path.join(scratch, 'input.txt');
fs.writeFileSync(input, 'a line\n');

function run(cmd, argv, timeoutMs) {
  return new Promise((resolve) => {
    cp.execFile(cmd, argv, { timeout: timeoutMs || 120000 }, (err, stdout, stderr) => {
      resolve({ err: err, stdout: stdout || '', stderr: stderr || '' });
    });
  });
}

async function main() {
  console.log('wasm runner:');
  const runner = path.join(__dirname, '..', 'src', 'runner-wasm.js');
  const dist = path.join(__dirname, '..', 'vendor');
  if (fs.existsSync(path.join(dist, 'picat.js'))) {
    const r = await run(process.execPath, [runner, dist, hello]);
    check('the wasm runtime ran the program',
          r.stdout.includes('hello from picat'), JSON.stringify(r.stdout.slice(0, 80)));
    check('the wasm runtime exits 0 on a normal run (native parity)',
          r.err === null, JSON.stringify(r.stderr.slice(0, 120)));
    /* input.txt as argument: the program reads the file's content (a
       run with arguments calls main/1, so the fixture is main(_)) */
    const reader = path.join(scratch, 'reader.pi');
    fs.writeFileSync(reader,
      'import util.\nmain(_) => println(len(read_file_lines("input.txt"))).\n');
    const r2 = await run(process.execPath, [runner, dist, reader, input]);
    check('an argument naming a file is written into the wasm FS',
          r2.stdout.includes('1'), JSON.stringify(r2.stdout.slice(0, 120)));
  } else {
    console.log('  skipped: vendor/picat.js missing (run make in vscode-picat/, ' +
                'after building ../webasm)');
  }

  console.log('native picat:');
  const picat = cp.execSync('which picat 2>/dev/null || true',
                            { shell: '/bin/bash' }).toString().trim();
  if (picat) {
    const r = await run(picat, [hello]);
    check('the native runtime ran the program',
          r.stdout.includes('hello from picat'), JSON.stringify(r.stdout.slice(0, 80)));
    const r2 = await run(picat, ['-v']);
    const line = (r2.stdout + r2.stderr).split('\n').find((l) => /^Picat/.test(l.trim()));
    check('the native runtime reports a version',
          !!line, JSON.stringify((r2.stdout + r2.stderr).slice(0, 120)));
  } else {
    console.log('  skipped: no native picat on the PATH');
  }

  fs.rmSync(scratch, { recursive: true, force: true });
  if (fails) {
    console.log('FAIL: runner test (' + fails + ' failed)');
    process.exit(1);
  }
  console.log('PASS: runner test');
}

main();
