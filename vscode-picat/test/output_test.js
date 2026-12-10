/* output_test.js -- the output window at the start of a run.
 *
 * The mock-vscode harness (the Module._load hook below) loads
 * src/extension.js outside VS Code: the run commands then execute
 * against a FAKE output channel that records clear() and every line,
 * and against the REAL native picat (emu/picat), so the whole
 * runNative path runs.  The three states are checked: the default
 * clears the window at the start of every run (after the second run
 * the channel holds exactly one banner), the setting off keeps the
 * old append-everything behaviour, and the setting key exists with
 * default true in package.json.
 *
 * Run:  node test/output_test.js   (from the vscode-picat folder,
 * after `make all` has produced vendor/)
 */
'use strict';
const assert = require('assert');
const Module = require('module');
const path = require('path');
const fs = require('fs');
const os = require('os');

/* ---- the mock vscode module ---------------------------------------- */
const settings = {};
function makeChannel() {
  return {
    cleared: 0,
    lines: [],
    append(s) {
      const L = this.lines;
      L[L.length - 1] = (L[L.length - 1] || '') + s;
    },
    appendLine(s) { this.lines.push(s); },
    clear() { this.cleared += 1; this.lines = []; },
    show() {},
    dispose() {},
  };
}
const channels = [];
const commands = {};
const fakeEditor = { document: null };
const vscodeMock = {
  window: {
    createOutputChannel() { const c = makeChannel(); channels.push(c); return c; },
    get activeTextEditor() { return fakeEditor.document ? fakeEditor : null; },
    showWarningMessage: async () => undefined,
    showInformationMessage: async () => undefined,
    showErrorMessage: async () => undefined,
    showQuickPick: async () => undefined,
    createTerminal: () => ({ show() {}, sendText() {}, dispose() {} }),
    createStatusBarItem: () => ({
      text: '', tooltip: '', command: undefined,
      show() {}, hide() {}, dispose() {},
    }),
    onDidChangeActiveTextEditor: () => ({ dispose() {} }),
  },
  commands: {
    registerCommand(id, fn) { commands[id] = fn; return { dispose() {} }; },
  },
  workspace: {
    getConfiguration(section) {
      return {
        get(key, dflt) {
          return (section === 'picat' && key in settings) ? settings[key] : dflt;
        },
        update: async () => undefined,
      };
    },
    workspaceFolders: undefined,
    onDidChangeWorkspaceFolders: () => ({ dispose() {} }),
    findFiles: async () => [],
  },
  languages: { registerCompletionItemProvider: () => ({ dispose() {} }) },
  debug: { registerDebugAdapterDescriptorFactory: () => ({ dispose() {} }) },
  StatusBarAlignment: { Right: 2 },
  ConfigurationTarget: { Global: 1 },
  CompletionItemKind: { Function: 2 },
  Uri: { file: (p) => ({ fsPath: p }) },
};
const origLoad = Module._load;
const realCp = origLoad.apply(Module, ['child_process']);
/* the RAM gate reads os.totalmem(): the test drives it */
let totalMem = Number.MAX_SAFE_INTEGER;
const osMock = { totalmem: () => totalMem };
/* every spawn from extension.js is recorded (the real ones run) */
const spawns = [];
const cpMock = Object.assign({}, realCp, {
  spawn(cmd, argv, opts) { spawns.push(argv); return realCp.spawn(cmd, argv, opts); },
  spawnSync(cmd, argv, opts) { spawns.push(argv); return realCp.spawnSync(cmd, argv, opts); },
});
const fromExt = (parent) => parent && parent.filename &&
  parent.filename.indexOf('extension.js') >= 0;
Module._load = function (request, parent) {
  if (request === 'vscode') return vscodeMock;
  if (fromExt(parent)) {
    if (request === 'os') return osMock;
    if (request === 'child_process') return cpMock;
  }
  return origLoad.apply(this, arguments);
};

/* ---- the run -------------------------------------------------------- */
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
function banners(ch) {
  return ch.lines.filter((l) => l.indexOf('$ picat') === 0).length;
}
async function waitFor(ch, ms) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (ch.lines.some((l) => l.indexOf('[finished') === 0)) return true;
    await sleep(50);
  }
  return false;
}

