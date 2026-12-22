# exs/webserver -- web-framework examples

Five runnable apps for `lib2/webserver.pi` (the HTTP server / router) and
`lib2/mustache.pi` (the template engine).  Each is a single `.pi` file you run
with the Picat interpreter; `test/webserver_integration.sh` starts them, curls
them and checks the responses.

Run everything from the **repo root** unless noted.  `PICATPATH=.:./lib2`
puts the library modules on the load path (`emu/picat` is the interpreter).

## hello.pi -- the smallest app

Route facts, a GET form, and markup built from the element helpers.  No
templates, no state.

    PICATPATH=.:./lib2 emu/picat exs/webserver/hello.pi          # port 8080
    PICATPATH=.:./lib2 emu/picat exs/webserver/hello.pi 8081     # custom port

    curl http://127.0.0.1:8080/                 # the index page (with the form)
    curl http://127.0.0.1:8080/hello/World      # a variable segment -> "Hi, World!"
    curl 'http://127.0.0.1:8080/hello?who=Bsmr' # the form's submission -> "Hi, Bsmr"
    curl -i http://127.0.0.1:8080/nope          # 404
    curl -i -X POST http://127.0.0.1:8080/      # 405 (home is GET-only)

The routes are declared as facts; the library reads them with `call(route,...)`:

    route(get, home,           home_page).      % `home` is the root "/"
    route(get, ["hello"],      greet).          % the form's target: /hello?who=Name
    route(get, ["hello", Who], greet).          % a variable segment matches one

