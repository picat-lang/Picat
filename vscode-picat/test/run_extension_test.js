/* The @vscode/test-electron entry point: launches the installed VS
   Code headless (under xvfb) with the extension in development mode
   and runs test/suite/extension.test.js. */
'use strict';
const path = require('path');
const os = require('os');
const fs = require('fs');
const testRunner = require('@vscode/test-electron');

async function main() {
  try {
    /* a launch folder with launch.json + fixtures, opened by the test
       window: the F5/Ctrl+F5 keybinding path (workbench.action.debug.
       start/run) resolves the configuration from it */
    const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'picat-e2e-'));
    fs.mkdirSync(path.join(folder, '.vscode'));
    fs.writeFileSync(path.join(folder, '.vscode', 'launch.json'),
      JSON.stringify({ version: '0.4.1', configurations: [{
        type: 'picat', request: 'launch', name: 'Picat: Run and Debug file',
        program: '${file}', args: [] }] }, null, 2));
    fs.writeFileSync(path.join(folder, 'hello.pi'),
      'main => println("hello from the debug session").\n');
    fs.writeFileSync(path.join(folder, 'reader.pi'),
      'import util.\n' +
      'main => println(len(read_file_lines("input.txt"))).\n' +
      'main(_) => println(len(read_file_lines("input.txt"))).\n');
    fs.writeFileSync(path.join(folder, 'input.txt'), 'a line\n');
    /* the user's own library in a workspace SUBFOLDER: the source scan
       finds it at any depth and its exports complete */
    fs.mkdirSync(path.join(folder, 'mylibs'));
    fs.writeFileSync(path.join(folder, 'mylibs', 'mymod.pi'),
      'module mymod.\n\n' +
      'double_it(X) = 2 * X.\n' +
      'greet => println("hi from mymod").\n');

    /* the machine's standard libraries are declared with PICATPATH (the
       regular Picat mechanism): the resolved picat binary here is an
       install without lib2/ next to it, and the source tree's lib2
       (graphics.pi and the rest) must still be available to the
       extension's completion */
    const repoRoot = path.join(__dirname, '..', '..');
    process.env.PICATPATH = [
      path.join(repoRoot, 'lib2'),
      path.join(repoRoot, 'lib'),
      process.env.PICATPATH || ''
    ].filter((d) => d).join(path.delimiter);

    /* the VS Code installed on this machine (a full Electron binary
       lives at /usr/share/code/code); without it the runner would
       download its own copy */
    await testRunner.runTests({
      extensionDevelopmentPath: path.join(__dirname, '..'),
      extensionTestsPath: path.join(__dirname, 'suite', 'extension.test.js'),
      vscodeExecutablePath: '/usr/share/code/code',
      launchArgs: [folder]
    });
    fs.rmSync(folder, { recursive: true, force: true });
  } catch (e) {
    console.error('FAIL: extension test:', e && e.message ? e.message : e);
    process.exit(1);
  }
}

main();
