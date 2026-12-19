# `webserver` — a very simple web framework for Picat

`lib2/webserver.pi` is a small HTTP server and router; `lib2/mustache.pi` is
its template engine.  Together they are a complete, deliberately tiny web
framework: one module to learn, routes declared as ordinary **facts**, handlers
as ordinary **rules**, responses as **terms** the framework serializes, and
routing by **unification** (no regex, no string surgery).

The design rests on one observation: in a logic language, the rule engine *is*
the router.  A request's path is a term; a route is a fact whose pattern
unifies against it; a handler is a relation the framework calls, with the path
handed to it as a **matchable argument** — restate the route pattern in the
handler head and the variables bind.  Ordered route
facts give fallback and negotiation for free through backtracking — the first
route whose handler succeeds wins.  This is the same shape SWI-Prolog's `http`
library uses independently (`http_handler(root(user/User), ...)` facts,
dispatch by `call/N`), which is good validation that the idiom fits a logic
language.

Six user-facing constructs carry everything:

| construct | what it is |
|---|---|
| `route(M, Pattern, Handler).` | a routing-table **fact** |
| `Handler(Req, Path) = Term` | a handler **function** (pure over terms) |
| `Req` / `html` `text` `json` `redirect` `status` | a request **map** / response **constructors** |
| `el/2,3` `raw/1` `esc/1` `attrs/1` | markup **helpers** (the default style) |
| `web_serve(Port)` | the one-command **start** |

Everything else — templates, state, error pages — is a wrapper over these.

---

## Quick start

The smallest useful app (`exs/webserver/hello.pi`):

```picat
module hello.
import webserver.

route(get, home,          home_page).       % the root "/"
route(get, ["hello", Who], greet).          % a variable segment = wildcard
route(post, ["echo"],     echo).

% A handler is a FUNCTION Handler(Req, Path) = ResponseTerm: the middle
% argument IS the request path as a segment list -- restate the route
% pattern in the head and the variables bind.
% The home page is ONE multiline Picat string literal (a string can span
% lines; its whitespace is verbatim, so continuation lines are flush-left);
% html sends a prebuilt string VERBATIM.
home_page(Req, []) =
    html("<body>
<h1>Hello, world</h1>
<p class=\"lead\">A tiny Picat web app.</p>
</body>").

% Or build markup with the element helpers -- strings AUTO-ESCAPED, so Who
% cannot inject markup:
greet(Req, ["hello", Who]) = html(h1(["Hi, ", Who, "!"])).

echo(Req, ["echo"]) = json(Req.get(body)).  % the parsed POST body

main => web_serve(8080).
```

Run it from the repo root and poke it:

```sh
PICATPATH=.:./lib2 emu/picat exs/webserver/hello.pi
curl http://127.0.0.1:8080/                  # the index page
curl http://127.0.0.1:8080/hello/World       # "Hi, World!"
curl -d 'x=1' http://127.0.0.1:8080/echo     # {"x":"1"}
curl -i http://127.0.0.1:8080/nope           # 404
curl -i -X POST http://127.0.0.1:8080/       # 405 (home is GET-only)
```

