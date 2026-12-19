# webserver — a very simple web framework for Picat

**Status:** plan locked (all forks decided 2026-12-14); step-0 probes RUN
(2026-12-14) — results in §10 Step-1: the route-fact idiom survives via
dynamic `call/N` (D3 revised); **DCG is blocked in this build** (`phrase`
unimplemented — D6 deferred).  Library implementation NOT started.
**Branch:** `experimental`. **Location of this plan:** `workinprogress/webserver.md`
(the repo's WIP area; this document is untracked until the work lands and the
plan is folded into `doc/webserver.md`).
**Companion logs:** `handover.md` (phase state), `user_input.md` (requests,
entries r–ab), `sources.md` (research references).

All code sketches below are illustrative; exact syntax is confirmed during
implementation (house rule: nothing ships with warnings or errors).

---

## 1. Goal and non-goals

**Goal.** A very simple, easy-to-use web framework for Picat:

* one module to learn (`webserver`), ~6 user-facing constructs;
* routes are ordinary declared **facts**; handlers are ordinary **rules**;
* responses are **terms** the framework serializes;
* routing by **unification** (no regex, no string surgery);
* pure handlers — unit-testable without a socket;
* one command to start: `web_serve(8080).`
* built on the existing `lib2/sock.pi` + `exs/miniweb` seed; native-only for P0.

**Non-goals (P0, by decision):** ORM, template engine beyond the Mustache
subset, macro system, decorators, context locals / magic scopes, async runtime,
in-process TLS (document a reverse proxy), multipart uploads, WebSocket,
sessions machinery (surface reserved only — see §7.6).

**Simplicity ingredients** (what every enduring framework has — Rack, Sinatra,
Hono, ningle, web.py): one command to start · one file to learn · zero config ·
obvious defaults · obvious examples · testable without the server · docs derived
from the description itself.

---

## 2. What already exists (the seed — verified in-repo)

| Concern | Status | Where |
|---|---|---|
| Sockets (TCP/UDP + `sock_select` readiness) | exists, **native-only** | `lib2/sock.pi` (61 lines) over `emu/generic.c` (`-DGENERIC`; excluded from the wasm build) |
| HTTP/1.1 server | exists — GET-only, one accept loop, hand-rolled parsing | `exs/miniweb/miniweb.pi` (151 lines) |
| Server test harness | exists — start server, poll with curl, assert | `test/miniweb_check.sh` (114 lines) |
| JSON | exists, pure Picat (wasm-portable) | `lib2/jsonx.pi`: `json_parse/1`, `json_emit/1`; object ↔ map; throws `$json_parse_error(Why)` |
| UDP example | exists | `exs/miniweb/udp_echo.pi` |
| HTTP client / TLS / URL lib / framework / macros | **none exist** | — |
| Dead code (ignore) | `socket_server_*` registered-but-unimplemented | `emu/cpreds.c:1240` (`Cboot_TP()` commented out) |

`sock.pi` API (exact): `sock_socket/3`, `sock_bind/3`, `sock_listen/2`,
`sock_accept/2`, `sock_connect/3`, `sock_send/3`, `sock_recv/4`,
`sock_sendto/5`, `sock_recvfrom/6`, `sock_setopt_int/4`, `sock_nonblock/1`,
`sock_close/1`, `sock_select(ReadFds, TimeoutMs, Ready)`, `ipv4(Str) = Addr`.
Constants are 0-arity functions: `af_inet()`, `sock_stream()`, `sol_socket()`,
`so_reuseaddr()`. Bytes are lists of int codes 0–255; strings are
lists of single-char atoms (`[chr(C) : C in Bytes]` to convert).
`sock.pi`'s header already sketches the P1 event loop:
`repeat, sock_select(ReadFds, TimeoutMs, Ready), if (Ready == []) then fire_expired_timers else handle(Ready) end, fail.`

**P0 is generalization, not invention**: `webserver` is miniweb with a real
router, real handlers, real response terms, and a testing story.

---

## 3. Verified language facts the design rests on

(All confirmed against `doc/picat_guide.pdf`, `lib/`, `lib2/`, `emu/`, and the
official docs at picat-lang.org during the research round; see sources.md.)

* **Rules:** non-backtrackable `Head, Cond => Body.`; backtrackable
  `Head, Cond ?=> Body.`; **Horn clauses** `Head :- Body.` and **DCG rules**
  `Head --> Body.` are supported and "converted into pattern-matching rules"
  (official docs, `predfunc.html`; compiler parses `-->` — `emu/err_hook.c:1092,1131,1164`).