async function main() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'picat-out-'));
  const hello = path.join(dir, 'hello.pi');
  fs.writeFileSync(hello, 'main => println("hi from output_test").\n');
  const picat = path.join(__dirname, '..', '..', 'emu', 'picat');
  assert.ok(fs.existsSync(picat), 'the native picat binary (emu/picat)');

  const pkg = JSON.parse(fs.readFileSync(
    path.join(__dirname, '..', 'package.json'), 'utf8'));
  const prop = pkg.contributes.configuration.properties['picat.clearOutputOnRun'];
  assert.ok(prop, 'package.json contributes picat.clearOutputOnRun');
  assert.strictEqual(prop.type, 'boolean');
  assert.strictEqual(prop.default, true, 'the default clears');

  settings['runtime'] = 'native';
  settings['nativePath'] = picat;
  const ext = require('../src/extension.js');
  ext.activate({ subscriptions: [] });
  assert.strictEqual(channels.length, 1, 'one output channel');
  const ch = channels[0];
  fakeEditor.document = {
    languageId: 'picat',
    uri: { fsPath: hello, scheme: 'file' },
    fileName: hello,
    save: async () => undefined,
  };

  await commands['picat.run']();
  assert.ok(await waitFor(ch, 30000), 'the first run finishes');
  assert.strictEqual(ch.cleared, 1, 'the first run clears (an empty window)');
  assert.strictEqual(banners(ch), 1, 'one banner after the first run');
  const first = ch.lines.slice();

  await commands['picat.run']();
  assert.ok(await waitFor(ch, 30000), 'the second run finishes');
  assert.strictEqual(ch.cleared, 2, 'the second run cleared the window (default)');
  assert.strictEqual(banners(ch), 1, 'the first run\'s banner is gone (default)');
  assert.ok(ch.lines.some((l) => l.indexOf('hi from output_test') >= 0),
    'the program output is on screen');
  assert.ok(first.length > 0, 'the first run really produced output');

  settings['clearOutputOnRun'] = false;
  await commands['picat.run']();
  assert.ok(await waitFor(ch, 30000), 'the third run finishes');
  assert.strictEqual(ch.cleared, 2, 'the setting off: no clear on the third run');
  assert.strictEqual(banners(ch), 2,
    'the setting off: the second run\'s output stays on screen');

  /* the -s stack argument: the default (1234567890 cells) is passed
     when the RAM allows it, dropped by the setting 0 or by a RAM gate
     failure */
  const runSpawns = () => spawns.filter((a) => a.indexOf(hello) >= 0);
  assert.ok(runSpawns().length >= 3, 'the runs really spawned picat');
  const withS = (a) => a[0] === '-s' && a[1] === '1234567890';
  assert.ok(runSpawns().every(withS),
    'the default stackSize reaches the native call as -s 1234567890');
  settings['stackSize'] = 0;
  await commands['picat.run']();
  assert.ok(await waitFor(ch, 30000), 'the fourth run finishes');
  assert.ok(!runSpawns().slice(-1)[0].includes('-s'),
    'stackSize 0 drops the -s flag');
  delete settings['stackSize'];
  totalMem = 8 * 1024 * 1024 * 1024;   /* the 9.9 GB reservation does not fit */
  await commands['picat.run']();
  assert.ok(await waitFor(ch, 30000), 'the fifth run finishes');
  assert.ok(!runSpawns().slice(-1)[0].includes('-s'),
    "a huge stack on little RAM falls back to picat's default");
  totalMem = Number.MAX_SAFE_INTEGER;
  await commands['picat.run']();
  assert.ok(await waitFor(ch, 30000), 'the sixth run finishes');
  assert.ok(withS(runSpawns().slice(-1)[0]),
    'the default stack returns when the RAM allows it');

  console.log('PASS: output window (clear-on-run default, setting off appends)');
  fs.rmSync(dir, { recursive: true, force: true });
}

main().catch((e) => {
  console.error('FAIL: output test:', e && e.message ? e.message : e);
  process.exit(1);
});