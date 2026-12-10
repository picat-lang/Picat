/* Unit tests for the pure launch resolution (src/picatLaunch.js) --
   which runtime runs a launch configuration and with which command
   line. */
'use strict';
const path = require('path');
const { resolveLaunch, gateStack } =
  require(path.join(__dirname, '..', 'src', 'picatLaunch.js'));

let fails = 0;
function check(name, cond, extra) {
  if (cond) { console.log('  ok: ' + name); }
  else {
    console.log('  FAIL: ' + name + (extra ? ' ' + extra : ''));
    fails++;
  }
}

const HOST_NATIVE = {
  which: () => '/home/jovyan/bin/picat',
  settings: () => 'auto',
  dist: () => '/repo/vscode-picat/vendor',
  runnerPath: () => '/repo/vscode-picat/src/runner-wasm.js'
};

console.log('native:');
let r = resolveLaunch({ program: 'hello.pi', args: ['input.txt'] }, HOST_NATIVE);
check('a launch without noDebug is a debug launch (the tracer, -d)',
      r.kind === 'native' && r.trace === true &&
      JSON.stringify(r.argv) === JSON.stringify(['-d', 'hello.pi', 'input.txt']),
      JSON.stringify(r.argv));
check('the session opts out of the stderr capture',
      r.env.PICAT_NO_ERRHOOK === '1');

r = resolveLaunch({ program: 'hello.pi', noDebug: false }, HOST_NATIVE);
check('debug starts the native tracer with -d',
      r.trace === true && r.argv[0] === '-d' && r.argv[1] === 'hello.pi',
      JSON.stringify(r.argv));

r = resolveLaunch({ program: 'x.pi', noDebug: true }, HOST_NATIVE);
check('Run Without Debugging sets trace false and drops -d',
      r.trace === false && JSON.stringify(r.argv) === JSON.stringify(['x.pi']),
      JSON.stringify(r.argv));

r = resolveLaunch({ program: 'x.pi', noDebug: true, args: ['input.txt'] }, HOST_NATIVE);
check('the plain run still passes the CLI arguments',
      JSON.stringify(r.argv) === JSON.stringify(['x.pi', 'input.txt']),
      JSON.stringify(r.argv));

r = resolveLaunch({ program: 'x.pi' }, {
  which: () => null,
  settings: (k) => (k === 'nativePath' ? '' : 'auto'),
  dist: () => null, runnerPath: () => 'r'
});
check('no native picat and no dist is an error', !!r.error, r.error);

console.log('explicit path:');
r = resolveLaunch({ program: 'x.pi' }, {
  which: () => null,
  settings: (k) => (k === 'nativePath' ? '/opt/picat' : 'auto'),
  dist: () => null, runnerPath: () => 'r'
});
check('picat.nativePath overrides the PATH lookup',
      r.kind === 'native' && r.cmd === '/opt/picat', JSON.stringify(r));

console.log('wasm:');
r = resolveLaunch({ program: 'hello.pi', args: ['input.txt'] }, {
  which: () => null, settings: () => 'wasm',
  dist: () => '/repo/vscode-picat/vendor',
  runnerPath: () => '/repo/vscode-picat/src/runner-wasm.js'
});
check('the wasm runtime runs through the runner with the dist first',
      r.kind === 'wasm' &&
      JSON.stringify(r.argv) ===
        JSON.stringify(['/repo/vscode-picat/vendor', 'hello.pi', 'input.txt']),
      JSON.stringify(r.argv));
check('debugging on wasm warns (no interactive tracer)',
      !!r.warn, r.warn);

r = resolveLaunch({ program: 'x.pi', noDebug: true }, {
  which: () => null, settings: () => 'wasm',
  dist: () => '/repo/vscode-picat/vendor', runnerPath: () => 'r'
});
check('noDebug on wasm runs without a warning',
      r.trace === false && !r.warn, JSON.stringify(r));

r = resolveLaunch({ program: 'x.pi', runtime: 'wasm' }, HOST_NATIVE);
check('the config runtime overrides the setting',
      r.kind === 'wasm', JSON.stringify(r));

r = resolveLaunch({ program: 'x.pi', runtime: 'webasm' }, HOST_NATIVE);
check('the "webasm" alias forces the wasm runtime',
      r.kind === 'wasm', JSON.stringify(r));

r = resolveLaunch({ program: 'x.pi' }, {
  which: () => '/repo/picat', settings: (k) => k === 'runtime' ? 'webasm' : null,
  dist: () => '/repo/vscode-picat/vendor', runnerPath: () => 'r'
});
check('the "webasm" alias in the setting forces the wasm runtime',
      r.kind === 'wasm', JSON.stringify(r));

console.log('stack size:');
r = resolveLaunch({ program: 'x.pi', noDebug: true }, {
  which: () => '/p/picat',
  settings: (k) => (k === 'stackSize' ? 1234567890 : 'auto'),
  dist: () => null, runnerPath: () => 'r'
});
check('a numeric stackSize becomes -s before the program',
      JSON.stringify(r.argv) === JSON.stringify(['-s', '1234567890', 'x.pi']),
      JSON.stringify(r.argv));
r = resolveLaunch({ program: 'x.pi', noDebug: true }, {
  which: () => '/p/picat',
  settings: (k) => (k === 'stackSize' ? 0 : 'auto'),
  dist: () => null, runnerPath: () => 'r'
});
check("stackSize 0 drops the -s flag (picat's own default)",
      JSON.stringify(r.argv) === JSON.stringify(['x.pi']),
      JSON.stringify(r.argv));
check('the RAM gate keeps a stack fitting in half the RAM and drops a huge one',
      gateStack(1234567890, 64 * 1024 * 1024 * 1024) === 1234567890 &&
      gateStack(1234567890, 8 * 1024 * 1024 * 1024) === 0 &&
      gateStack(0, 1024 * 1024 * 1024 * 1024) === 0);

console.log('config errors:');
r = resolveLaunch({ args: [] }, HOST_NATIVE);
check('a launch without a program is an error', !!r.error, r.error);

if (fails) {
  console.log('FAIL: launch test (' + fails + ' failed)');
  process.exit(1);
}
console.log('PASS: launch test');
