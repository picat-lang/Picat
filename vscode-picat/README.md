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
* **running**: `Picat: Run File` (the play button in the editor title
  bar, or Ctrl+Alt+R in a `.pi` file) saves the file and runs it:
  - a native `picat` is spawned with the file and the configured
    arguments;
  - otherwise the bundled webassembly runtime runs it in a node child
    (`ELECTRON_RUN_AS_NODE`, so no system node is needed).
  The output (stdout, stderr, a `[finished in X ms, status N]` line)
  goes to the "Picat" output channel.
* a **status bar** item showing the active runtime; clicking it (or
  `Picat: Select Runtime`) switches between `auto` (native if on the
  PATH, else webassembly), `native` and `wasm`.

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

## Settings

| setting | default | meaning |
|---|---|---|
| `picat.runtime` | `auto` | `auto` prefers a native `picat` on the PATH and falls back to webassembly; `native` and `wasm` force one |
| `picat.nativePath` | `""` | full path to a native picat binary, overriding the PATH lookup |
| `picat.wasmDistPath` | `""` | path to a webasm dist directory (picat.js + picat.wasm + picat.data), overriding the bundled copy in `vendor/` |
| `picat.runArgs` | `[]` | arguments after the file name, exactly like the native command line |

## Install

The extension needs its `vendor/` directory, which is generated from
the repo (not committed): build the webasm dist first (run `make` in
`../webasm/`, which needs emsdk), then run `make` in this folder -- it
copies the shared completion engine and the webassembly dist into
`vendor/`.

* **from the folder**: copy this folder (with `vendor/`) into your
  extensions directory (`~/.vscode/extensions/`) and restart VS Code,
  or open this folder in VS Code and press F5 to run it in a
  development window;
* **from a VSIX** (when packaged): `npx @vscode/vsce package` produces
  `picat-0.1.0.vsix`, then `code --install-extension picat-0.1.0.vsix`.

## Tests

`make test` runs both suites (plain node):

* `test/completion_test.js` -- the shared engine's contexts (the same
  scenarios the playground's page test exercises): plain words, the
  import list (including the `aspic_runtime` exception), the
  module-qualified exports, the object-dot method pool, the chain
  completion, the workspace source scan, the buffer-words-only input
  view;
* `test/runner_test.js` -- hello-world through the webassembly runner
  (needs `vendor/`) and through the native picat when one is on the
  PATH, including the `main/1`-with-arguments semantics and the
  file-as-argument flow.

`make test-ui` runs the end-to-end test in a real VS Code (headless
under xvfb): the extension activates, the picat language registers,
and the completion provider answers real completion requests (plain
words, the import context, the object-dot context) through the actual
VS Code completion API.  It uses the VS Code binary at
`/usr/share/code/code` (edit `test/run_extension_test.js` for another
one).

`make package` produces the VSIX (`picat-0.1.0.vsix`, needs npx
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
