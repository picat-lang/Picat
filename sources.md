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

## Debugging helpers (vscode-picat, second round)

- `Picat: Debug File` (src/extension.js debugFile()) wraps the NATIVE
  tracer: `picat -d file.pi` in the integrated terminal.  Verified in
  the source: emu/init.c case 'd' sets dg_flag_word = DG_FLAG_DEBUG
  (the tracer on from the start); lib/sys.pi exposes the Picat-level
  commands (debug/nodebug/notrace/trace/spy/nospy); the tracer traffic
  is stderr and emu/err_hook.c buffers stderr until exit, so the
  session sets PICAT_NO_ERRHOOK=1 (the capture's own opt-out).  No new
  C code; no Debug Adapter Protocol.
- `src/watches.js` is the watch-helper text surgery, pure and
  unit-tested (test/watches_test.js): a watch is a tagged debug
  println (trailing "% @watch") inserted after the current line with
  the comma rules of a Picat clause body (a "."-ending line moves its
  period down; comment/clause-head/stray lines refused), and
  toggleWatches comments/uncomments every tagged line with comma
  repair (a commented last-goal watch turns the previous goal's ","
  into "." and back).  Original code written for this project.
- Coverage (instrumenting clauses, executed vs not-executed lines) was
  analyzed and NOT implemented: compiled clauses do not carry source
  line numbers (emu/dis.c:107 -- num_line is about bytecode
  addresses), so the lightweight route would be program
  instrumentation reusing the aspic two-phase rewriting pattern.

## Web framework research (webserver plan, 2026-12-14)

References fetched for the webserver framework design (plan:
workinprogress/webserver.md §13).  No code was vendored -- design input
only.  Framework characterizations marked "established knowledge" in the
plan were not fetched.

- Hunchentoot (Common Lisp web server) docs:
  https://edicl.github.io/hunchentoot/ -- acceptor/taskmaster model,
  *dispatch-table* ordered dispatch (first wins), define-easy-handler
  parameter-type binding, conditions + restarts, detach-socket.
- Lack/Clack (Common Lisp web component spec):
  https://github.com/fukamachi/lack -- app = env -> [status headers body],
  middleware = app -> app, builder macro, delayed/streaming responses,
  ningle ("super micro framework").
- Rack (Ruby web component spec): https://github.com/rack/rack -- the
  env -> [status, headers, body] spec, the middleware list, MockRequest,
  Cascade, URLMap.
- SWI-Prolog HTTP package: https://www.swi-prolog.org/pldoc/package/http --
  http_handler FACT registration with path TERMS (root(user/User)),
  call/3 closures, http_link_to_id reflexive URLs, html_write DCG rules,
  SSE, websocket+hub, http_spawn workers, http_open-as-a-stream client.
- Yesod book: https://www.yesodweb.com/book/ -- type-safe URLs, routing
  and handlers, Shakespearean templates, widgets, subsites.
- Servant: https://github.com/haskell-servant/servant -- type-level DSL,
  docs-as-types, combinators.
- Koa: https://koajs.com/ -- onion middleware, the ctx object, ctx.throw,
  accepts negotiation, app.callback() (app != server).
- Hono: https://hono.dev/ -- tiny web-standards framework, typed RPC,
  runs on any JS runtime.
- Phoenix: https://github.com/phoenixframework/phoenix -- endpoint/router/
  channels/LiveView (README fetched; details from established knowledge).
- Mustache spec v1.3.0: https://mustache.github.io/mustache.5.html --
  the logic-less template syntax that lib2/mustache.pi's standard subset
  implements (variables/raw/sections/inverted/partials/dotted names/
  comments; the optional lambdas+inheritance extensions are excluded).
- Ciao Prolog: https://ciao-lang.org/ + https://github.com/ciao-lang --
  the wui bundle (https://github.com/ciao-lang/wui): README (ciao-serve,
  active modules, AJAX), src/wui.pl, src/wui_html.pl (DCG HTML tokens,
  type-class layouts via impl(layout,...), datafacts state, continuation/
  residual routing via 'fiberSusp->query_str', Bootstrap/bootswatch +
  CodeMirror integration); ciaowasm (Prolog in the browser).
- Picat official docs (user-supplied correction):
  https://picat-lang.org/picat-html/predfunc.html#dx1-70008 -- Picat
  supports Horn clauses (Head:-Body.) and DCG rules (Head-->Body.),
  "converted into pattern-matching rules".
- In-repo facts verified for the design: lib2/sock.pi (socket API),
  lib2/jsonx.pi (json_parse/json_emit), lib2/gog.pi ("Grammar-of-
  Graphics" charting spec -- NOT a DCG library), exs/miniweb/miniweb.pi +
  README (the HTTP seed), test/miniweb_check.sh (the harness pattern),
  emu/err_hook.c:1092,1131,1164 (DCG rule-head parsing), emu/picat_bc.h:
  2671,7344,12045 (phrase/2,3,6 built-ins), emu/generic.c (-DGENERIC
  native-only sockets), emu/cpreds.c:1240 (dead socket_server_* code),
  lib/basic.pi + lib/util.pi (map/call/apply/once/split/membchk APIs),
  doc/picat_guide.pdf (action rules §12, lambdas §10, modules §9),
  lib2/thread.pi (the single-threaded-VM statement), aspic/*.pi (the
  only "grammar" mentions -- transpiler comments).

## the DOM as a Picat term (the dom_web round, 2026-12-19)

- All in-repo, no new external sources.  The design reuses internal
  patterns: lib2/webserver.pi (the markup engine -- el/attrs/esc/kids_str
  and the $-term wrap-after-build), lib2/gfx_web.pi (the /gfx_frame //
  /gfx_events file protocol, the priming, the 16 ms yield), webasm/
  browser/index.html (the boot/browser_boot/browser_rerun/flushRunOutput
  pattern, the stop flag, the module-line retarget), webasm/
  browser_stub.c (the Asyncify yield points), lib2/jsonx.pi (json_parse
  gives STRING object keys), lib/util.pi (join/2 -- not a builtin).
- New Picat facts verified by probes (scratch/poll_probe*.pi,
  scratch/str_probe.pi, scratch/put_probe*.pi): a module predicate named
  `prime` collides with the VM's internal prime machinery
  (bp_prime/next_prime) and breaks at call time with
  error(type_error(number,{-1}),mod/2); $raw(...)'s argument expression
  stays unevaluated ($-forms do not evaluate); no if-then-else inside a
  then branch of ( -> ; ) under the wasm Picat; put/3 is imperative
  (there is no functional put/2 -- `M2 = M.put(...)` fails); map keys
  are type-sensitive (atom vs string); a top-level JS `var status`
  collides with window.status; string([]) is true; to_string("") is
  "[]".

## the Picat DOM library (the picat-dom round, 2026-12-19)

- All in-repo, no new external sources.  The library extracts the boot/
  render/event machinery of webasm/browser/ui.html into a parameterized
  file (browser_boot/browser_rerun/flushRunOutput, the 60 ms frame poll,
  the delegated listeners, the module-line retarget); the wire runtime
  (dom_wire_run/dom_write_state) mirrors dom_run + dom_render with
  jsonx json_emit.  The per-instance stop file (/picat_stop in the
  module's own MEMFS) follows the project's file-exchange pattern.
- New Picat fact verified headless (scratch/wire_probe.pi): map put/3
  used in an expression context (e.g. a handle head's return) is
  "Undefined procedure: put/3" -- put is a predicate, it mutates in
  place; the working handler pattern is `S.put(K, V)` as a statement
  then `New = S`.  get/2 IS a function (`S.get(K)` works anywhere).
- New wasm fact: each PicatWasm() call is an independent module
  instance with its OWN MEMFS, so per-mount /dom_frame, /dom_events and
  /dom_state files cannot collide, and fopen on MEMFS is a memory
  lookup cheap enough for a twice-per-yield stop-file check.

## the integral constrained-music studio (the music_studio round, 2026-12-19)

- Found via web search after the user pointed at the Picat Users Google
  Group (the group itself needs sign-in; DuckDuckGo/Bing found it):
  github.com/avrilfanomar/constrained-music -- "A constraint-based
  music generation system written in Picat.  Uses constraint
  programming to synthesize melodic music that respects musical theory
  rules while maintaining emotional expressiveness."  Its web tier is
  a FastAPI PYTHON server (web/server.py) that SHELLS OUT to the picat
  CLI and converts the session JSON to MIDI in Python.
- VENDORED unchanged into exs/webserver/cmusic/ (47 non-test .pi
  modules, ~21.8k lines, + the upstream LICENSE): all 68 upstream
  modules compile clean under this fork (picat -c, 0 failures).  The
  PolyForm Noncommercial License 1.0.0 permits noncommercial
  modification and redistribution; the vendored copy keeps the LICENSE
  and the modules are untouched.
- The integral app (exs/webserver/music_studio.pi) replaces the Python
  server: the pipeline (companion.run_companion_with_genre) runs
  IN-PROCESS in the webserver's interpreter; the session JSON is the
  upstream exporter's own file output, read back and re-emitted with
  jsonx (json_parse tolerates the pretty-printed multi-line file when
  the lines are joined with spaces).  The dropped Python pieces (MIDI/
  WAV/MusicXML export, the piece library, /api/variation) are
  documented limitations; the browser plays the notes via the Web
  Audio API.
- Facts verified on the way: the vendored core's generation costs ~27 s
  of wall time per 10 s of music (intrinsic CP cost, genre or legacy
  path alike); a 10 s piece yields ~60-70 notes; `to_atom/1` exists
  (companion's own CLI parsing uses it); Picat imports are NOT
  transitive (music_studio imports webserver but still needs its own
  `import jsonx.` for json_parse -- companion does not import jsonx);
  lib2/mustache parses inside HTML comments too, so a template comment
  must not mention section tags like {{#genres}}; Picat resolves
  imported module sources through -path dirs joined with ':' in the
  PICATPATH env var (the vendored cmusic/ dir joins the showcase run
  line); test/compile_check.sh now extracts a PICATPATH example's own
  documented run line instead of assuming lib2 only.

## the in-browser queens studio (the queens_browser round, 2026-12-19)

- All in-repo, no new external sources.  The $file response (webserver.pi)
  follows the framework's response-term shape; the island program
  (queens_island.pi) mirrors exs/webserver/queens.pi's CP solve under
  lib2/dom_web.pi's dom_run.
- New Picat facts verified by probes (scratch/tc.pi, zeroarg.pi,
  qbprobe*.pi): read_file_bytes/1 takes a PATH (a stream fails with
  string_expected/to_atom); a Picat string IS a list of codes and
  concatenates with a byte list, but the VM DISTINGUISHES strings from
  plain int lists -- to_codes of a byte LIST stringifies it (the printed
  term), so a binary body must be sent WITHOUT to_codes (send_file
  passes Head ++ Bytes straight to sock_send); read_file_bytes of a
  4.6 MB file and one sock_send of the head ++ bytes serve fine (curl
  and the browser both get the full body);
  zero-arg function facts are valid (`greeting = "hi".`) but a BARE
  reference in an expression is the ATOM -- the call needs explicit
  parens (`greeting()`); identifiers starting uppercase are VARIABLES
  (QUEENS_PAGE was a variable, not a fact name); rc=1 printed by
  headless/run_pi.js is the normal picat exit for these programs (the
  verified examples print rc=1 too) -- the failure indicator is the
  output, not the rc.
- The library lesson (documented in queens_island.pi): picat-dom runs
  the program's main, so an island program's main must call
  dom_run(init(), view, handle) -- a main => true. loads and ends
  silently, leaving the mount empty.
