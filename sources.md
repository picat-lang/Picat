# sources.md

All sources from which code or information was taken (references for this
project). Nothing here is vendored code; the project builds on the Picat
`experimental` branch and its own aspic/udf features.

## Upstream repository

- Picat language, `experimental` branch (local branch `aspicudf`, commit
  0d10ad0 "release: rebuild the linux64 tgz at 5e3eeb6"):
  https://github.com/picat-lang/Picat.git
  - aspic feature: `aspic/` (transpiler, embedded flow, runtime template)
  - udf feature: `lib2/udf.pi`, `lib2/udf_ops*.pi`, `doc/udf.tex`

## Documentation used

- `README.md` (experimental-branch overview; section 5 `udf`)
- `aspic/README.md` (the ASP-to-Picat transpiler and PICASP embedded flow)
- `doc/udf.tex` (user-defined functions in constraints)
- Headers of `exs/{cp,sat,mip,smt,fp}/udf_*.pi` (usage examples)

## Code provenance

- All aspic/udf source files in this repo come from the upstream branch
  listed above. The v0.4.0 rewrite (this project's work) modified:
  - `aspic/aspic_transpiler.pi`, `aspic/aspic_gen.pi` — new emitter shape
    (one udf term per aggregate/objective, `aspic_instances` enumeration,
    shimmed `'#='`)
  - `aspic/aspic_prep.pi` — shim splicing for the embedded flow
  - `aspic/aspic_runtime_template.pi` — `import udf.`, `aspic_flatten`,
    `aspic_udf_init` (when/nwhen definitions)
  - `aspic/test/test_aspic_syntax.sh` — PICATPATH + awk harness fixes
- The udf construct experiments (scratch/udfexp/exp1–exp13.pi) are original
  test programs written for this project, exercising documented udf behavior
  from `doc/udf.tex` and the udf module docstring.

## External tools used for verification

- Picat binary (the stock release 3.9#12), installed at /home/jovyan/bin/picat312;
  note /home/jovyan/bin/picat is a SYMLINK to this project's own
  emu/picat build, not an external binary
- clingo 5.8.2 (available in the environment; used by
  `aspic/test/clingo_examples.py` as a cross-check of example solutions)

## VS Code extension (vscode-picat/)

- The completion engine is SHARED with the webasm playground: extracted
  verbatim into `webasm/browser/completion.js` (the pools, the context
  detection, the candidate logic; parameterized hosts), loaded by both
  the page (`<script src="completion.js">`, copied to dist by the
  Makefile) and the extension (`vendor/completion.js`, copied by
  vscode-picat/make).
- `vscode-picat/src/extension.js` and `src/runner-wasm.js` are original
  code written for this project, using:
  - the VS Code Extension API (CompletionItemProvider, languages,
    grammars, configuration, commands, StatusBar) — documented at
    https://code.visualstudio.com/api;
  - `editor.tabCompletion` (contributed "on" for .pi via
    configurationDefaults) for the shell-style Tab cycling;
  - the wasm run protocol of the playground's browser/index.html
    (FS write /user_code.pi with the module line retargeted,
    browser_boot('/lib2'), browser_rerun(args), the tty fsync flush,
    browser_lint);
  - the emscripten `locateFile` option so the node child loads
    picat.data from the dist directory;
  - `ELECTRON_RUN_AS_NODE=1` + process.execPath to run the wasm runner
    without a system node.
- Verification tools: @vscode/test-electron (the installed VS Code
  1.96.2 binary at /usr/share/code/code, headless under xvfb with
  XDG_RUNTIME_DIR set), @vscode/vsce for the VSIX packaging, and the
  native picat on the PATH for the native-runtime tests.
- Native picat exit codes probed for the runner's parity mapping
  (0 = ran fine, 1 = the main goal failed outright) and the
  `picat -v` version line ("Picat experimental, built on ... commit
  XXXX") for the runtime detection.
