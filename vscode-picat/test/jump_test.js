/* jump_test.js -- the jump to the source in the completion popup.
 *
 * The mock-vscode harness (the Module._load hook below) loads
 * src/extension.js outside VS Code: activate() registers the completion
 * provider, and the test drives provideCompletionItems against a fake
 * document holding a program.  The checked thing is the COMMAND a
 * completion item carries.  The resolution follows the ? help in the
 * CLI line editor (helpline.c): a qualified name (zzjump.s) from the
 * module's own source, a plain name (scc) from the first of the
 * buffer's imported modules whose source defines the head, the import
 * candidates to the module's file; a builtin (println) carries none.
 *
 * Run:  node test/jump_test.js   (from the vscode-picat folder)
 */
'use strict';
const Module = require('module');
const path = require('path');
const fs = require('fs');
const os = require('os');

/* ---- the test module on disk ---------------------------------------- */
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'picat-jump-'));
const MOD = path.join(TMP, 'zzjump.pi');
fs.writeFileSync(MOD, [
  'module zzjump.',
  '',
  'solve(X) => X.',
  'scc(Vs) => Vs.',
  '',
].join('\n'));

/* ---- the mock vscode module ------------------------------------------ */
const settings = {};
let found = [];              /* findFiles' answer: the workspace .pi files */
let provider = null;         /* the registered completion provider */
const vscodeMock = {
  window: {
    createOutputChannel() { return { append() {}, appendLine() {}, clear() {}, show() {}, dispose() {} }; },
    createStatusBarItem() { return { text: '', tooltip: '', command: undefined, show() {}, hide() {}, dispose() {} }; },
    get activeTextEditor() { return null; },
    showWarningMessage: async () => undefined,
    showInformationMessage: async () => undefined,
    showErrorMessage: async () => undefined,
    onDidChangeActiveTextEditor: () => ({ dispose() {} }),
  },
  commands: { registerCommand() { return { dispose() {} }; } },
  workspace: {
    getConfiguration() {
      return { get: (k, d) => (k in settings ? settings[k] : d),
               update: async () => undefined };
    },
    workspaceFolders: [{ uri: { fsPath: TMP }, name: 'jump', index: 0 }],
    onDidChangeWorkspaceFolders: () => ({ dispose() {} }),
    findFiles: async () => found,
  },
  languages: {
    registerCompletionItemProvider(lang, p) { provider = p; return { dispose() {} }; },
  },
  debug: {
    registerDebugAdapterDescriptorFactory() { return { dispose() {} }; },
  },
  DebugAdapterInlineImplementation: class { constructor(x) { this.x = x; } },
  StatusBarAlignment: { Right: 2 },
  ConfigurationTarget: { Global: 1 },
  CompletionItemKind: { Function: 2 },
  CompletionItem: class { constructor(label, kind) { this.label = label; this.kind = kind; } },
  Uri: { file: (p) => ({ fsPath: p }) },
  Range: class { constructor(a, b, c, d) { this.start = [a, b]; this.end = [c, d]; } },
};
const origLoad = Module._load;
Module._load = function (request, parent) {
  if (request === 'vscode') return vscodeMock;
  return origLoad.apply(this, arguments);
};

/* ---- activate and drive ---------------------------------------------- */
const ext = require(path.join(__dirname, '..', 'src', 'extension.js'));

function doc(text) {
  return { getText: () => text, offsetAt: (pos) => {
    const lines = text.split('\n');
    let n = 0;
    for (let i = 0; i < pos.line; i++) n += lines[i].length + 1;
    return n + pos.character;
  } };
}
async function items(text, line, character) {
  return provider.provideCompletionItems(doc(text), { line, character });
}

let fails = 0;
function check(name, cond, extra) {
  if (cond) { console.log('  ok: ' + name); }
  else { console.log('  FAIL: ' + name + (extra ? ' ' + extra : '')); fails++; }
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function main() {
  found = [vscodeMock.Uri.file(MOD)];
  ext.activate({ subscriptions: [] });
  await sleep(50);             /* refreshPiFiles' findFiles lands */

  /* qualified: every candidate comes from zzjump.pi */
  const q = await items('import zzjump.\n\nmain => zzjump.s', 2, 16);
  const qscc = q.find((it) => it.label === 'scc');
  check('qualified scc carries the jump command', qscc && qscc.command,
        JSON.stringify(qscc));
  check('the jump points at zzjump.pi',
        qscc && qscc.command.arguments[0].fsPath === MOD,
        qscc && JSON.stringify(qscc.command.arguments[0]));
  check('the jump lands on the first definition clause (line 3)',
        qscc && qscc.command.arguments[1].selection.start[0] === 3,
        qscc && JSON.stringify(qscc.command.arguments[1]));
  const qsolve = q.find((it) => it.label === 'solve');
  check('qualified solve jumps to line 2',
        qsolve && qsolve.command &&
        qsolve.command.arguments[1].selection.start[0] === 2,
        qsolve && JSON.stringify(qsolve.command));

  /* plain: scc comes from the buffer's imported module */
  const p = await items('import zzjump.\n\nmain => s', 2, 9);
  const pscc = p.find((it) => it.label === 'scc');
  check('plain scc (imported) carries the jump',
        pscc && pscc.command && pscc.command.arguments[0].fsPath === MOD,
        pscc && JSON.stringify(pscc));

  /* negative: a builtin carries no command */
  const n = await items('main => printl', 0, 14);
  const nl = n.find((it) => it.label === 'println');
  check('a builtin (println) carries no jump', nl && !nl.command,
        nl && JSON.stringify(nl));

  /* the import context: the module candidate jumps to its file */
  const imp = await items('import zzj', 0, 10);
  const iz = imp.find((it) => it.label === 'zzjump');
  check('an import candidate jumps to the module file',
        iz && iz.command && iz.command.arguments[0].fsPath === MOD,
        iz && JSON.stringify(iz));

  fs.rmSync(TMP, { recursive: true, force: true });
  console.log(fails ? `FAIL: jump test (${fails})` : 'PASS: jump test');
  process.exit(fails ? 1 : 0);
}

main().catch((e) => { console.error('FAIL: jump test:', e); process.exit(1); });
