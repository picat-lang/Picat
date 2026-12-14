# vscode-picat -- a VS Code extension for Picat

Editing and running Picat code.  A native `picat` on the PATH (main or
experimental -- whatever is installed) is used when present; otherwise
the bundled webassembly runtime runs the program.  The tab completion
is the engine shared with the webasm playground
(`../webasm/browser/completion.js`): the same pools, the same contexts,
the same candidate logic.

## What it adds

* the `picat` language for `.pi` files: `%` line comments, bracket
  handling, a syntax grammar (comments, strings, numbers, keywords,
  directives, common built-ins);
* **tab completion, the shell way** -- the four contexts of the
  playground, driven by the shared engine:
  - a plain word: the identifiers in the buffer, the common Picat
    built-ins and keywords (the `WORD_POOL` list), and the exports of
    the modules the buffer imports;
  - `import ` + a prefix: the importable modules only (the standard
    libs, the modules the buffer declares, the workspace `.pi` files;
    `aspic_runtime` is offered instead of its stage-1 template);
  - a module-qualified word (`cp.s`): only that module's exports (the
    curated map for `cp`/`sat`/`util`/`io`, else the heads scanned
    from a workspace file named `mod.pi`);
  - an object's dot-call (`"abc".le`, `A.ma`): the dot in Picat is the
    functional call, so a dot whose left side is not an imported
    module is an object -- the completion offers the dot-callable
    predicates and functions (the `METHOD_POOL` list).
  Tab cycles to the next candidate and Shift-Tab to the previous one
  (VS Code's `editor.tabCompletion`, contributed "on" for `.pi`
  files); Escape clears the suggestion list.