`web_serve(Port)` binds `127.0.0.1` and serves until the process is killed.
A blocking handler stalls the server (the P0 loop is sequential — see
[State and concurrency](#state-and-concurrency)).

---

## Routing

Routes are **facts** you declare in your program.  The library reads them with
a dynamic `call(route, M, P, H)`, so it sees every `route/3` fact in the
running program regardless of which module declared it:

```picat
route(get,  home,            home_page).     % `home` is the root "/"
route(get,  ["todo", Id],    show_todo).     % one variable segment
route(post, ["todo"],        create_todo).
route(get,  ["solve", "queens"], solve_queens).
```

* **Method** — a lower-case atom: `get`, `post`, `put`, `delete`, ...
* **Pattern** — `home` (the root), a **list of segments**, or **`_`** — the
  **catchall**, which matches any path (including the root).  A string segment
  is a literal; an unbound variable segment is a wildcard that matches exactly
  one segment.  The captured value arrives as a plain string — there is no
  magic coercion, and the handler converts with `to_integer` when it needs a
  number.
* **Handler** — an atom naming a **function** `Handler(Req, Path) = ResponseTerm`
  or a **predicate** `Handler(Req, Path, Resp)` — both work (the library tries
  the predicate first, then the function) — or a lambda
  `[Req, Path] -> ResponseTerm`.  `Path` is the request path as a
  **list of segment strings** (`[]` for the root) — the same list as
  `Req.get(path)`.  Put the route pattern in the handler **head** and the
  variables bind; there is no `Req.get(path)` destructuring:

```picat
show_todo(Req, ["todo", Id]) = json(todo_by(Id, ...)).
                                     % the pattern lives in the head:
                                     % Id is bound here
```

Dispatch walks the route facts **in declaration order** and the first match
wins.  Because dispatch runs in the rule engine, this is backtracking dispatch:
a handler that **fails** (or throws a recoverable term) backtracks to the next
route, so ordered facts give fallback and content negotiation natively.  The
error mapping:

| situation | status |
|---|---|
| no route matches the path | `404` |
| a route matches the path but the handler fails | `404` (and **logged**: "a route matched but every handler failed") |
| the path matches but no route has that method | `405` |
| an uncaught exception **or a bare fail** (e.g. the serializer meeting a term `json_emit` cannot emit) | `500` (and logged; the server stays up) |
| `throw($http_error(Code, Msg))` | `Code` |

> **Catchall routes.**  Declare `route(M, _, Handler).` **last** in the table:
> it matches any path, so it catches unknown paths **and** requests whose
> specific handler failed (dispatch backtracks into it).  The handler names the
> path, so a failing handler cannot hide behind a plain 404 —
> `exs/webserver/catchall.pi` is the worked example (a failing handler without
> a catchall is still visible in the server log through the fall-through
> message above).

> **`index` is a reserved predicate name** in Picat — `index(...)` parses as an
> array *index mode*, so a handler cannot be named `index`.  hello's root
> handler above is `home_page` for this reason.

---

## Handlers

A handler is a **function** `Handler(Req, Path) = ResponseTerm`.  It reads the
`Req` map, pattern-matches the `Path` argument, and returns a response term.
(The 3-argument predicate form `Handler(Req, Path, Resp)` also works — the
library tries the predicate first, then the function, so both coexist; the
function form is the recommended one.)  A handler whose body fails — or a
function call with no matching clause — **backtracks to the next route**, like
a failing predicate.  Handlers are **pure over terms** — they
take a request map and return a response, with no socket in sight — which is
what makes them unit-testable without starting a server (see
[Testing](#testing)).

Read everything else from the map:

```picat
solve_queens(Req, ["queens"]) = json(new_map([n = N, solution = Sol])) =>
    Q = Req.get(query),                     % the ?a=b&c=d map (string values)
    Ns = Q.get("n", "8"),
    N = to_integer(Ns),
    Sol = queens_solution(N).
```

### The `$`-forms store unevaluated terms

The one rule that bites — and only when you use the `$`-forms: **a function
call or expression inside a `$`-structure argument is stored unevaluated**, as
a term.  So these are wrong — `$html` receives the *expression*, not its value:

```picat
Resp = $html(el("h1", [Name])).     % WRONG: carries the el(...) term, not markup
Resp = $html([el("h1", [Name])]).   % WRONG: the el(...) call inside the list is
                                    %        unevaluated too
```

Bind first, then build (a list of BOUND pieces is fine — the library joins
them, no `++` needed):

```picat
Resp = $html(["hi ", Name]).        % correct: a list of BOUND pieces

Page = el("h1", [Name]),            % bind Page to the raw(...) markup
Resp = $html(Page).                 % correct
```

**The constructor functions have no such rule** — a function call evaluates its
arguments, so the easy form is one line with no binding dance:

```picat
Resp = html(el("h1", [Name])).      % correct: the constructor evaluates
```

Prefer the constructors (`html`, `text`, `json`, `redirect`, `status`) and keep
the `$`-forms for when you already hold the finished value.  (The unevaluated
`$`-argument is a general Picat property of `$`-structures in expression
position, not specific to this library.)

---

## The request (`Req`)

`Req` is a map with these keys:

| key | value |
|---|---|
| `method` | atom, lower-case (`get`, `post`, ...) |
| `path` | the path as a **list of segment strings**; `/` is `[]` — this is also the handler's middle argument |
| `query` | a map of query-string parameters (string keys → string values) |
| `headers` | a map of request headers (keys lower-cased) |
| `body` | the **parsed** body: a form map, a JSON value, or the raw string; `""` when absent |
| `raw_body` | the body as a string |
| `session` | reserved — an empty map in P0 (the session store lands in P1) |
| `app` | the **app-scope map**, shared by every request (see below) |

A POST with `content-type: application/x-www-form-urlencoded` arrives with
`body` as a string-keyed map of the form fields; a JSON body arrives as the
parsed JSON value (via `lib2/jsonx`).  So `create_todo` reads
`Req.get(body).get("title")` whether the client posted a form or JSON.

---

## Responses and errors

Build a response as a term and bind it to `Resp`:

| term | status / content-type |
|---|---|
Build a response with a **constructor function** — `html(B)`, `text(B)`,
`json(V)`, `redirect(U)`, `status(Code, T)`.  A function call evaluates its
arguments, so these are the easy form (no binding dance — see
[Handlers](#handlers)); each returns the matching `$`-term, which is what the
serializer dispatches on:

| constructor (and its `$`-form) | status / content-type |
|---|---|
| `html(B)` / `$html(B)` | `200`, `text/html` — `B` is a prebuilt string (sent **verbatim**), `raw(...)` markup from `el/3` (unwrapped automatically), or a LIST/ARRAY of pieces (joined by the library like `el` kids) |
| `text(B)` / `$text(B)` | `200`, `text/plain` — `B` is a string or a LIST/ARRAY of pieces (joined by the library; numbers/atoms converted at the leaf) |
| `json(V)` / `$json(V)` | `200`, `application/json` (serialized by `jsonx`) |
| `redirect(U)` / `$redirect(U)` | `302` + `Location: U` |
| `file(Path, CType)` / `$file(...)` | `200`, the file's **bytes** with `CType` (read with `read_file_bytes`; `404` when missing) — how a page pulls in binary assets, e.g. the webasm build for an in-browser Picat (`queens_browser.pi`). The path is the handler's own literal, never from the request (anti-traversal) |
| `status(Code, T)` / `$status(Code, Term)` | `Code` + `Term` serialized by the rules above |

To signal an error from anywhere in a handler, throw the term
`$http_error(Code, Msg)`; the per-connection catch turns it into a status page:

```picat
create_todo(Req) = R =>
    Title = Req.get(body).get("title", ""),
    ( Title == "" -> throw($http_error(400, "title required")) ; true ),
    Id = next_id(),
    R = status(201, json(new_map([id = Id]))).
```

---

## Markup — three ways, strings as the currency

There is no single "right" way to produce HTML.  The framework supports three,
and **strings are the interop currency** between them: any of the three feeds
`$html(S)`, and a Mustache render can drop into a component or vice-versa.  One
app may mix all three freely.

### 1. Functions (the default)

Components are ordinary Picat functions building markup with `el/2,3`.  This is
the default because it is the most Picat: a component is a function, a list is
a comprehension.  `el` **auto-escapes** plain strings, takes attributes as
`Key=Value` pairs, and returns `raw(...)` markup so components nest without
being double-escaped:

```picat
todo_card(Todo) = C =>
    C = el("div", [class = "card", id = to_string(Todo.get("id"))],
           [ el("h3", [], [Todo.get("title")]),      % auto-escaped
             el("p",  [], [Todo.get("body")]) ]).

todo_list(Todos) = C =>
    C = el("ul", [class = "todos"], [todo_card(T) : T in Todos]).
```

The helpers (`lib2/webserver.pi`):

| call | what it does |
|---|---|
| `el(Name, Kids)` | `<Name>Kids</Name>` — no attributes |
| `el(Name, Attrs, Kids)` | `<Name attrs>Kids</Name>`; `Attrs` is a list of `Key=Value` pairs (**values escaped**); `Kids` is text **pieces** — a string (**auto-escaped**), a number or atom (converted to text at the leaf), `raw(S)` markup, or a LIST or ARRAY of those; the library joins the pieces, so `el("h1", ["Hi, ", Who, "!"])` needs no `++`; returns `raw(...)` so components nest |
| `h1(Kids)` / `h1(Attrs, Kids)`, and the same two forms for `title` `body` `nav` `span` `h2` `h3` `p` `em` `strong` `pre` `code` `ul` `ol` `li` `tr` `td` `th` `form` `label` `button` | **element helpers** — `el` with the tag filled in, so a page reads as markup: `body([h1("Hello"), p([class = "lead"], "…")])` |
| `a(Href, Kids)` / `a(Attrs, Kids)` | the link helper fills the `href` |
| `raw(S)` | marks prebuilt HTML — `el` and `$html` insert it **verbatim** (no auto-escape) |
| `esc(S)` | `S` with `& < > " '` escaped to entities — for hand-built `raw` markup (el/attrs escape automatically) |
| `attrs(Pairs)` | a list of `Key=Value` pairs as ` k="v"` |

Three names have **no helper** — Picat claims them: `head` (a builtin
function `head/1` shadows the import), `div` (the infix arithmetic operator
breaks both parsing and dynamic dispatch), `table` (a reserved
mode-declaration keyword — a syntax error).  Use `el("head", …)`,
`el("div", …)`, `el("table", …)`.  Void elements (`br`, `hr`, `img`, …) have
no helper either — `el` always emits a closing tag; use `raw("<br>")`.

### 2. Mustache (layout and sections)

For page layouts and loops, a template file with autoescaped holes is usually
cleaner than nesting `el` calls.  `lib2/mustache.pi` renders a template against
a data map; component-built markup (a `raw(...)` value from `el/3`) goes
through a **raw** hole `{{{...}}}` so it is not double-escaped — the engine
unwraps `raw(S)` values automatically, and an escaped hole `{{v}}` would
escape the markup's text instead:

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
list_todos(Req, []) = R =>
    Todos = todos_all(),
    R = html(template("templates/page.html",
                      new_map([title = "Todos",
                               nav = read_file_chars("templates/nav.html"),
                               todos = [todo_card(T) : T in Todos]]))).
```

`template(Path, Data)` reads the file and renders it; `template_str(Tpl, Data)`
renders an inline string.  Every call re-reads the file (no cache), so a
template edit shows on the next request.  The full
tag reference is below.  `exs/webserver/todo.pi` is the worked example.
`exs/webserver/inline.pi` is the file-free sibling: it renders a whole page
from a template held in ONE Picat string literal that spans lines (a literal
may start on one line and end on a later one; newlines and whitespace are kept
verbatim, so the template is written flush-left) -- through the same
`template_str` call.  `exs/webserver/showcase.pi` is the full showcase: an
animated N-queens app whose presentation (CSS + JS) lives in the template
while the `.pi` stays a page route plus a JSON solver API.

### 3. DCG rules (optional — not available in this build)

Picat's documentation describes DCG rules (`Head --> Body.`) and the
`html_write`-style HTML idiom they enable in SWI-Prolog and Ciao.  In *this*
build the DCG conversion reduces to calls to `phrase/2,3`, and **`phrase` is
not implemented** — a compiled grammar raises
`existence_error(procedure, $$glob$$phrase/3)` at runtime.  So a DCG markup
layer (`html_dcg`) is planned but **blocked**; the functions + Mustache core
carries all markup and never depends on it.  Because strings are the currency,
a DCG layer can slot in later without rework once `phrase` exists.

---

## Mustache subset reference

`lib2/mustache.pi` implements the standard Mustache subset (spec v1.3.0).
Data is a Picat map; keys may be atoms or strings (`jsonx` produces string
keys).  A missing key renders as the empty string.

| tag | meaning |
|---|---|
| `{{name}}` | variable, **HTML-escaped** (`& < > " '` → entities) |
| `{{{name}}}` / `{{&name}}` | variable, **raw** (no escaping) |
| a `raw(S)` value | markup from `el/3` — unwrapped first, then escaped or not per the hole |
| `{{#name}}…{{/name}}` | **section**: a non-empty list renders the body once per item (each item pushed as the context; `{{.}}` is the implicit iterator); a map or other truthy value renders once with it as the context; `false`/missing/empty-list skips the body |
| `{{^name}}…{{/name}}` | **inverted section**: renders when `name` is missing, false, or an empty list |
| `{{>name}}` | **partial**: `name` must be a *string* value in the data (a template); rendered in the current context, recursion capped at depth 64.  File partials: load one into the data map, e.g. `Data.put(nav, read_file_chars("nav.html"))` |
| `{{!comment}}` | ignored (may span lines) |
| `{{a.b.c}}` | **dotted name**: walks maps |

Deliberately **not** implemented: standalone-line whitespace stripping,
set-delimiter tags, lambdas, and the inheritance extensions (`{{$block}}` /
`{{<parent}}`).

---

## State and concurrency

**App scope.**  Every request carries `Req.get(app)`, the same map for the
whole run — the Picat analogue of ColdFusion's `application` scope.  Use it for
shared state (a todo list, a counter, a cache):

```picat
bump_counter(Req) = R =>
    App = Req.get(app),
    N = App.get(count, 0) + 1,
    App.put(count, N),
    R = json(new_map([count = N])).
```

Because the VM is single-threaded, shared app state needs **no locks**.

> **State and backtracking.**  Picat *trails* map mutations: a `fail` that
> backtracks past a `put` undoes it.  The accept loop is therefore
> **tail-recursive**, not `repeat, ..., fail` — a trailing `fail` would roll
> back every connection's app-scope changes.  Picat tail-call-optimises the
> loop, so it runs indefinitely without growing the stack.  Any stateful
> handler depends on this.

**Concurrency.**  The P0 loop is sequential: one connection at a time, so a
blocking (or CPU-bound) handler stalls the others.  That is fine for
development and light load, and it is what keeps the core tiny.  The plan for
P1 is a `sock_select` event loop (non-blocking reads, keep-alive, timeouts —
the loop shape `lib2/sock.pi`'s header already sketches).  For genuinely
CPU-bound work *inside* a handler, Picat's parallelism applies: a solver
endpoint can `par_run` a portfolio.  A handler that runs a CP/SAT solve should
`once(solve(...))` to cut the solver's choicepoints so they cannot collide with
the router's own (`exs/webserver/queens.pi` does this).

---

## Reserved for later: sessions, scopes, hooks (P1)

P0 reserves the *surface* for the ColdFusion-style scope/hook model but does
not implement it: `Req.session` is an empty map, and there is a no-op hook
point in dispatch.  P1 fills them in — a cookie-based session store
(`PICATSID`), lifecycle hooks declared like routes
(`hook(request_start, access_log).`), and lambda-wrapping middleware (the Rack
/ Lack idiom).  The model is explicit rather than magical: you read
`Req.get(session)` / `Req.get(app)`; there are no hidden global scopes.  The
full mapping (application/session/client scopes, `onRequestStart/End`,
`onError`, ...) is in the plan, `workinprogress/webserver.md` §7.6.

---

## Testing

Handlers being pure over terms gives two clean test phases (both shipped):

* **Unit** (`test/webserver_check.sh`) — call handlers and `dispatch/2` with
  synthetic `Req` maps and assert the `Resp` terms.  No sockets.  Covers
  routing, variable segments bound in the handler head, the FUNCTION handler
  form (including a failing and a throwing function handler), the predicate
  form, 404/405, `$http_error`, the markup helpers
  (`el`/`raw`/`esc`/`attrs`), and the `$html` raw unwrapping.
* **Integration** (`test/webserver_integration.sh`) — start the real server on
  a free port, `curl` it, assert bodies and statuses, kill it (the
  `miniweb_check.sh` pattern).  Covers hello/todo/inline/queens/showcase end
  to end, plus a bad-handler fixture (a serialize fail must not kill the
  server).
* **Front-end JS** (`test/showcase_js_check.sh`, needs node) — runs the
  showcase page's script under a fake DOM: load, switch, rapid pager cycling
  and the `?demo=` hook, asserting board integrity, queen POSITIONS and zero
  JS errors.  The curl phases never execute the page JS, so this is the only
  check that sees front-end regressions.
* **Visual geometry** (`test/showcase_visual_check.py`, needs firefox + PIL) —
  captures the page headless at controlled animation phases and MEASURES queen
  positions against square centers via pixel analysis (the agent cannot view
  images): settled state (8/8 centered), mid-fall (every queen above its own
  square, within one — the drop enters from just above), and the old tuning
  for comparison (queens started inside the square ABOVE — the "rain").

`test/mustache_check.sh` tests the template engine standalone (pure
functions: fixture templates + data maps → expected output).

`test/music_studio_check.sh` and `test/music_studio_visual_check.py`
exercise the music_studio example end to end (real HTTP: the page, the
embedded genre config, the 400s and one full in-process generation
asserted with python; then headless chromium: the generate click, the
piano roll drawn and pixel-measured, no JS errors).  The generation is
a CP solve (~30 s per 10 s of music), so the checks are separate from
`webserver_integration.sh`'s millisecond cases.

---

## Design notes and related work

The framework is a small synthesis of ideas from established systems; the
condensed lineage (full catalog in the plan, §4):

* **SWI-Prolog `http`** — the closest kin: routing by *path terms* with
  variables, registered as `http_handler` **facts**, dispatched by `call/N`,
  longest-prefix + priority.  Independent validation that term-routing +
  fact-registration fits a logic language.
* **Rack / WAI / Lack** — the server ⇄ app boundary as one pure call
  (`env → [status, headers, body]`), response *as data*, middleware as a
  function app→app.  Picat lambdas make the middleware idiom directly
  expressible (P1).
* **Hunchentoot** — an ordered dispatch table where the **first** matching
  entry wins; here that is native backtracking over ordered route facts.
* **ColdFusion (CFML)** — the scope model (`application`/`session`/`request`)
  and lifecycle hooks (`onRequestStart/End`, `onError`).  Adopted as explicit
  `Req.get(app)` / `Req.get(session)` + hooks, without the magic variables.
* **Ciao `wui`** — components + a separate layout, page state as data.  Its
  DCG + type-class + fiber machinery is Picat-incompatible, so Picat
  substitutes functions + Mustache.
* **Yesod / Servant** — type-safe URLs and docs-as-types are the gold
  standard; Picat cannot compile-check routes, so rule-head captures + runtime
  unification are the dynamic analogue, and the route facts themselves are the
  documentation (a `/_routes` auto-doc endpoint is a P2 idea).

The five recurring framework decisions — routing, composition, state,
rendering, errors — resolve here to: **path terms + facts**; **ordered route
facts (backtracking) + lambda middleware (P1)**; **explicit `Req` + response
constructor functions**; **three markup ways with strings as currency**;
**`throw($http_error(...))` + per-connection catch**.

---

## Limitations (P0)

* **Native only.**  The HTTP layer builds on `lib2/sock.pi`, which is backed by
  C primitives excluded from the webassembly build.  (`lib2/mustache.pi` alone
  is pure Picat and wasm-portable.)
* **TLS goes in front.**  No in-process TLS; run a reverse proxy (nginx, caddy,
  ...) in front, as SWI and Hunchentoot both document.
* **Sequential loop.**  One connection at a time; a blocking handler stalls the
  server.  P1: a `sock_select` event loop with keep-alive.
* **No percent-decoding** of query/form values and **no chunked
  transfer-encoding** yet.
* **In-process session store** (P1) is not multi-instance; an external store
  (file/DB) is a future option.
* **Template edits are live** — `template/2` re-reads the file on every
  request, so templates need no restart; module (`.pi`) edits DO need a
  server restart (modules compile once per process).

See `exs/webserver/README.md` for runnable examples and
`workinprogress/webserver.md` for the full plan, decisions (D1–D10), and the
P1/P2/P3 roadmap.