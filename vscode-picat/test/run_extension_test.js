/* The @vscode/test-electron entry point: launches the installed VS
   Code headless (under xvfb) with the extension in development mode
   and runs test/suite/extension.test.js. */
'use strict';
const path = require('path');
const testRunner = require('@vscode/test-electron');

async function main() {
  try {
    /* the VS Code installed on this machine (a full Electron binary
       lives at /usr/share/code/code); without it the runner would
       download its own copy */
    await testRunner.runTests({
      extensionDevelopmentPath: path.join(__dirname, '..'),
      extensionTestsPath: path.join(__dirname, 'suite', 'extension.test.js'),
      vscodeExecutablePath: '/usr/share/code/code'
    });
  } catch (e) {
    console.error('FAIL: extension test:', e && e.message ? e.message : e);
    process.exit(1);
  }
}

main();