A handler is a FUNCTION `Handler(Req, Path) = ResponseTerm`: the middle
argument IS the request path as a segment list, so the route pattern restated
in the head binds the variables.  The home page is ONE multiline Picat string
literal (a string can span lines; its whitespace is verbatim, so the
continuation lines are flush-left), and `html` sends a prebuilt string
VERBATIM.  `greet` builds markup with the `h1` element helper instead --
strings AUTO-ESCAPED, so Who cannot inject markup:

    home_page(Req, []) =
        html("<body>
    <h1>Hello, world</h1>
    <p class=\"lead\">A tiny Picat web app.</p>
    <form action=\"/hello\" method=\"get\">
    <input name=\"who\" placeholder=\"your name\">
    <button>Greet</button>
    </form>
    </body>").

    greet(Req, ["hello", Who]) =                     % the pattern in the head
        html(h1(["Hi, ", Who, "!"])).                % pieces: the library joins them

## catchall.pi -- the catchall route rule

`route(get, _, Handler).` declared LAST matches ANY path, so it catches
unknown paths AND requests whose specific handler failed (dispatch backtracks
into it).  The example's `greet` only knows `World` -- any other name has no
matching clause, the call fails, and the catchall page names the path:

    PICATPATH=.:./lib2 emu/picat exs/webserver/catchall.pi       # port 8080

    curl http://127.0.0.1:8080/hello/World    # greet knows World -> "Hi, World!"
    curl http://127.0.0.1:8080/hello/Bsmr     # greet fails -> 404 "no route (or a handler failed) for /hello/Bsmr"
    curl http://127.0.0.1:8080/nope           # an unknown path -> the same catchall page
    curl -i -X POST http://127.0.0.1:8080/    # 405 (the GET-only catchall does not swallow it)

    route(get, ["hello", Who], greet).   % only World matches -- others FAIL
    route(get, _,              not_found).   % the catchall, declared LAST

Without a catchall a failing handler is still visible: the server log prints
"a route matched but every handler failed" when a request falls through.

## todo.pi -- CRUD, templates, POST form + JSON, in-app form, app state

**Run from `exs/webserver/`** so the relative `templates/` path resolves
(the port is optional; pass any free one if 8080 is taken):

    cd exs/webserver
    PICATPATH=../../lib2:../../lib ../../emu/picat todo.pi          # port 8080
    PICATPATH=../../lib2:../../lib ../../emu/picat todo.pi 8081

Then open <http://127.0.0.1:8080/> in a browser: the page carries an input
and an **Add** button.  Submitting it POSTs the form to `/todo/add`, which
creates the todo and 302-redirects back to `/` -- the refreshed list (the
classic POST-redirect-GET, so a refresh cannot resubmit).

The same endpoints by curl:

    curl http://127.0.0.1:8080/                          # the list (empty at first)
    curl -d 'title=buy milk' http://127.0.0.1:8080/todo   # POST a form  -> 201 {"id":1}
    curl -H 'content-type: application/json' \
         -d '{"title":"write docs"}' http://127.0.0.1:8080/todo   # POST JSON -> 201
    curl -i -d 'title=from the button' \
         http://127.0.0.1:8080/todo/add                   # the form flow -> 302 -> /
    curl http://127.0.0.1:8080/                          # the list shows all three
    curl http://127.0.0.1:8080/todo/1                    # one todo as JSON
    curl http://127.0.0.1:8080/todo/99                   # {"error":"not found",...}

This is the richest example:
* the list is rendered by a **Mustache** layout, `templates/page.html`, with a
  **partial** `templates/nav.html` (`{{>nav}}`);
* each todo card is built with the `li`/`em` element helpers (strings
  auto-escaped) and fed to the
  template through a RAW hole `{{{.}}}` (the card is `raw(...)` markup, which
  the engine unwraps);
* state lives in the **app scope** -- the shared map `Req.get(app)` -- so the
  single-threaded VM needs no locks;
* `POST /todo` accepts either a form (`title=...`) or JSON (`{"title":...}`);
  the body arrives pre-parsed as `Req.get(body)` (a string-keyed map);
* the in-app **Add** button posts to `POST /todo/add`, whose handler shares
  the creation logic (`add_todo_item/3`) and answers `redirect("/")` --
  one more route fact and one handler, no JavaScript.

## inline.pi -- mustache from a Picat string (no template file)

todo.pi renders from `templates/page.html`; this one holds the whole template
in a Picat string and renders it with `template_str/2` -- no file at all.
A Picat string literal can span lines -- start the quote on one line, end it
on a later one -- and the newlines and whitespace are kept verbatim, so the
template is ONE literal.  It is written flush-left because verbatim whitespace
would otherwise put the source indentation inside the HTML:

```picat
Tpl = "<!doctype html>
<html>
...
<footer>engine: {{meta.engine}} -- picat {{meta.version}}</footer>
",
```

One page shows the full tag set: `{{title}}` (escaped), `{{{banner}}}` (raw
hole fed by `el`/`esc` component markup -- functions and mustache interop
through strings), `{{>nav}}` (partial held as an inline STRING in the data),
`{{#items}}` (list loop with the implicit iterator `{{.}}`), `{{^items}}`
(inverted section) and `{{meta.engine}}` (dotted name).

```sh
PICATPATH=.:./lib2 emu/picat exs/webserver/inline.pi          # port 8080
PICATPATH=.:./lib2 emu/picat exs/webserver/inline.pi 8081

curl http://127.0.0.1:8080/              # the rendered page
curl 'http://127.0.0.1:8080/?empty=1'    # the inverted (empty) state
```

`template_str/2` and `template/2` take the same data map and produce the same
kind of output, so a template can move between an inline string and a file
without touching the handler logic.

## queens.pi -- a CPU-bound solver endpoint

`exs/miniweb` ported to the framework: the N-queens CP solver behind a route,
answering HTML or JSON.

    PICATPATH=.:./lib2 emu/picat exs/webserver/queens.pi          # port 8080

    curl 'http://127.0.0.1:8080/queens?n=8'              # the board as HTML
    curl 'http://127.0.0.1:8080/queens?n=8&fmt=json'     # {"n":8,"solution":[...]}
    curl 'http://127.0.0.1:8080/queens?n=3'              # no solution for N=3
    curl -i 'http://127.0.0.1:8080/queens?n=300'         # 400 (n must be 1..100)

The solver runs inside the request.  Two notes it encodes:
* `once(solve([ff], Qs))` -- commit to the first solution and cut the CP
  choicepoints, so they cannot collide with the router's own;
* `FmtJson = cond(Q.get("fmt","") == "json", true, false)` -- use `cond/3`,
  not `FmtJson = Q.get("fmt","") == "json"` (the `=`/`==`/call mix is an
  ambiguous parse in Picat).

## showcase.pi -- the good-looking one (animated N-queens)

The polished showcase: a dark, ambient UI where the CP-solved N-queens board
animates -- the queens drop onto a pure checkerboard (all at once), the board
glows when solved, and it shakes when there is no solution.  A slider picks n (1..12), prev/next (or the arrow keys)
flip through the solutions, and the stats line reports the CP's own solve
time.  The presentation (CSS + a little JS) lives entirely in the mustache
template `templates/showcase.html`; the Picat side stays small and readable --
one page route, one JSON API route, the CP model:

    cd exs/webserver
    PICATPATH=../../lib2:../../lib ../../emu/picat showcase.pi    # port 8080

then open <http://127.0.0.1:8080/> (pass a free port if 8080 is taken).
The API:

    curl 'http://127.0.0.1:8080/api/solve?n=6'    # {"n":6,"ms":0,"count":4,
                                                  #  "solutions":[[2,4,6,1,3,5],...]}
    curl 'http://127.0.0.1:8080/api/solve?n=3'    # count 0 (the page shakes)
    curl -i 'http://127.0.0.1:8080/api/solve?n=13'   # 400 {"error":...}

n<=10 returns ALL solutions (92 at n=8 -- A002562; 724 at n=10, still ~7 ms);
11/12 return the first only (once/1), so the sequential loop stays snappy.
The page also accepts ?demo=[4,2,7,3,6,8,5,1]&animate=0 -- it renders that
solution instantly with no fetch and skips the entry animations (the
visual-check hook; headless-capture friendly).

## music_studio.pi -- Constrained Music Studio (the vendored composition core)

A whole third-party application remade **integral Picat**: the
constrained-music composition project (github.com/avrilfanomar/
constrained-music, PolyForm Noncommercial 1.0.0) composes melodic music
with constraint programming -- a Valence-Arousal mood model plans an
emotional transition in segments, each segment's melody is a CP solve
under a genre profile's hard + soft constraints, then expression,
humanization, accompaniment and sustain-pedal events round the piece
out.  The upstream serves that through a FastAPI **Python** server that
shells out to the picat CLI; this app replaces the server: the ~47
Picat modules of the composition core are vendored UNCHANGED in
`cmusic/` (with the upstream LICENSE), and `music_studio.pi` runs the
pipeline **in-process** in the same interpreter that serves the page --
one Picat program, no subprocess, no Python.

Run (the vendored modules join PICATPATH, the template path is
relative):

```bash
cd exs/webserver
PICATPATH=../../lib2:../../lib:cmusic ../../emu/picat music_studio.pi
# then open http://127.0.0.1:8080/
```

The page (templates/music_studio.html) sets the start/end moods on two
Valence-Arousal slider pairs, picks one of the 15 vendored genre
profiles, a duration and a randomness level, and Generate runs the CP
(~30 s per 10 s of music -- the solve is the cost; the request blocks
the single-threaded server for its duration).  The piano roll draws the
returned notes and Play renders them with the Web Audio API -- the
browser is the synth.

API: `POST /api/generate` with
`{"from_valence":V,"from_arousal":A,"to_valence":V,"to_arousal":A,
"duration":S,"randomness":R,"genre":"classical_period"}` returns the
session JSON (metadata / tempo_changes / pedal_events / notes -- the
same shape the upstream's exporters consume); an unknown genre or a
duration outside 10..600 answers 400, a failing solve 500.

What the upstream had that this does not (all of it Python): MIDI/WAV/
MP3/MusicXML/LilyPond export, the on-disk piece library, the
/api/variation and /api/config endpoints (the config the page needs is
embedded server-side into the template).

Checks: `bash test/music_studio_check.sh` (real HTTP: the page, the
genres embedded server-side, 400s, one full generation asserted with
python) and `python3 test/music_studio_visual_check.py` (headless
chromium: the page, the generate click, the meta line, the piano roll
drawn -- pixel-measured -- and no JS errors).

## queens_browser.pi -- the browser runs the Picat (in-browser N-queens)

A whole application living in the browser tab, with the Picat web
server as its file server.  The page is the fully static file
[picat_in_browser_anyserver.html](picat_in_browser_anyserver.html) --
one div and three script references, which this app returns through
its $file route; the SAME file can be served by any regular webserver
(the comment at the top of the file shows how: put it, queens_island.pi
and the webasm build in one directory, e.g. under python
http.server), because the whole application lives in the tab.  The
interactive code is
[queens_island.pi](queens_island.pi), which picat-dom.js mounts as an
island: the library boots the wasm Picat (picat.js/picat.wasm/
picat.data, served from webasm/dist by `$file` routes) and runs the
island -- lib2/dom_web.pi's el-terms render the board-size field, the
Solve button and the board, and the handlers are Picat function
clauses calling the CP **in the tab**.  The native web server never
computes anything: there are no API routes at all.

Run (needs a webasm build: `bash tools/make_webasm.sh`):

```bash
cd exs/webserver
PICATPATH=../../lib2:../../lib ../../emu/picat queens_browser.pi
# then open http://127.0.0.1:8080/
```

Routes: the page, queens_island.pi (text/plain), picat.js (application/
javascript), picat.wasm (application/wasm), picat.data (application/
octet-stream), picat-dom.js.  A first load fetches the wasm build
(~4.6 MB each, then cached); the solve itself is milliseconds.

Checks: `python3 test/queens_browser_check.py` (headless chromium: the
static routes with their content types, the island mounts, Solve runs
the CP in the tab with NO API calls -- the network log shows only
static fetches -- and the solution read from the DOM is asserted to be
a real non-attacking placement).

### The standalone anyserver demo

The page is fully static, so it also runs with NO Picat web server at
all -- a folder holding the page, the island program and the webasm
build, served by any regular webserver, delivers the wasm Picat to the
browser and the island solves queens in the tab.  Assemble it (the
folder is a build artifact, gitignored like webasm/dist):

```bash
bash test/make_anyserver_demo.sh          # exs/webserver/anyserver_demo
python3 -m http.server 8090 --directory exs/webserver/anyserver_demo
# then open http://127.0.0.1:8090/        (index.html)
```

Check it end to end (the script assembles the folder, serves it with a
plain `python3 -m http.server` and drives headless chromium through the
same solve):

```bash
python3 test/anyserver_demo_check.py
```

## Concepts these show (see doc/webserver.md for the full guide)

* **Routes are facts** `route(Method, Pattern, Handler).`, read by the library
  with `call(route,...)`.  `Pattern` is `home` (the root) or a list of segment
  strings; an unbound variable segment is a wildcard.
* **Handlers** are named FUNCTIONS `handler(Req, Path) = ResponseTerm` whose
  middle argument IS the request path -- restate the route pattern in the head
  and the variables bind.  They return a response: `html(B)`, `text(B)`,
  `json(V)`, `redirect(URL)`, `status(Code, Term)`, or
  `throw($http_error(Code, Msg))`.  (The 3-argument predicate form
  `handler(Req, Path, Resp)` also works.)
* **The catchall** `route(M, _, Handler).` declared last matches any path --
  unknown paths and requests whose handler failed land on it
  (catchall.pi); a failing handler otherwise backtracks to the next route,
  and the framework logs the fall-through.
* **Markup auto-escapes**: `el(Name, Kids)` / `el(Name, Attrs, Kids)` take
  `Key=Value` attribute pairs, escape plain strings, and return `raw(...)`
  markup so components nest; `raw(S)` carries prebuilt HTML verbatim.
* **The constructors evaluate; the `$`-terms don't**: `html(el(...))` calls the
  constructor function, whose arguments evaluate -- one line, no binding
  dance.  The `$`-forms (`$html(...)`) store their arguments UNEVALUATED, so
  with a `$`-form bind first: `S = "hi " ++ X, Resp = $html(S)`, never
  `Resp = $html("hi " ++ X)`.
* **Templates live in strings or files** -- `template_str(Tpl, Data)` renders
  an inline template (inline.pi); `template(Path, Data)` renders a file
  (todo.pi).  Same data map, same output, so a template can move between them.
* **Presentation in the template, logic in Picat** -- showcase.pi keeps its
  CSS/JS in `templates/showcase.html` and exposes the solver as a JSON route;
  the `.pi` stays ~90 readable lines.
* **`index` is a reserved predicate name** in Picat (it parses as an array
  index mode) -- hello's root handler is `home_page`, not `index`.
* The accept loop is **tail-recursive**, not `repeat, ..., fail`: Picat trails
  map mutations and a trailing `fail` would undo each request's app-scope state.