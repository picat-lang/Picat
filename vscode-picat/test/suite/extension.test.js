/* The end-to-end extension test, driven by @vscode/test-electron with
   the VS Code that is installed on this machine (headless under
   xvfb).  Asserts: the extension activates, the picat language is
   registered, and the completion provider (the shared engine) answers
   a real completion request on a .pi document.  Launched by
   run_extension_test.js. */
'use strict';
const assert = require('assert');
const path = require('path');
const vscode = require('vscode');

async function main() {
  /* the extension activates on language:picat */
  const ext = vscode.extensions.getExtension('picat-experimental.picat');
  assert.ok(ext, 'the extension is installed');
  await ext.activate();
  assert.ok(ext.isActive, 'the extension activates');

  /* the picat language is registered */
  const langs = await vscode.languages.getLanguages();
  assert.ok(langs.includes('picat'), 'the picat language is registered');

  /* the completion provider answers a real request: type "pri" in a
     .pi buffer and ask for completions */
  const doc = await vscode.workspace.openTextDocument({
    language: 'picat',
    content: 'main => pri'
  });
  const ed = await vscode.window.showTextDocument(doc);
  const pos = new vscode.Position(0, doc.getText().length);
  const list = await vscode.commands.executeCommand(
    'vscode.executeCompletionItemProvider', doc.uri, pos);
  const labels = (list.items || []).map((i) => i.label);
  assert.ok(labels.includes('print') && labels.includes('printf') &&
            labels.includes('println'),
            'the plain-word completion offers the pool: ' +
            JSON.stringify(labels.slice(0, 8)));

  /* the import context: the importable modules only */
  const doc2 = await vscode.workspace.openTextDocument({
    language: 'picat',
    content: 'import c'
  });
  await vscode.window.showTextDocument(doc2);
  const pos2 = new vscode.Position(0, doc2.getText().length);
  const list2 = await vscode.commands.executeCommand(
    'vscode.executeCompletionItemProvider', doc2.uri, pos2);
  const labels2 = (list2.items || []).map((i) => i.label);
  assert.ok(labels2.includes('common_constr') || labels2.includes('cp'),
            'the import completion offers the modules: ' +
            JSON.stringify(labels2.slice(0, 8)));

  /* the object-dot method context */
  const doc3 = await vscode.workspace.openTextDocument({
    language: 'picat',
    content: 'main => "abc".le'
  });
  await vscode.window.showTextDocument(doc3);
  const pos3 = new vscode.Position(0, doc3.getText().length);
  const list3 = await vscode.commands.executeCommand(
    'vscode.executeCompletionItemProvider', doc3.uri, pos3);
  const labels3 = (list3.items || []).map((i) => i.label);
  assert.ok(labels3.includes('len'),
            'the object-dot completion offers the method pool: ' +
            JSON.stringify(labels3.slice(0, 8)));

  /* the graphics import: the curated lib2 exports (rect, examination,
     ...) feed both the plain-word and the qualified completion */
  const doc4 = await vscode.workspace.openTextDocument({
    language: 'picat',
    content: 'import graphics.\nmain => rec'
  });
  await vscode.window.showTextDocument(doc4);
  const pos4 = new vscode.Position(1, doc4.getText().length);
  const list4 = await vscode.commands.executeCommand(
    'vscode.executeCompletionItemProvider', doc4.uri, pos4);
  const labels4 = (list4.items || []).map((i) => i.label);
  assert.ok(labels4.includes('rect'),
            'the graphics import offers rect: ' +
            JSON.stringify(labels4.slice(0, 8)));

  /* the user's own library in a workspace SUBFOLDER: the source scan
     finds it at any depth and its exports complete */
  const doc5 = await vscode.workspace.openTextDocument({
    language: 'picat',
    content: 'import mymod.\nmain => dou'
  });
  await vscode.window.showTextDocument(doc5);
  const pos5 = new vscode.Position(1, doc5.getText().length);
  const list5 = await vscode.commands.executeCommand(
    'vscode.executeCompletionItemProvider', doc5.uri, pos5);
  const labels5 = (list5.items || []).map((i) => i.label);
  assert.ok(labels5.includes('double_it'),
            'the subfolder user library offers its exports: ' +
            JSON.stringify(labels5.slice(0, 8)));

  await vscode.commands.executeCommand('workbench.action.closeActiveEditor');
  await vscode.commands.executeCommand('workbench.action.closeActiveEditor');
  await vscode.commands.executeCommand('workbench.action.closeActiveEditor');
  await vscode.commands.executeCommand('workbench.action.closeActiveEditor');
  await vscode.commands.executeCommand('workbench.action.closeActiveEditor');

  /* the runner registration: a real debug session runs the program
     (Run Without Debugging: noDebug) through the registered adapter */
  const os = require('os');
  const fsMod = require('fs');
  const tmp = fsMod.mkdtempSync(path.join(os.tmpdir(), 'picat-e2e-'));
  const hello = path.join(tmp, 'hello.pi');
  fsMod.writeFileSync(hello, 'main => println("hello from the debug session").\n');
  let done = false;
  const termSub = vscode.debug.onDidTerminateDebugSession(() => { done = true; });
  const started = await vscode.debug.startDebugging(undefined, {
    type: 'picat', request: 'launch', name: 'e2e',
    program: hello, args: [], noDebug: true, runtime: 'auto'
  });
  assert.ok(started, 'the picat debug session starts');
  for (let i = 0; i < 120 && !done; i++) {
    await new Promise((r) => setTimeout(r, 500));
  }
  assert.ok(done, 'the picat debug session ran the program to termination');

  /* a file in the launch folder as a relative CLI argument: the child
     runs in the file's folder, so the program reads it relatively
     (a run with arguments calls main/1, so the fixture is main(_)) */
  let captured = '';
  let msgCount = 0;
  const trackerSub = vscode.debug.registerDebugAdapterTrackerFactory('picat', {
    createDebugAdapterTracker() {
      return { onDidSendMessage: (m) => {
        msgCount++;
        if (m.type === 'event' && m.event === 'output' &&
            m.body && m.body.category === 'stdout') {
          captured += m.body.output;
        }
      } };
    }
  });
  fsMod.writeFileSync(path.join(tmp, 'input.txt'), 'a line\n');
  fsMod.writeFileSync(path.join(tmp, 'reader.pi'),
    'import util.\nmain(_) => println(len(read_file_lines("input.txt"))).\n');
  let done2 = false;
  const termSub2 = vscode.debug.onDidTerminateDebugSession(() => { done2 = true; });
  await vscode.debug.startDebugging(undefined, {
    type: 'picat', request: 'launch', name: 'e2e-relative',
    program: path.join(tmp, 'reader.pi'), args: ['input.txt'],
    noDebug: true, runtime: 'auto'
  });
  for (let i = 0; i < 120 && !done2; i++) {
    await new Promise((r) => setTimeout(r, 500));
  }
  termSub2.dispose();
  trackerSub.dispose();
  assert.ok(done2, 'the relative-argument launch ran to termination');
  assert.ok(msgCount > 0, 'the tracker saw ' + msgCount + ' messages');
  assert.ok(captured.includes('1'),
            'the program read the relative CLI argument: ' +
            JSON.stringify(captured.slice(0, 120)));
  termSub.dispose();
  fsMod.rmSync(tmp, { recursive: true, force: true });

  /* the F5 keybinding path (workbench.action.debug.start): the launch
     configuration resolves from the opened folder's launch.json, the
     program is the active editor's file, the tracer session starts
     (the native runtime under -d) and is then stopped (Shift+F5) */
  const ws = (vscode.workspace.workspaceFolders || [])[0] ?
             vscode.workspace.workspaceFolders[0].uri.fsPath : undefined;
  assert.ok(ws, 'the test window has a workspace folder');
  const helloDoc = await vscode.workspace.openTextDocument(
    vscode.Uri.file(path.join(ws, 'hello.pi')));
  await vscode.window.showTextDocument(helloDoc);
  let startSeen = false, stopSeen = false;
  const f5Start = vscode.debug.onDidStartDebugSession(() => { startSeen = true; });
  const f5Stop = vscode.debug.onDidTerminateDebugSession(() => { stopSeen = true; });
  await vscode.commands.executeCommand('workbench.action.debug.start');
  for (let i = 0; i < 60 && !startSeen; i++) {
    await new Promise((r) => setTimeout(r, 500));
  }
  assert.ok(startSeen, 'F5 (debug.start) starts the picat debug session');
  await vscode.commands.executeCommand('workbench.action.debug.stop');
  for (let i = 0; i < 60 && !stopSeen; i++) {
    await new Promise((r) => setTimeout(r, 500));
  }
  f5Start.dispose();
  f5Stop.dispose();
  assert.ok(stopSeen, 'Shift+F5 (debug.stop) stops the session');

  /* the Ctrl+F5 keybinding path (workbench.action.debug.run): the
     program runs without a tracer, to termination */
  const readerDoc = await vscode.workspace.openTextDocument(
    vscode.Uri.file(path.join(ws, 'reader.pi')));
  await vscode.window.showTextDocument(readerDoc);
  let runDone = false, runOut = '';
  const runSub = vscode.debug.onDidTerminateDebugSession(() => { runDone = true; });
  const runTracker = vscode.debug.registerDebugAdapterTrackerFactory('picat', {
    createDebugAdapterTracker() {
      return { onDidSendMessage: (m) => {
        if (m.type === 'event' && m.event === 'output' &&
            m.body && m.body.category === 'stdout') {
          runOut += m.body.output;
        }
      } };
    }
  });
  await vscode.commands.executeCommand('workbench.action.debug.run');
  for (let i = 0; i < 120 && !runDone; i++) {
    await new Promise((r) => setTimeout(r, 500));
  }
  runSub.dispose();
  runTracker.dispose();
  assert.ok(runDone, 'Ctrl+F5 (debug.run) runs the program to termination');
  assert.ok(runOut.includes('1'),
            'the Ctrl+F5 run read the relative file: ' +
            JSON.stringify(runOut.slice(0, 120)));

  console.log('PASS: extension test (activation, language, completion)');
}

exports.run = main;