* **DCG rules compile but CANNOT RUN in this build** (corrected after step-0
  probe (b), 2026-12-14).  The official docs and `doc/picat_guide.pdf` do
  document DCG rules (`Head --> Body.`, "converted into pattern-matching
  rules"; the compiler parses `-->` — `emu/err_hook.c:1092,1131,1164`), and
  grammars compile without error.  But running a compiled grammar raises
  `existence_error(procedure, $$glob$$phrase/3)`: the DCG conversion reduces
  to `phrase/2,3` calls, and **`phrase` is not implemented in this build**.
  The `emu/picat_bc.h` rows (2671,7344,12045) are symbol-table entries
  `{hash,?,name_len,name}` (the compiler knows the name), NOT builtin
  registrations — the same dead pattern as `socket_server_*`
  (`emu/cpreds.c:1240`, `Cboot_TP()` commented out).  The guide documents DCG
  rules but never mentions `phrase` (0 hits in the full text).  So the Prolog
  DCG idiom is currently **unusable**; `html_dcg` (D6) is blocked pending a
  phrase implementation (a separate build-level effort — §14).  No `.pi` in
  this repo exercises DCG (the `-->` hits in `test/reif_globals_check.pi` are
  DFA comments; `lib2/gog.pi` is "Grammar-of-**Graphics**", a ggplot-style
  charting spec — not a clause grammar).
* **Inequality is `!==`** (guide: "The inequality test T1 !== T2 is the same
  as not T1 == T2"); **`\==` does not exist** (probe: it compiles to an
  undefined `$$glob$$\==/2`); `#!=` is the constraint/FD form.  **0-arity
  function heads `f() = R => ...` are syntax errors** ("wrong head" — probe);
  use predicates or 1+-arity functions.  **Printing:** `writeln` of a bare
  string literal prints cleanly, but `S ++ to_string(X)` of an arbitrary term
  prints as a char list — use `to_fstring` for human-readable lines (the
  miniweb pattern).
* **"Actors" are NOT message-passing actors.** Picat's actors are event-driven
  *action rules* on attributed-variable channels (`post_event/2`, ports
  `ins/bound/dom/any`; guide §12). No `spawn/send/receive/mailbox/self` exists.
  The VM is **single-threaded** (`lib2/thread.pi` header: only C-worker tasks;
  `emu/builtins.c:150-163` thread block commented out). Concurrency options:
  sequential loop (P0), `sock_select` event loop (P1), `parblock`/PVM and
  `par`/`pp` (CPU-parallel *inside* handlers), `proc.pi` (subprocesses).
  Future niche for the real actors: an **SSE broadcast hub** (event channels as
  topics) — P2.
* **Functions/closures:** no `fun...end`; native lambdas `([X,Y] -> X+Y)` and
  anonymous predicates `([X] => Body)` (4.0b12+; this is 4.0b18), closures
  capture context variables. `call/N` (predicate) and `apply/N` (function value)
  take atoms/structures — higher-order dispatch works. (The `call/N` stubs in
  `lib/basic.pi` that throw `$meta_meta_call_not_allowed` are nominal guards;
  the real built-ins are compiler-specialcased — proven by `lib/util.pi:74`.)
* **Maps:** no literal syntax. `new_map/0,1,2`, `put/2,3`, `get/2,3` (with
  default), `has_key/2`, `keys/1`, `values/1`, `map_to_list/1` (list of
  `Key = Value` terms), `size/1`, `del/2`; dot notation `M.put(k,v)` / `M.get(k)`;
  iteration `foreach ((K = V) in Map)`. Pairs are `Key = Value` terms (functor
  `=`); decompose with `arg(1,KV)/arg(2,KV)` or `=..`.
* **Terms:** data terms need the `$` prefix in expression position
  (`$point(1.0,2.0)`); `=..`, `arg/3`, `functor/3`, `struct/1`.
* **Strings:** lists of single-char atoms; escapes
  (`\r\n` etc.) work inside `"..."`; `++` concatenation; `join/2`, `split/1,2`
  (`util`), `to_uppercase`, `string/1` type test (compiler builtin; needs
  util/basic in scope).  **CORRECTION (2026-12-14, user round (ai),
  probe-verified):** multi-line string literals ARE allowed -- a literal may
  span lines and the newlines and whitespace are kept VERBATIM (an earlier
  note here claimed "no multi-line literals"; exs/webserver/inline.pi uses
  one).
* **Built-ins used by the design:** `membchk/2` (one "e"), `member/2`,
  `to_integer/1` (atom/number/string), `to_string/1`, `to_codes/1`, `chr/1`,
  `to_fstring/2..11` (`%w` terms, `%n` newline), `throw/1`, `catch/3`,
  `call_cleanup/2`, `once/1`, `cond/3`, `->/;`, comprehensions, `foreach`,
  `repeat ... fail` loops, `not/1` (`\+`). **No `format/2`** (use `to_fstring`).
* **Exceptions are terms:** `throw($http_error(404, "nope"))`; built-in terms
  include `domain_error/2`, `io_error/3`, etc.
* **No macro system** (grep-confirmed) — higher-order code uses lambdas,
  `call/apply`, function-terms (`fp.pi` proves the pattern).
* **No `db` module / no `assertz`-style dynamic DB in use**; state = maps
  (Ciao's WUI uses `datafacts`; Picat's equivalent is maps + the server's state).
* **Library conventions:** `lib2/` + `module <name>.` matching the file base +
  `import` + `PICATPATH` loading (`.qi` compiled on demand); header-comment
  style (C-block like `sock.pi`/`jsonx.pi`, or `%%` like `pb.pi`); everything
  public unless `private`; tests = `test/<area>_check.sh` + fixtures in
  `test/generic_cases/`.

---

## 4. Research catalog (condensed — full details in sources.md + handover)

### Python
| Framework | Idea | Lesson for Picat |
|---|---|---|
| Django (2005) | batteries-included MTV: ORM, admin, forms | conventions over configuration; but scope discipline — no admin panel here |
| Flask (2010) | `@app.route` decorators, Jinja, context locals | decorator ergonomics → Picat's unit is the **route fact**; *avoid* context-locals magic (explicit `Req`) |
| FastAPI (2018) | type hints → validation + auto OpenAPI; DI | types-as-contract → Picat: typed captures by unification; auto-docs → generated from the route facts |
| web.py / Bottle / Hug | `urls` tuple; single file; docstring API | simplicity *is* the feature; web.py's urls tuple ≈ route facts |

### Component specs (the most important lesson family)
| Spec | Idea |
|---|---|
| WSGI/ASGI, **Rack** (Ruby), **Lack/Clack** (CL), PSGI | server ⇄ app = one pure call `env → [status, headers, body]`; middleware = function app→app; Rack adds `MockRequest` (test without HTTP), `Cascade` (try next app on 404), `URLMap` (mount); Lack adds delayed/streaming responses + `ningle` ("super micro framework") |

**Lesson:** keep the core tiny and pure — parse → dispatch → serialize,
response *as data*; everything else is a wrapper. Picat lambdas make Lack's
middleware idiom (`app -> app`) directly expressible (P1).

### JS / Ruby minimalists
| Framework | Idea | Lesson |
|---|---|---|
| Express (2010) | `app.use((req,res,next))` chain | middleware as composition unit; *avoid* mutable `res` |
| Koa (2013) | onion middleware; per-request `ctx`; `ctx.throw(400)`; `accepts` negotiation; app ≠ server | `ctx.throw(status)` ≈ `throw($http_error(...))`; explicit ctx ≈ explicit `Req` |
| Hono (2022) | tiny, Web-standard, typed RPC, runs anywhere | tiny core + types-as-contract |
| Sinatra (2007) | inline DSL, one file | one-file apps |

### Common Lisp
| Framework | Idea | Lesson |
|---|---|---|
| **Hunchentoot** (2004) | acceptor + pluggable taskmaster; `*dispatch-table*` = ordered dispatch fns, **first wins**; `define-easy-handler` with parameter-type binding (2004 FastAPI); conditions + **restarts**; `detach-socket` for protocol upgrades | ordered dispatch = backtracking dispatch; parameter binding = unification captures; pluggable loop = sequential → select → fork; restarts ≈ choice points |
| Reblocks / ningle / Vinland | HTML components as functions; super-micro | components = functions returning markup → Picat: predicates + comprehensions |

### Prolog
| System | Idea | Lesson |
|---|---|---|
| **SWI-Prolog `http`** | modular libs; client = URL *as a stream*; routing = **facts**: `:- http_handler(root(user/User), user(Method,User), [method(Method)])` — path is a *term with variables*, closure called via `call/3`, longest-prefix + priority, **reflexive URL generation** (`http_link_to_id`); `html_write` = extensible **DCG** HTML rules; SSE, websocket+hub, chunked, `http_spawn` workers | nearly exactly this design — independent validation of term-routing + fact-registration + `call/N` dispatch in a logic language; DCG HTML idiom (available in Picat!) |
| **Ciao `wui`** (verified from source) | `ciao-serve` + **active modules** (predicates answering HTTP for HTML/AJAX); **fibers/residuals**: the UI serializes pending computations (continuations) into URLs — *continuation-based routing, no static route tables*; HTML as **DCG** (`[begin(head)]` tokens); **layouts as type classes** (`impl(layout, ...)`, `(bootstrap_layout(_,M) as layout).render_main/2`); page state as **datafacts**; ships Bootstrap (20 themes) + CodeMirror + a Ciao mode; `ciaowasm` = Prolog in the browser | validates components+layout separation; DCG+typeclass+fiber machinery is Picat-incompatible → Picat substitutes (functions/Mustache) confirmed right; continuation routing = fascinating P2/P3 reactive direction (LiveView-style) via Picat's action-rule channels; ship a CSS framework + playground later |
| OWL | — | **dropped**: could not verify it exists; not asserted |

### Haskell
| Framework | Idea | Lesson |
|---|---|---|
| WAI/Warp | pure `Request → Response` IO function | purity → testability (Picat handlers are pure predicates over terms) |
| Scotty | thin DSL over WAI | DSL = optional sugar over a tiny core |
| **Yesod** (2011) | **type-safe URLs** (Route type + quasiquote → compile-time route checking), Shakespearean templates, widgets, subsites | compile-time contract is the gold standard; Picat can't compile-check — rule-head captures + runtime unification are the dynamic analogue; subsites = mounted route tables |
| **Servant** | type-level combinators `("users" :> Capture Int "id" :> Get '[JSON] [User])`; docs-as-types; client+server+docs from one description | API as first-class compositional value → Picat: route terms as data, `/_routes` auto-docs (P2) |

### Erlang / Elixir
| Framework | Idea | Lesson |
|---|---|---|
| **Cowboy** (2012) | acceptor pool; one process per connection; HTTP parsing as a state machine; uniform stream abstraction (HTTP/1.1, h2, WebSocket) | per-connection isolation; protocol-as-state-machine (miniweb's reader is the seed) |
| **Phoenix** (2014) | Endpoint (Cowboy) + Router (pipelines, scopes, path params → handler args, type-safe path helpers) + **Channels** (WebSocket actors, topics) + **LiveView** (stateful server-rendered over WS) | pipelines = composable request stages; channels-as-actors ≈ Picat action-rule hub for SSE (P2); LiveView ≈ SSE + event rules |

### ColdFusion
| System | Idea | Lesson |
|---|---|---|
| CFML (1995–) | tag-centric `.cfm`; **scopes** `form/url/session/request/application/client/cgi` (implicit magic variables — `#form.name#` = the simplest data binding ever); **CFC components**; `application.cfc` **lifecycle hooks** (`onApplicationStart/onRequestStart/End/onSessionStart/End/onError`); cfscript; built-in ORM; `cflogin`; WebSocket | "it just works" conventions; lifecycle hooks ≈ middleware; unification captures are Picat's binding — *cleaner* than magic scopes (explicit `Req`, no hidden globals); **the scope+hook model is worth matching** (§7.6, P1); avoid invisible behavior + JVM weight |

### Cross-cutting: the five recurring decisions
1. **Routing** — regex (Express, Hunchentoot) vs segment tokens (Koa/Hono) vs
   **path terms (SWI — Picat's kin)** vs compile-time types (Yesod/Servant) vs
   declared facts (SWI, Phoenix). → Picat: **path terms + facts**.
2. **Composition** — middleware onion (Koa/Rack/Lack) vs pipeline (Phoenix) vs
   dispatch table (Hunchentoot) vs hooks (CF, Flask). → Picat: **ordered route
   facts** (backtracking dispatch) + lambda-wrapping middleware (P1).
3. **State** — context locals (Flask) vs ctx object (Koa) vs magic scopes (CF)
   vs explicit env (Rack/WAI). → Picat: **explicit `Req`/`Resp`**.
4. **Rendering** — templates (Jinja/Erb/Shakespearean/PWP) vs component
   functions (Reblocks/JSX/LiveView) vs string building (CF, miniweb). →
   Picat: **three ways** (§7.4): functions (default), Mustache files (layout),
   DCG rules (optional) — strings as the interop currency.
5. **Errors** — exceptions (Py/JS) vs conditions+restarts (Lisp) vs result
   types (WAI) vs status throws (Koa, CF). → Picat: **`throw($http_error(C,M))`**
   + per-connection catch; handler failure = 404; backtracking = recovery.

---

## 5. Design analysis — the three questions asked

**Is it actors? — No.** Picat's "actors" are event-driven action rules
(§3), not message-passing; the VM is single-threaded. The concurrency story is:
sequential accept loop (P0) → `sock_select` event loop (P1) → `par_run`
portfolios *inside* handlers for CPU-bound work (every endpoint can be a solver;
every solver can be a portfolio). The real actors have one future niche: the
P2 **SSE broadcast hub** (event channels as topics, connections as attached
actors) — the reactive "server pushes in the context of a user's session" story
CF's `cfpush` does clunkily.

**Is it pattern matching? — Yes, it's the core.** Routing *is* unification:
`/user/42` → segment list `["user","42"]`; the route fact
`route(get, ["user", Id], show_todo)` unifies against it and `Id` binds. No
regex, no string splitting, no compile-time machinery — Picat's rule engine
*is* the router. Handlers are multi-clause rules that pattern-match on `Req`;
the response serializer pattern-matches on response terms. SWI's `http_handler`
independently validates the shape.

**Is it inversion of control, easier in Picat? — Yes, the cleanest kind.**
Routes are *ordinary declared facts*; the framework owns the accept/read/
dispatch loop and calls your predicates via `call/2`. No decorators, no
registration callbacks, no magic scopes, no context locals, no DI container.
Plus the **relational bonus**: because dispatch runs in the rule engine,
*ordered* route facts give fallback/negotiation/prefix-mounting for free via
backtracking — first matching route whose handler succeeds wins (Hunchentoot's
dispatch table and Rack's `Cascade` bolt this on; here it's native). A handler
is a *relation the framework queries*. And uniquely: a handler can be a
**solver** (CP/SAT/MIP/SMT endpoint — miniweb's `/queens` already proves it).

---

## 6. Locked decisions (2026-12-14)

| # | Decision | Rationale |
|---|---|---|
| D1 | Module **`lib2/webserver.pi`** (name `webserver`, user-chosen) | repo conventions; avoids `web`/`gfx_web` confusion |
| D2 | P0 = **GET+POST (form/JSON) on the sequential accept loop** | miniweb-proven; fastest path to a tested, useful framework; select loop in P1 |
| D3 | Handlers: **both idioms from day one** — `route(get, home, hello).` facts + named predicates (primary), lambda sugar alongside.  **Probe (a) revision:** static references to user facts are module-scoped, but dynamic `call/N` is program-wide — the dispatcher queries facts via `call(route, M, P, H)` and handlers via `call(H, Req, Resp)` (probe-verified, incl. enumeration across facts); lambdas are portable values carrying their creation-module context (probe-verified) | most Picat + most robust; probe-verified |
| D4 | Markup core = **functions returning strings** (`esc/1`, `attrs/1`, `el/3`) **+ Mustache template files** for layout | user's CFML/Web-Components instinct: dynamic parts as components, layout as "a bit of templating"; autoescape-by-default for layout |
| D5 | Templating = **`lib2/mustache.pi`**, **standard Mustache subset**: `{{v}}` (escaped), `{{{v}}}`/`{{&v}}` (raw), `{{#s}}…{{/s}}` (sections: list→loop + implicit iterator `{{.}}`, truthy→single render, false/empty→skip), `{{^s}}` (inverted), `{{>p}}` (partials, context-inheriting, recursive), dotted names `{{a.b}}`, `{{!comment}}`; **no** lambdas/inheritance-extensions; autoescape by default | universal logic-less spec (mustache.github.io, v1.3.0); small engine (~250 lines); Picat supplies the logic via components |
| D6 | **DCG as an optional add-on layer** `lib2/html_dcg.pi` — **BLOCKED by probe (b): DCG grammars cannot run in this build** (`phrase/2,3` unimplemented; §3).  Deferred until phrase exists (a separate build-level effort, §14); the core (functions + Mustache) carries all markup and never depends on DCG; **strings remain the interop currency**, so html_dcg slots in later without rework | user decision: "functions+mustache, with dcg as optional but available" — the option stays in the plan, currently unbuildable |
| D7 | Sessions/scopes/hooks (CF model): **P1**; P0 only **reserves the surface** (`Req.session`/`Req.app` keys + a no-op hook point in dispatch) | keeps P0 truly simple; user decision |
| D8 | Templates live in `templates/` beside the app (cwd-relative; `web_serve` option to override); parsed templates cached by path (P0: per-run cache, no mtime invalidation) | convention over configuration |
| D9 | Native-only for the HTTP layer (`sock`/`generic.c` are native-only); `mustache.pi` is pure Picat → wasm-portable if ever needed | documented limit |
| D10 | No tgz recut / no extension bump for this work (lib2-only change); commit only when asked | house procedure |

---

## 7. Architecture

### 7.1 Modules

```
lib2/webserver.pi   CORE     HTTP: reader/parser, dispatch, response serializer,
                             sequential loop, web_serve/1,2, component helpers
                             esc/1, attrs/1, el/3, access log
lib2/mustache.pi    CORE     template engine (standard subset):
                             template(Path, Data) = Html, template_str(Tpl, Data) = Html
lib2/html_dcg.pi    OPTIONAL thin DCG markup layer (gated by probe b):
                             str/1 emit, tag/3, text/1, raw/1, phrase bridge
```

Dependency direction: `webserver` → `sock`, `jsonx`, `util`.
`mustache` → pure (no imports beyond builtins/util). `html_dcg` → `webserver`
(reuses `esc/1`, `attrs/1`). User programs import what they use:
`import webserver.` (+ `mustache.` / `html_dcg.` as needed).

### 7.2 Data flow (P0)

```
socket → read_request (until \r\n\r\n, 16 KB cap — miniweb's reader)
       → parse (method, path→segments, query→map, headers→map,
                 body: form→map | json→value via jsonx)
       → Req map
       → dispatch: route facts, in order; unification router;
                    first success wins (handler failure backtracks to the
                    next route); no-op hook point (P1: request_start/end)
       → Handler(Req, Resp)   [atom via call/2, or lambda]
       → Resp term
       → serializer: $html/$text/$json/$redirect/$status → bytes → socket
       → access log line; catch($http_error) → error page; uncaught → 500
```

### 7.3 Request / response / error model

* **`Req`** = a map: `method` (atom `get`/`post`/…), `path` (segment list of
  strings; `/` → `[]`), `query` (map, string values), `headers` (map,
  lowercased keys), `body` (parsed: form map or JSON value; `""` when absent),
  `raw_body` (string), **reserved**: `session` (P0: empty map), `app` (P0: the
  startup map).
* **Response terms** (the serializer is a multi-clause function — pattern
  matching at the wire): `$html(S)`, `$text(S)`, `$json(V)` (jsonx),
  `$redirect(U)` (302 + Location), `$status(Code, BodyTerm)`. P1 adds
  `$file(Path)` and `$merge(Resp, HeaderMap)` (cookies/Set-Cookie).
* **Errors:** `throw($http_error(Code, Msg))` from anywhere in a handler;
  no matching route → 404; handler fails → 404; method matched a path but not
  the method → 405; uncaught exception → 500 + log. P1/P2: `hook(error, H)`
  customises the error page.
* **Path pattern normalization:** pattern `home` ≡ `[]` (root); otherwise a
  list of segment strings and variables; variables match any single segment
  and bind (strings; the handler converts with `to_integer` — explicit, no
  magic coercion). P1 may add prefix/wildcard forms.

### 7.4 Markup — three ways, strings as the currency

1. **Functions (default).** Components are ordinary Picat functions returning
   markup strings; escaping at the leaves via `esc/1`:
   ```picat
   todo_card(Todo) = Html =>
       el("div", new_map([class = "card", id = Todo.get(id)]),
          [ el("h3", new_map(), [esc(Todo.get(title))]),
            el("p",  new_map(), [esc(Todo.get(body)])  ] ]).
   todo_list(Todos) = Html =>
       el("ul", new_map([class = "todos"]), [todo_card(T) : T in Todos]).
   ```
2. **Mustache (layout/sections).** Template files with autoescaped holes and
   a raw hole for component markup:
   ```
   templates/page.html:
   <!doctype html><html><head><title>{{title}}</title></head><body>
     {{>nav}}
     <main>
       <ul>{{#todos}}<li>{{{.}}}</li>{{/todos}}</ul>
       {{^todos}}<p>No todos yet.</p>{{/todos}}
     </main>
   </body></html>
   ```
   ```picat
   render_home(Req, Resp) =>
       Html = template("templates/page.html",
                       new_map([title = "Todos",
                                todos = [todo_card(T) : T in Todos]])),
       Resp = $html(Html).
   ```
3. **DCG (optional, `html_dcg`).** Markup as grammar rules — the SWI
   `html_write` / Ciao `wui_html` idiom, native to Picat (`-->` + `phrase/2,3`):
   ```picat
   % illustrative — exact emit mechanics confirmed by probe (b)
   card(Title, BodyHtml) -->
       str("<div class=\"card\"><h3>"), str(esc(Title)), str("</h3>"),
       str(BodyHtml), str("</div>").
   page(Title, Todos) -->
       str("<!doctype html><html><head><title>"), str(esc(Title)),
       str("</title></head><body>"), todo_list(Todos), str("</body></html>").
   home(Req, Resp) =>
       phrase(page("Home", todos_all()), [], S), Resp = $html(S).
   ```
   Interop: a DCG grammar's `phrase(...)` output feeds `$html(S)` **or** a
   Mustache `{{{...}}}` hole; a Mustache render feeds `str(...)`; functions
   feed everything. One app may mix all three freely.

### 7.5 Concurrency

* **P0:** sequential accept loop (miniweb's `repeat, sock_accept, handle,
  fail`). Blocking handlers stall the server — documented; fine for dev and
  light load.
* **P1:** `sock_select` event loop (`sock.pi`'s own header sketches it):
  non-blocking reads with per-connection buffers + timeouts, keep-alive.
* **CPU-bound handlers:** `par_run`/portfolio *inside* the handler (Picat's
  parallelism) — e.g. the queens endpoint solving with a portfolio. No
  thread-per-connection (the VM is single-threaded; that's a feature: shared
  app/session state needs **no locks**).

### 7.6 Sessions / scopes / hooks (P1; surface reserved in P0) — the CF model

| ColdFusion | Picat webserver |
|---|---|
| `application` scope | **app map** — one global map created at startup (after `hook(app_start, …)`), shared by all handlers; single-threaded VM → no locks |
| `session` scope | **session store** — map `Sid → SessionMap`; cookie (`PICATSID`, name configurable) parsed per request; new ⇒ generate id + `Set-Cookie: …; HttpOnly`; existing ⇒ look up + touch `last_seen`; expiry sweep |
| `client`/`user` context | fields inside the session map (`Sess.put(user, U)` after login) |
| `onRequestStart/End` | middleware / `hook(request_start/end, H)` (the P1 middleware item) |
| `onSessionStart/End` | `hook(session_start/end, H)` fired by the store |
| `onApplicationStart` | `hook(app_start, H)` before the loop |
| `onError` | `hook(error, H)` customises the error page |
| `cflogin`/auth | session + a `request_start` hook checking `Sess.get(user)` → 401/redirect (P2) |

Explicit, not magic: `Req.get(session)` / `Req.get(app)` — no hidden globals
(the CFML critique holds: same capability, cleaner semantics). Hooks are
declared like routes: `hook(request_start, access_log).` facts — riding the
same cross-module-dispatch probe (a); fallback = an explicit `[hooks(...)]`
list passed to `web_serve`. Limits (documented): in-process store only (not
multi-instance; external store future); no built-in auth; URL-token sessions
(CF's cookie-less fallback) optional later.

**P2 reactive bonus:** a session can be an action-rule event channel — a
handler mutating session state `post_event`s, and an SSE connection attached
to that channel gets pushed the change (server-initiated "react in the
context of this user's session"; LiveView-style, native to Picat).

### 7.7 Testing philosophy

Handlers are **pure predicates over terms** (WAI/Rack purity lesson): the unit
phase calls them with synthetic `Req` maps and asserts `Resp` terms — **no
sockets**. The integration phase starts the real server and curls it
(`miniweb_check.sh` pattern). The Mustache engine is tested standalone (pure
functions). DCG (if it lands) is tested by running grammars through `phrase`
and asserting strings.

---

## 8. API surface (proposed signatures)

```picat
% ---- webserver (core) ----
web_serve(Port)                          % bind 127.0.0.1, default options
web_serve(Port, Opts)                    % Opts: [host(H), templates(Dir),
                                         %        session_cookie(Name), log(true/false), ...]
route(Method, PathPattern, Handler).     % USER-declared facts (the routing table)
hook(Event, Handler).                    % USER-declared facts (P1; P0: no-op point)
$html(S) / $text(S) / $json(V) / $redirect(U) / $status(Code, Body)   % response terms
throw($http_error(Code, Msg))            % error signal
esc(S) = Safe                            % HTML-escape & < > " '
attrs(Map) = S                           % map -> ' k="v"' string (values escaped)
el(Name, AttrMap, Children) = Html       % Children: string | list of strings/markup

% ---- mustache ----
template(Path, Data) = Html              % file in templates dir (or absolute), cached by path
template_str(Tpl, Data) = Html           % inline template string

% ---- html_dcg (optional) ----
str(S) --> ...                           % DCG emit primitive (mechanics per probe b)
text(S)  --> str(esc(S)).                % escaped leaf
raw(S)   --> str(S).                     % pre-built markup (raw hole)
tag(Name, AttrMap, Dcg) --> ...          % <Name Attrs> Dcg </Name>
% usage:  phrase(Grammar, [], S),  Resp = $html(S).
```

---

## 9. Code sketches (the shape of a real app)

`exs/webserver/todo.pi` — in-memory CRUD, POST form+JSON, the full hybrid:

```picat
module todo.
import webserver, mustache.

route(get,  home,                list_todos).
route(get,  ["todo", Id],        show_todo).
route(post, ["todo"],            create_todo).
route(get,  ["solve", "queens"], solve_queens).   % a solver endpoint (miniweb ported)

list_todos(Req, Resp) =>
    Todos = todos_all(),
    Html = template("templates/page.html",
                    new_map([title = "Todos",
                             todos = [todo_card(T) : T in Todos]])),
    Resp = $html(Html).

show_todo(Req, Resp), Req.get(path) = ["todo", Id] =>
    Resp = $json(todo_by(Id)).               % jsonx underneath

create_todo(Req, Resp) =>
    F = Req.get(body),                        % parsed form map / JSON value
    Id = create(F.get(title)),
    Resp = $status(201, $json([id = Id])).

solve_queens(Req, Resp), Req.get(query).get(n) = Ns =>
    N = to_integer(Ns),
    Resp = $json([solution = queens_solution(N)]).   % CP; can par_run a portfolio

main => web_serve(8080).
```

Lambda sugar (D3): `web_serve(8080)` with routes whose handler is a lambda —
`route(get, home, [Req] -> $html("<h1>Hi</h1>"))` (exact application form
confirmed by probe (a)).

---

## 10. P0 execution sequence

### Step 0 — housekeeping (DONE this round)
`user_input.md` entries (r)–(ab); `sources.md` research section; `handover.md`
before-entry; this plan file.

### Step 1 — two step-0 probes (gate nothing in the core)

**Probe (a): cross-module dispatch.** Question: can a library module see the
user program's `route/3` facts and `call/2` a handler atom defined in another
module? (Picat has no `multifile`; `unresolved_function_call` exists, so
compile-time resolution is real.) Sketch:

```picat
% scratch/probe_a_lib.pi
module probe_a_lib.
run_facts => route(M, P, H), writeln(route-found(M, P, H)), fail.   % iterate user facts
run_call  => call(hello, "x", R), writeln(R).                       % call user predicate by atom
run_lambda => L = [([X] -> $html(X))], F = L[1], F("y") = Z, writeln(Z).  % lambda-as-data

% scratch/probe_app.pi
module probe_app.
import probe_a_lib.
route(get, home, hello).
hello(_Req, Resp) => Resp = $html("ok-from-app").
main => probe_a_lib.run_facts, probe_a_lib.run_call, probe_a_lib.run_lambda.
```

Run: `PICATPATH=.:./lib2:scratch emu/picat scratch/probe_app.pi`.
Outcomes → decisions:
* **(a1)** facts visible + `call/2` works → route/hook registration = **facts**
  (the D3 primary idiom), as sketched.
* **(a2)** facts invisible or `call/2` fails on foreign atoms → fallback:
  routes as an explicit list passed to `web_serve` (`$route(M, Pat, Handler)`
  data terms — `$`-prefixed since expression position needs it) and/or
  **lambda handlers** (values; no name resolution). Record which fallback
  survives; adapt §7.3/§9 accordingly.
* **(a3)** lambda-as-data + application always tested (it's the D3 sugar and
  the (a2) fallback).
Record the outcome in `handover.md` + amend this document (§7.3 marked with
the verified form).

**Probe (b): DCG/`phrase` HTML emission.** Question: do Picat's DCG rules +
`phrase/2,3` build an HTML string smoothly, and in what exact shape? Sketch —
try candidate emit mechanics, record which work:

```picat
% scratch/probe_b.pi
module probe_b.
% candidate 1: string emit primitive
str(S) --> S.                       % does a list-variable body emit?
g1 --> str("hello "), str("world").
% candidate 2: token-list grammar (tokens = strings), join at the end
g2 --> ["<b>", "x", "</b>"].
% candidate 3: Prolog-style difference-list expectation
%   (does the DCG conversion yield p(S0,S)? what does phrase/2 vs /3 take?)
main =>
    phrase(g1, [], S1), writeln(S1),          % or phrase(g1, S1)?  -- record shape
    phrase(g2, [], T), writeln(join(T, "")).  % tokens -> string
```

Outcomes → decisions:
* **(b1)** clean (a grammar → a string via `phrase`, nested components compose)
  → land `lib2/html_dcg.pi` in P0 (step 4) on the verified mechanics.
* **(b2)** awkward (arity/shape surprises, composition friction) → `html_dcg`
  slips to P1 with notes; **the core (functions+Mustache) is unaffected**.

**Step-1 RESULTS (run 2026-12-14; `scratch/probe_app.pi`,
`scratch/probe_a_lib.pi`, `scratch/probe_b.pi`):**

* **Probe (a) → outcome (a2), richer than expected.**  Static references to
  user facts from a library module fail (`*** Undefined procedure: route/3`
  + lint) — resolution is module-scoped; Picat has no `multifile`.  But every
  dynamic bridge works:
  * **T1** `call(hello, "x", R)` from the library resolves the user-module
    `hello` — `call/N` is program-wide dynamic.
  * **T2** a lambda built in the user module whose body calls a user
    predicate, applied from library code — works (carries creation context).
  * **T3** a lambda stored in a map, applied from the library — works.
  * **T4** explicit `$route(M, Pat, H)` list + library-side dispatch
    (`member` over the list, unification, `H(Req)`) — works.
  * **T5/T5b/T6** `call(route, M, P, H)` finds the user's `route/3` facts
    dynamically and **enumerates/backtracks across them** (the run's second
    dispatch matched the *second* fact `post/["todo"]`); the full
    fact-driven chain `call(route,...) → method/path unification →
    call(H, Req, Resp) → response` works.
  * Gotchas: **`\==` does not exist** (use `!==`); **0-arity function heads
    `f() = R => ...` are syntax errors**; `writeln(x ++ to_string(t))` prints
    char lists (use `to_fstring`).
  → **D3 revised:** route *facts* survive — the dispatcher queries them via
  `call(route, M, P, H)` (a one-line difference from the bare form); named
  predicate handlers survive via `call(H, Req, Resp)`; lambda handlers survive
  as values.  The (a2) explicit-list fallback (T4) remains available but is
  no longer the primary form.
* **Probe (b) → outcome (b2), decisively: DCG cannot run in this build.**
  `phrase/3` and `phrase/2` are undefined at runtime; calling a compiled DCG
  grammar (`g1([], S)`) raises `existence_error(procedure, $$glob$$phrase/3)`
  — the conversion reduces to `phrase` calls, and `phrase` is unimplemented
  (the `picat_bc.h` rows are symbol-table entries, not registrations; the
  guide never mentions `phrase` — 0 hits).  → **D6 revised:** `html_dcg`
  blocked/deferred; the core carries all markup.  Implementing `phrase/2,3`
  (a C builtin + reverse-engineering the conversion contract) is a separate
  build-level effort — §14, user decision.
Either way the probe's working fragment becomes the seed of `html_dcg`'s test.

### Step 2 — `lib2/mustache.pi` + `test/mustache_check.sh`
Standard subset (§6 D5). ~250 lines, pure Picat. `template/2` (file, cached by
path), `template_str/2`. Autoescape at `{{v}}`; `{{{v}}}`/`{{&v}}` raw;
sections over lists (per-item context + implicit iterator) / maps (truthy
single render) / false-empty (skip); inverted sections; partials (context-
inheriting, recursive, from the templates dir); dotted names; comments.
Test: fixture templates + data maps → expected output; spec-conformance cases
(the mustache spec semantics fetched 2026-12-14); escaping cases; a partials
case; an error case (unknown partial, malformed section).

### Step 3 — `lib2/webserver.pi` (~400–500 lines)
Reader/parser (miniweb's reader + form/JSON bodies via `jsonx`; path →
segments; query/headers → maps; `Req` carries reserved `session`/`app`);
`dispatch/2` per probe (a)'s verified form (ordered facts, unification router,
first-success backtracking, both handler forms, no-op hook point); serializer
(`$html/$text/$json/$redirect/$status`); `throw($http_error)` + 404/405/500 +
per-connection `catch`; sequential loop; `web_serve/1,2` (host default
`127.0.0.1`, `templates` dir option, reserved `session_cookie` option); access
log; component helpers `esc/1`, `attrs/1`, `el/3`; startup app map.
Header comment in `sock.pi`/`jsonx.pi` C-block style documenting the API +
a worked example (lib2 convention: `head -20 FILE` shows the calling
conventions).

### Step 4 — `lib2/html_dcg.pi` (OPTIONAL — iff probe (b1))
~60–120 lines: `str/1` + `tag/text/raw` on the verified mechanics; imports
`webserver` for `esc/attrs`; a small pure test (run grammars through `phrase`,
assert strings). Else: P1, with the probe's notes attached.

### Step 5 — `exs/webserver/`
* `hello.pi` — minimal: one route, component-built HTML, the one-liner start.
* `todo.pi` — the §9 sketch: in-memory CRUD (a global map), POST form+JSON,
  components + `templates/page.html` (+ `templates/nav.html` partial).
* `queens.pi` — miniweb ported: the CP solver endpoint (HTML board +
  `?fmt=json`), optional `par_run` portfolio; demonstrates solver endpoints.
* (iff html_dcg landed) a DCG variant of one example or a `dcg.pi` showing the
  grammar style side by side.
Each example with its `templates/` and a README section (run + curl lines).

### Step 6 — tests
* `test/mustache_check.sh` — pure engine (step 2).
* `test/webserver_check.sh` — **unit phase**: synthetic `Req` maps → handlers
  → assert `Resp` terms; dispatch phase: route matching incl. backtracking
  (two matching routes, first success), 404, 405, `$http_error`. **Integration
  phase**: start the server on a test port, poll with curl ≤5 s (the
  `miniweb_check.sh` pattern), assert bodies/statuses/headers for hello/todo/
  queens endpoints; kill the server. (iff html_dcg) its checks folded in or
  `test/html_dcg_check.sh`.
* Fixtures in `test/generic_cases/` as needed (convention).

### Step 7 — docs
* `doc/webserver.md` — the framework guide: quick start; routes/handlers;
  responses/errors; **"three ways to make markup"** (functions default,
  Mustache layout, DCG optional) + the interop note; Mustache subset reference;
  reserved sessions/scopes/hooks (P1 pointer); related-work/design-notes
  (SWI/Ciao/CFML/Rack lineage — condensed from §4); limits (native-only,
  reverse proxy for TLS, in-process sessions in P1).
* `doc/api_index.md` — the new calls (alphabetical, house style).
* `lib2/README.md` — the new modules.
* `exs/webserver/README.md` — the examples.
All self-contained per house rules (no references to things not in the repo;
external terms defined).

### Step 8 — regressions
`test/miniweb_check.sh` stays green (miniweb untouched); `test/generic_check.sh`
quick pass (jsonx/sock consumers); the new checks. No extension bump, no tgz
recut (lib2-only; D10).

### Step 9 — handover after-entry; commit only when asked.

---

## 11. Follow-on phases (documented, not P0)

**P1** — keep-alive + `sock_select` event loop (concurrent connections, read
timeouts, the `sock.pi` header's loop shape) · percent-decoding (query + form)
· static files (`$file`, content-type by extension, path-traversal guard) ·
**cookies + session store + expiry sweep + lifecycle hooks** (the §7.6 CF
model: `hook(app_start/request_start/request_end/session_start/session_end/
error, H)`) · middleware (lambda-wrapping-lambda, the Lack idiom — which *is*
`request_start/end` hooks composed) · HEAD · `$merge`/header support ·
`html_dcg` if deferred by probe (b2).

**P2** — SSE hub via action-rule event channels (the reactive session-context
push; §7.6) · `/_routes` auto-docs (the route facts *are* the documentation —
list them as HTML/JSON; the Servant/`http_link_to_id` lesson) · basic auth
(session + `request_start` hook) · `lib2/httpc.pi` (a small HTTP client —
useful for tests/webhooks; SWI's `http_open`-as-a-stream is the model) ·
Bootstrap static serving · a playground (the wasm page already has an
editor; Ciao-wui-style "edit Picat → run → see result").

**P3** — WebSocket (handshake + frame codec over a `detach-socket`-style
hijack — Hunchentoot's lesson; Cowboy's stream abstraction as the model).

---

## 12. Risks and mitigations

| # | Risk | Mitigation |
|---|---|---|
| 1 | Cross-module dispatch fails (no `multifile`; compile-time resolution) | Probe (a); fallback = explicit `$route(...)` list + lambda handlers; value proposition unchanged |
| 2 | DCG blocked — **confirmed: `phrase/2,3` unimplemented, grammars cannot run** (probe b) | `html_dcg` deferred until phrase exists (separate build-level effort, §14); core unaffected — functions+Mustache carry all markup |
| 3 | Blocking sequential loop stalls under slow/CPU clients | P0: document; P1: select loop for I/O; CPU-bound: `par_run` inside the handler |
| 4 | Native-only (wasm excludes `generic.c`) | Document; TLS via reverse proxy (Hunchentoot/SWI both do); `mustache.pi` alone is wasm-portable |
| 5 | Template cache invalidation | P0: per-run cache, no mtime refresh — documented; revisit if it bites |
| 6 | In-process session store (P1) not multi-instance | Document; external store (file/DB) is a future option |
| 7 | `web`/`gfx_web` naming confusion | Module is `webserver` (D1); doc note |
| 8 | HTML injection via raw holes | `esc/1` at every leaf; Mustache autoescapes `{{v}}`; `{{{v}}}` is an explicit, documented opt-out |

---

## 13. Sources (canonical list in sources.md)

Fetched 2026-12-13/14: Hunchentoot docs (edicl.github.io/hunchentoot) ·
Lack/Clack README · Rack README · SWI-Prolog `package/http` · Yesod book ·
Servant README · Koa · Hono docs · Phoenix README · mustache.github.io
(`mustache.5.html`, spec v1.3.0) · Ciao: ciao-lang.org, ciao-lang org repos,
`wui` README + `src/wui.pl` + `src/wui_html.pl` · Picat official docs
`predfunc.html` (Horn clauses + DCG rules; the user-supplied correction).
Repo facts: `lib2/sock.pi`, `lib2/jsonx.pi`, `lib2/gog.pi`, `exs/miniweb/*`,
`test/miniweb_check.sh`, `emu/err_hook.c`, `emu/picat_bc.h`, `emu/generic.c`,
`lib/basic.pi`, `lib/util.pi`, explore-agent inventory of lib/lib2/emu/doc.

---

## 14. Open items (non-blocking)

* **The `phrase`/DCG gap (decision needed; separate from P0).**  DCG rules
  compile but cannot run (`phrase/2,3` unimplemented — probe b).  Options:
  (i) defer `html_dcg` indefinitely (the default; core unaffected);
  (ii) implement `phrase/2,3` as a build-level side quest — a C builtin in
  `emu/` plus reverse-engineering the exact DCG-conversion contract (compiled
  grammars call `$$glob$$phrase/3`; the argument shape is unknown until
  instrumented).  This would make the guide's documented DCG rules actually
  usable and may be an upstream bug worth reporting.
* `html_dcg` module name (only if the gap is fixed; proposed `html_dcg`,
  alternatives `dcg_html` / `markup_dcg` / a marked `webserver` section).
* Session cookie name (proposed `PICATSID`).
* Whether `workinprogress/` ever gets committed (currently untracked; the plan
  folds into `doc/webserver.md` at step 7).
* Example ports: tests pick free ports; examples default 8080/8907-style.