* **the jump to the source**: candidates that come from an imported
  module carry a command — accepting the completion opens the module's
  `.pi` file at the line of its first definition clause, the way the
  `?` help in the CLI line editor resolves a name (a qualified name
  from the module's own source, a plain name from the first of the
  buffer's imported modules whose source defines the head, an `import`
  candidate to the module's file).  Built-ins and buffer words carry
  no command.
* **running**: `Picat: Run File` (the play button in the editor title
  bar, or Ctrl+Alt+R in a `.pi` file) saves the file and runs it:
  - a native `picat` is spawned with the file and the configured
    arguments;
  - otherwise the bundled webassembly runtime runs it in a node child
    (`ELECTRON_RUN_AS_NODE`, so no system node is needed).
  The output (stdout, stderr, a `[finished in X ms, status N]` line)
  goes to the "Picat" output channel.
* **debugging**: `Picat: Debug File` (Ctrl+Alt+D) starts **Picat's own
  tracer** in the integrated terminal with the `-d` flag and
  `PICAT_NO_ERRHOOK=1` (the ERRHOOK build buffers stderr until exit,
  which would hide the live trace).  This needs a native `picat` on
  the PATH -- the webassembly runtime has no interactive tracer.  The
  tracer commands (from `lib/sys.pi`):
  | command | meaning |
  |---|---|
  | (enter) / `c` | creep: step to the next call |
  | `l` | leap: run until the next spy point |
  | `s` | skip: run to the end of the current call |
  | `r` | retry: go back to the last choice point |
  | `a` | abort the run |
  Each stop prints the current goal **with its variables bound**, which
  is the variable inspection the native runtime offers.
* **the watch helper** -- debug output without hand-written printlns:
  right-click on a selected term (or on a variable under the caret) →
  `Picat: Add Watch` inserts `println(TERM),` on the next line,
  respecting the comma rules (a line ending with `.` moves its period
  down; comment, clause-head or stray lines are refused).  The
  inserted line is tagged with a trailing `% @watch`, and
  `Picat: Toggle Watches` (also in the right-click menu) comments or
  uncomments every tagged line with comma repair, so the file stays
  syntactically valid through the round trip.  Known limitation: a
  watch placed after the last goal of a clause does not run if that
  goal fails -- add the watch on an earlier goal.
* a **status bar** item showing the active runtime; clicking it (or
  `Picat: Select Runtime`) switches between `auto` (native if on the
  PATH, else webassembly), `native` and `wasm`.

## Run and Debug (the launch configuration)

The extension registers itself as a **runner and a debugger type** for
Picat: the Run and Debug view (Ctrl+Shift+D) lists Picat, and a
fresh `.vscode/launch.json` gets this template (also offered by
"Add Configuration"):

```json
{
  "type": "picat",
  "request": "launch",
  "name": "Picat: Run and Debug file",
  "program": "${file}",
  "args": []
}
```

The **runtime arguments** are the `"args"` array, exactly like the
native command line after the file name:

* a run with arguments calls **`main/1`**, without them **`main/0`**;
* an argument naming an existing file makes its content available to
  the program under its name (e.g. `"args": ["input.txt"]`, the
  playground's flow);
* `"runtime"` (optional) overrides `picat.runtime` for this launch:
  `auto` | `native` | `wasm`.

`F5` debugs the file: the native runtime is started with **`-d`**
(the tracer) and the debug console is piped to the tracer's stdin --
typing a tracer command (`c` creep, `l` leap, `s` skip, `r` retry,
`a` abort) or any term runs it in the tracer, and the tracer's answers
come back as console output; each trace stop prints the current goal
**with its variables bound**.  `Ctrl+F5` (Run Without Debugging) runs
the program plainly.

Breakpoints in the gutter are accepted but **not mapped** (compiled
clauses carry no line info): the tracer's `spy/1` is the breakpoint
mechanism.  Gutter breakpoints are what a later Debug Adapter work
would map.

What F5 needs (otherwise nothing happens): the extension installed
**and a window reload** after installing (`Developer: Reload Window`),
a **folder open** (File > Open Folder), a `.vscode/launch.json` in it
(the Run and Debug view offers "create a launch.json file" > Picat),
and a Picat file open in the editor (`${file}`).  Without a
launch.json, F5 opens the debug picker instead of running.

## Run semantics (the same on both runtimes)

* a run **without arguments** calls `main/0`; a run **with arguments**
  calls `main/1` -- the file receives them like the native CLI
  (`picat file.pi A1 A2 ...`);
* an argument that names an existing file makes its content available
  to the program under its name (the playground's `input.txt` flow):
  in the webassembly runtime the file is written into the emulated
  filesystem before the run, so the program reads it with the regular
  Picat file predicates;
* the webassembly runtime runs each program in a fresh interpreter,
  so a run behaves like a native `picat file` call; the native CLI's
  exit codes are kept (0 = ran fine, 1 = the main goal failed).
* the webassembly runtime also runs the programs that YIELD --
  everything that calls `bp.gfx_sleep`: `wait`/`wait_key`/`wait_click`,
  `examine2d`, the frame loops -- the runner awaits the suspended run
  (node's event loop pumps the sleep timer; the same mechanism the
  playground page uses).  An unbounded wait (`wait(-1)`, `wait_key()`)
  therefore runs until you stop it, exactly as in the browser.

## Settings

| setting | default | meaning |
|---|---|---|
| `picat.runtime` | `auto` | `auto` prefers a native `picat` on the PATH and falls back to webassembly; `native` and `wasm` force one |
| `picat.nativePath` | `""` | full path to a native picat binary, overriding the PATH lookup |
| `picat.wasmDistPath` | `""` | path to a webasm dist directory (picat.js + picat.wasm + picat.data), overriding the bundled copy in `vendor/` |
| `picat.runArgs` | `[]` | arguments after the file name, exactly like the native command line |
| `picat.clearOutputOnRun` | `true` | clear the output window at the start of every run; `false` keeps each run's output appended below the previous ones |
| `picat.stackSize` | `1234567890` | stack size in cells for the native runtime's `-s` flag; passed only when the reservation (value x 8 bytes) fits in half the machine's RAM, else picat's own default; `0` = picat's own default; the wasm runtime ignores it |

## Install

The packaged extension is `picat-0.7.1.vsix` (a VSIX -- a zip with the
extension inside).  One-time setup: the VSIX is not committed to the
repo, it is built from it; if you already have a `picat-*.vsix` file,
skip to step 3.

### 1. Build the VSIX from this repo (once)

```bash
# a. build the webassembly dist (needs emsdk on the PATH; skip if
#    ../webasm/dist/picat.js already exists)
cd webasm && make && cd ..

# b. copy the shared completion engine + the wasm dist into vendor/
#    (also runs the test suites)
cd vscode-picat && make

# c. package the VSIX (needs network access for npx to fetch vsce)
make package        # -> picat-0.7.1.vsix
```

### 2. What you need

* VS Code 1.70 or newer;
* for the webassembly fallback nothing else (the wasm runtime is
  inside the VSIX; the extension spawns it with the VS Code node, so
  no system node is needed);
* a native `picat` on the PATH is optional: when present it is used
  for running and debugging, otherwise the webassembly runtime runs
  the programs.

### 3. Install the VSIX

Pick one of the two ways:

**with the command line** (the `code` CLI ships with VS Code):

```bash
code --install-extension picat-0.7.1.vsix
```

(install for VS Code Insiders with `code-insiders --install-extension
picat-0.7.1.vsix`; a different binary, e.g. VSCodium, has its own CLI
name).

**with the UI:**

1. start VS Code;
2. open the Extensions view (the `Ctrl+Shift+X` / `Cmd+Shift+X` icon
   in the activity bar, or View → Extensions);
3. open the view's `...` menu (top right of the Extensions view) and
   pick **Install from VSIX...**;
4. select the `picat-0.7.1.vsix` file;
5. reload VS Code when prompted.

### 4. Verify

1. open any `.pi` file (or create one) -- the language shows as
   "Picat" in the status bar;
2. a `Picat: native` or `Picat: webassembly` item appears on the
   right of the status bar;
3. type `main => pri` and press Tab (or Ctrl+Space): the completion
   offers `print`, `printf`, `println`;
4. `Picat: Run File` (the play button in the editor title bar, or
   Ctrl+Alt+R) runs the file; the output goes to the "Picat" output
   channel (View → Output → Picat).

### Uninstall

Extensions view → find "Picat" → Uninstall (or
`code --uninstall-extension picat-experimental.picat`).

### Troubleshooting

* **the completion does not offer the Picat names**: the file is not
  recognized as Picat -- check that the file extension is `.pi` and
  that the status bar shows "Picat" (click it to set the language by
  hand);
* **`Picat: webassembly` but the run says "no webassembly dist"**:
  the VSIX was built without `vendor/` (step 1b) -- rebuild it, or
  set `picat.wasmDistPath` to a webasm dist directory;
* **`Picat: Debug File` says it needs a native picat**: debugging
  uses the native tracer only -- install a native `picat` or put its
  path in `picat.nativePath`.

### Developer install (no VSIX)

Open this folder in VS Code and press F5: the extension runs in a
development window (needs `make` to have produced `vendor/` first).


## Tests

`make test` runs the three suites (plain node):

* `test/completion_test.js` -- the shared engine's contexts (the same
  scenarios the playground's page test exercises): plain words, the
  import list (including the `aspic_runtime` exception), the
  module-qualified exports, the object-dot method pool, the chain
  completion, the workspace source scan, the buffer-words-only input
  view;
* `test/runner_test.js` -- hello-world through the webassembly runner
  (needs `vendor/`) and through the native picat when one is on the
  PATH, including the `main/1`-with-arguments semantics and the
  file-as-argument flow;
* `test/watches_test.js` -- the watch helper's comma rules: the
  insertion after a `,`-line and after the last goal (the period moves
  down), the refusals (comment, clause head, empty term), and the
  comment/uncomment round trip with comma repair.

`make test-ui` runs the end-to-end test in a real VS Code (headless
under xvfb): the extension activates, the picat language registers,
and the completion provider answers real completion requests (plain
words, the import context, the object-dot context) through the actual
VS Code completion API.  It uses the VS Code binary at
`/usr/share/code/code` (edit `test/run_extension_test.js` for another
one).

`make package` produces the VSIX (`picat-0.7.1.vsix`, needs npx
network access for vsce).

## Layout

```
package.json                extension manifest (language, commands,
                            keybinding, settings, configurationDefaults)
language-configuration.json comments, brackets, folding
syntaxes/picat.tmLanguage.json  the grammar
src/extension.js            activation, completion provider, runtime
                            detection, status bar, run commands
src/runner-wasm.js          the node runner for the webassembly dist
vendor/                     generated (gitignored): completion.js +
                            the webasm dist, copied by make
test/                       the two test suites plus the end-to-end
                            VS Code test (suite/)
```
