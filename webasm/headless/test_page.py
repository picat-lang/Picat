#!/usr/bin/env python3
"""Headless page test for webasm/browser/index.html (the wasm build).

Serves webasm/dist/ over http (the wasm runtime needs http, file:// is
refused) and drives the page with Playwright headless chromium.  The
page is the checkout's webasm/browser/index.html with the build-stamp
placeholder substituted, exactly as webasm/Makefile's sed does it; the
runtime files (dist/picat.js, picat.wasm, picat.data) come from the
prior `make`.  Every scenario self-asserts; the script exits 0 on
pass, 1 on fail.

Scenarios:
  boot         the runtime reaches 'ready' and the first example loads
  autosave     an edit in progress survives a page close + reopen
               (localStorage), the restored source is visible from the
               beginning (the highlight mirror, no tab switch), File >
               New clears the editors and the stored state, so a reopen
               does not resurrect them
  killyank     ctrl-K kills to the line end (the newline at the line
               end, so a second ctrl-K joins the lines), consecutive
               kills join into one ring entry, ctrl-Y yanks the run
               back and again
  inputeditor  the source/input switch keeps both contents, the pane
               label names the input file the argument names
  inputfile    a program reads the input editor's content as input.txt
               with the regular Picat predicates (open + read_line),
               run with input.txt as argument
  openfile     File > Open replaces the editor that is showing (the
                source when the source is up, the input when it is)
  tabcomp      the Tab completion: word completion, cycling, the
                mid-word caret (the replacement stays before the
                cursor), the buffer words, the import list, the
                module exports, the graphics names
  gfxrender    the webasm graphics bridge's frame renderer: a synthetic
                command stream (a rect, a disc, a line on a clear) drawn
                to an offscreen canvas, the y-flip + the colors checked
  gfxpane      the graphics pane: the gfx button shows the full-screen
                overlay, the rAF loop reads /gfx_frame and draws it to
                the canvas (a synthetic frame, the center + a corner
                checked at any viewport size), the close button and Esc
                hide it, and the ⛶ button in the pane's head makes it
                full-screen (both panes away, the canvas over the whole
                window) with the source/input/output/gfx tab strip in
                its head to switch back
  gfxweb       the end-to-end bridge under webasm: a user's program
                writing import graphics. (the unmodified form) draws +
                show()s, the gfx_web backend (preloaded as /graphics.pi)
                writes /gfx_frame, the page draws it to the canvas -- the
                whole Picat -> /gfx_frame -> canvas chain for unmodified
                user code
  nopol        the completion pool holds only names that are in scope
                without an import (the default modules basic, math,
                io, sys per the Picat docs); a buffer that does not
                import cp/sat/util never sees their names, an explicit
                import brings them in
   keys         ctrl-/ toggles % line comments (the current line or a
                selection, the marker at the indent, blank lines
                skipped), ctrl-S saves what is showing as a download
                (the source or the input file)
   stoprun      the Run buttons double as the STOP buttons while a
                program runs (red, "Stop"): the click ends a yielding
                run at its next sleep (rc 130, "[stopped ...]", the
                state 'idle -- stopped'), the next Run works as usual,
                and a Stop click queued during a synchronous run does
                not restart the program
   gfxexamples  the eight graphics examples of exs/animation/ are
                packed into /examples with the x-graphics- prefix (the
                page's examples dropdown): the packed copies exist and
                match the sources byte for byte, and one of them
                (balls) is selected from the dropdown, run, and ended
                with the STOP button
   gfx3dsphere  the instanced-sphere draw, deterministically: a
                synthetic single sphere at a known camera distance must
                render as its analytic disc (the arrays-instanced draw
                this guards against rendered garbage in Chrome and pure
                black in strict browsers), centred, with an empty GL
                error queue
   gftouch      the examination gestures with TOUCH (real CDP touch
                events): the drag pans, the two-finger pinch zooms, a
                tap is a click -- the pointer-event capture the report
                asked for ("touch did not work, only the mouse")
   gfbare       the BARE-form frame loop (clear/rect/show without
                holding Win): it must be paced, not spun -- the global
                map hands out deep copies, so the gfx_tick stamp only
                survives if the show path puts the window back; the
                capped loop takes seconds (a spun one finishes in
                milliseconds), an uncapped one keeps the page
                responsive, and a bare poll/quit loop ends on 'q'

Usage:  python3 webasm/headless/test_page.py [--headless]
Requires: playwright (pip install playwright), the prior `make` in
webasm/ (dist/picat.js + picat.wasm + picat.data exist).
"""

import argparse
import functools
import http.server
import math
import socketserver
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent   # webasm/
DIST = ROOT / "dist"
BROWSER = ROOT / "browser" / "index.html"

READER_PROGRAM = """% an argument named input.txt is passed, so the run calls main/1;
% read_file_lines(File) is the regular Picat file idiom
import util.
main(_) =>
    Ls = read_file_lines("input.txt"),
    foreach (L in Ls) println(L) end.
"""


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=str(DIST), **kw)

    def log_message(self, *a):     # keep the test output clean
        pass


def serve():
    """Serve dist/ on a free port; returns (server, url)."""
    with socketserver.TCPServer(("127.0.0.1", 0), Handler) as srv:
        port = srv.server_address[1]
    srv = socketserver.TCPServer(("127.0.0.1", port), Handler)
    srv.allow_reuse_address = True
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    return srv, f"http://127.0.0.1:{port}/index.html"


def wait_ready(page, timeout=180000):
    """Wait for the wasm runtime to reach the ready state."""
    page.wait_for_function(
        "document.getElementById('state').textContent.includes('ready')",
        timeout=timeout)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--headless", action="store_true", default=True)
    args = ap.parse_args()

    from playwright.sync_api import sync_playwright

    srv, url = serve()
    failures = []

    def check(name, cond, msg=""):
        if cond:
            print(f"  ok: {name}")
        else:
            print(f"  FAIL: {name} {msg}")
            failures.append(name)

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        ctx = browser.new_context(accept_downloads=True)  # the ctrl-S save
        page = ctx.new_page()
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))

        print("boot:")
        page.goto(url)
        wait_ready(page)
        val = page.input_value("#editor")
        check("the runtime reaches ready", True)
        check("the first example loaded", val.strip() != "")

        print("autosave:")
        page.fill("#editor", "% the edit in progress marker")
        page.reload()
        wait_ready(page)
        check("the edit in progress came back after a close + reopen",
              "the edit in progress marker" in page.input_value("#editor"))
        check("the restored source is visible from the beginning "
              "(the highlight mirror shows it, no tab switch needed)",
              "the edit in progress marker" in page.text_content("#hl"))
        page.click("#filemenu-btn")
        page.click("#new-file")
        check("New cleared the editor", page.input_value("#editor") == "")
        check("New dropped the stored source",
              page.evaluate("localStorage.getItem('picat.src')") is None)
        page.reload()
        wait_ready(page)
        check("a reopen does not resurrect the cleared content",
              "the edit in progress marker" not in page.input_value("#editor"))

        print("inputeditor:")
        page.fill("#editor", "main => println(1).")
        page.click("#mode-input")
        check("the pane label names the input file",
              page.text_content("#srcname").strip() == "input — input.txt")
        page.fill("#editor", "line one\nline two")
        page.click("#mode-src")
        check("the source content is kept across the switch",
              page.input_value("#editor") == "main => println(1).")
        page.click("#mode-input")
        check("the input content is kept across the switch",
              page.input_value("#editor") == "line one\nline two")
        check("the source is still stored while editing the input",
              "main => println(1)." in page.evaluate(
                  "localStorage.getItem('picat.src')"))

        print("killyank:")
        page.click("#mode-src")
        page.fill("#editor", "abc def\nsecond line\nthird")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.selectionStart = e.selectionEnd = 7;")
        page.keyboard.press("Control+k")
        check("ctrl-K at the line end kills the newline (joins the lines)",
              page.input_value("#editor") == "abc defsecond line\nthird")
        page.keyboard.press("Control+y")
        check("ctrl-Y yanks the killed newline back",
              page.input_value("#editor") == "abc def\nsecond line\nthird")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.selectionStart = e.selectionEnd = 14;")
        page.keyboard.press("Control+k")
        check("ctrl-K mid-line kills to the line end",
              page.input_value("#editor") == "abc def\nsecond\nthird")
        page.keyboard.press("Control+k")
        check("a second ctrl-K kills the newline and joins the run",
              page.input_value("#editor") == "abc def\nsecondthird")
        page.keyboard.press("Control+y")
        check("ctrl-Y yanks the whole run (the two kills are one entry)",
              page.input_value("#editor") == "abc def\nsecond line\nthird")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.selectionStart = e.selectionEnd = 0;")
        page.keyboard.press("Control+y")
        check("ctrl-Y yanks again (the ring keeps the entry)",
              page.input_value("#editor") ==
              " line\nabc def\nsecond line\nthird")

        print("inputfile:")
        page.click("#mode-src")
        page.fill("#editor", READER_PROGRAM)
        page.fill("#argsbox", "input.txt")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("the input file was written into the wasm FS",
              "/input.txt written" in term)
        check("the program read it with the regular Picat predicates",
              "line one" in term and "line two" in term)

        print("openfile:")
        with tempfile.NamedTemporaryFile("w", suffix=".txt",
                                         delete=False) as f:
            f.write("from a file\n")
            tmp = f.name
        with tempfile.NamedTemporaryFile("w", suffix=".pi",
                                         delete=False) as f:
            f.write("main => println(9).\n")
            tmp2 = f.name
        page.click("#mode-input")
        page.set_input_files("#file-input", tmp)
        page.wait_for_function(
            "document.getElementById('editor').value.includes('from a file')")
        check("Open replaces the input editor when the input is up",
              page.input_value("#editor").strip() == "from a file")
        page.click("#mode-src")
        page.set_input_files("#file-input", tmp2)
        page.wait_for_function(
            "document.getElementById('editor').value.includes('println(9)')")
        check("Open replaces the source editor when the source is up",
              "println(9)" in page.input_value("#editor"))
        check("the input was not overwritten by the source Open",
              "println(9)" not in page.evaluate(
                  "localStorage.getItem('picat.input')"))

        print("tabcomp:")
        page.fill("#editor", "main => pri")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("Tab completed the word (the first candidate)",
              page.input_value("#editor") == "main => print",
              repr(page.input_value("#editor")))
        page.keyboard.press("Tab")
        check("Tab cycled to the next candidate",
              page.input_value("#editor") == "main => printf",
              repr(page.input_value("#editor")))
        page.keyboard.press("Tab")
        check("Tab cycled again",
              page.input_value("#editor") == "main => println",
              repr(page.input_value("#editor")))
        page.keyboard.press("Shift+Tab")
        check("Shift-Tab cycled back",
              page.input_value("#editor") == "main => printf",
              repr(page.input_value("#editor")))
        page.fill("#editor", "main => ")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("Tab with no candidate kept the four-space insert",
              page.input_value("#editor") == "main =>     ",
              repr(page.input_value("#editor")))
        # a mid-word caret: the cursor sits after "ne" inside the word
        # "nearray" -- only the text BEFORE the cursor is replaced (the
        # shell way): the candidate new_array lands before the cursor,
        # the tail "array" stays after it; the duplicate candidate
        # "nearray" (the word the user already has) is not offered
        page.fill("#editor", "main => nearray")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(10, 10);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("a mid-word caret completes before the cursor "
              "(new_array, the tail untouched)",
              page.input_value("#editor") == "main => new_arrayarray",
              repr(page.input_value("#editor")))
        page.keyboard.press("Tab")
        check("the mid-word session cycles before the cursor too",
              page.input_value("#editor") == "main => new_maparray",
              repr(page.input_value("#editor")))
        page.click("#mode-input")
        page.fill("#editor", "zzalpha\nzzal")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("the input view completes from the buffer words",
              page.input_value("#editor") == "zzalpha\nzzalpha",
              repr(page.input_value("#editor")))
        page.click("#mode-src")

        print("keys:")
        # ctrl-/: the current line (no selection) toggles a % comment
        page.fill("#editor", "main => println(1)\n    println(2)")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(0, 0);e.focus()")
        page.keyboard.press("Control+/")
        check("ctrl-/ commented the current line",
              page.input_value("#editor")
              == "% main => println(1)\n    println(2)",
              repr(page.input_value("#editor")))
        page.keyboard.press("Control+/")
        check("ctrl-/ toggled the line back off",
              page.input_value("#editor")
              == "main => println(1)\n    println(2)",
              repr(page.input_value("#editor")))
        # a selection spanning lines: the marker at the first non-blank
        page.fill("#editor", "    a,\n    b.")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(0, e.value.length);e.focus()")
        page.keyboard.press("Control+/")
        check("ctrl-/ commented a selection (the marker at the indent)",
              page.input_value("#editor") == "    % a,\n    % b.",
              repr(page.input_value("#editor")))
        page.keyboard.press("Control+/")
        check("ctrl-/ uncommented the selection",
              page.input_value("#editor") == "    a,\n    b.",
              repr(page.input_value("#editor")))
        # blank lines are skipped inside a selection
        page.fill("#editor", "a,\n\nb.")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(0, e.value.length);e.focus()")
        page.keyboard.press("Control+/")
        check("ctrl-/ skipped the blank line in a selection",
              page.input_value("#editor") == "% a,\n\n% b.",
              repr(page.input_value("#editor")))
        # ctrl-S: saves what is showing as a download (the source name
        # comes from the module line)
        page.fill("#editor", "module keys_test.\nmain=>println(1).")
        page.evaluate("var e = document.getElementById('editor');e.focus()")
        with page.expect_download() as dl:
            page.keyboard.press("Control+s")
        d = dl.value
        check("ctrl-S saved the source (the module name)",
              d.suggested_filename == "keys_test.pi",
              d.suggested_filename)
        check("ctrl-S saved the editor's content",
              "module keys_test." in open(d.path()).read())
        # ctrl-S in input mode saves the input file (the name the
        # argument names; the argsbox is empty here, so input.txt)
        page.click("#mode-input")
        page.fill("#editor", "in1\nin2")
        page.evaluate("var e = document.getElementById('editor');e.focus()")
        with page.expect_download() as dl:
            page.keyboard.press("Control+s")
        d = dl.value
        check("ctrl-S saved the input file (the input name)",
              d.suggested_filename == "input.txt",
              d.suggested_filename)
        check("ctrl-S saved the input's content",
              open(d.path()).read() == "in1\nin2")
        page.click("#mode-src")
        # Tab right after a dot (no prefix) completes the module's
        # exports -- the qualified context
        page.fill("#editor", "import cp.\nmain => cp.")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(e.value.length, e.value.length);"
                      "e.focus()")
        page.keyboard.press("Tab")
        check("Tab after a dot completes the module's exports",
              page.input_value("#editor") == "import cp.\nmain => cp.acyclic",
              repr(page.input_value("#editor")))
        # ctrl-space completes with no prefix (the whole pool), and
        # never inserts four spaces
        page.fill("#editor", "main => ")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(e.value.length, e.value.length);"
                      "e.focus()")
        page.keyboard.press("Control+Space")
        check("ctrl-space offers the pool with no prefix",
              page.input_value("#editor") == "main => abort",
              repr(page.input_value("#editor")))
        page.keyboard.press("Tab")
        check("ctrl-space's session cycles like Tab's",
              page.input_value("#editor") == "main => abs",
              repr(page.input_value("#editor")))

        print("nopol:")
        # the pool holds only names in scope without an import (the
        # Picat docs: basic, math, io, sys are imported by default) --
        # cp/sat/util names enter only through an explicit import
        page.fill("#editor", "main => lab")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(e.value.length, e.value.length);"
                      "e.focus()")
        page.keyboard.press("Tab")
        check("a plain word never offers an unimported cp name (labeling)",
              page.input_value("#editor") == "main => lab    ",
              repr(page.input_value("#editor")))
        page.fill("#editor", "main => sol")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(e.value.length, e.value.length);"
                      "e.focus()")
        page.keyboard.press("Tab")
        check("a plain word never offers an unimported cp name (solve)",
              page.input_value("#editor") == "main => sol    ",
              repr(page.input_value("#editor")))
        page.fill("#editor", "import cp.\nmain => sol")
        page.evaluate("var e = document.getElementById('editor');"
                      "e.setSelectionRange(e.value.length, e.value.length);"
                      "e.focus()")
        page.keyboard.press("Tab")
        check("an explicit import brings the cp names in (solve)",
              page.input_value("#editor") == "import cp.\nmain => solve",
              repr(page.input_value("#editor")))

        print("gfxrender:")
        # the webasm graphics bridge's frame renderer: a synthetic
        # command stream (a red rect, a green disc, a blue line on a
        # black clear) drawn to an offscreen canvas.  The library's
        # window pixels are y-up, the canvas y-down, so on a 300x200
        # canvas the rect centered at (100, 100) lands at canvas
        # (100, 100), the disc at (200, 100) at (200, 100) and the
        # line at y=10 at canvas y=190
        frame = ("clear 0 0 0\n"
                 "rect 100 100 50 40 255 0 0 0\n"
                 "disc 200 100 30 0 255 0 1\n"
                 "line 10 10 100 10 3 0 0 255 2\n")
        res = page.evaluate(
            """(frame) => {
                var cv = document.createElement('canvas');
                cv.width = 300; cv.height = 200;
                var ok = window.gfxRenderFrame(cv, frame);
                var ctx = cv.getContext('2d');
                var px = function (x, y) {
                    var d = ctx.getImageData(x, y, 1, 1).data;
                    return [d[0], d[1], d[2]];
                };
                return { ok: ok, bg: px(5, 195), rect: px(100, 100),
                         disc: px(200, 100), line: px(50, 190) };
            }""",
            frame)
        check("the frame renderer runs", res["ok"] is True, str(res))
        check("the clear fills the background black",
              res["bg"] == [0, 0, 0], str(res["bg"]))
        check("the rect draws red at its center",
              res["rect"] == [255, 0, 0], str(res["rect"]))
        check("the disc draws green at its center",
              res["disc"][1] > 200 and res["disc"][0] < 60,
              str(res["disc"]))
        check("the line draws blue",
              res["line"][2] > 200 and res["line"][0] < 60,
              str(res["line"]))

        print("gfxpane:")
        # the graphics pane (increment 2): the gfx button shows it, the
        # requestAnimationFrame loop reads /gfx_frame and draws it to the
        # canvas, the close button and Esc hide it.  A synthetic frame (a
        # clear + a rect centered on the canvas) is written to /gfx_frame,
        # the loop renders it, and the canvas is checked at its center
        # (the rect) and a corner (the clear) -- so the check holds at any
        # viewport size.  The pane's PLACEMENT is checked at the end: in
        # the split view it docks UNDER the terminal (the right column
        # splits in two, the editor keeps the full height); in a
        # single-pane mode it is the full-screen overlay it was before;
        # hiding it gives the terminal its full column back.
        page.click("#gfxbtn")
        check("the gfx button shows the graphics pane",
              page.evaluate(
                  "document.getElementById('gfx-overlay').hidden === false"))
        rc = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var W = cv.width, H = cv.height;
                var cx = Math.round(W / 2), cy = Math.round(H / 2);
                var frame = "clear 10 20 30\\n"
                          + "rect " + cx + " " + cy + " 60 60 255 0 0 0\\n";
                M.FS.writeFile('/gfx_frame', frame, { encoding: 'utf8' });
                return { W: W, H: H, cx: cx, cy: cy };
            }""")
        page.wait_for_timeout(200)          # let the rAF loop run a few frames
        px = page.evaluate(
            """(rc) => {
                var cv = document.getElementById('gfx-canvas');
                var ctx = cv.getContext('2d');
                var at = function (x, y) {
                    var d = ctx.getImageData(x, y, 1, 1).data;
                    return [d[0], d[1], d[2]];
                };
                return { center: at(rc.cx, rc.cy), corner: at(2, 2) };
            }""",
            rc)
        check("the pane's canvas is sized to it",
              rc["W"] > 50 and rc["H"] > 50, str(rc))
        check("the loop drew the centered rect (red at the center)",
              px["center"][0] > 200 and px["center"][1] < 60, str(px))
        check("the loop drew the clear (dark blue at a corner)",
              px["corner"][2] > 20 and px["corner"][0] < 20, str(px))
        page.click("#gfx-close")
        check("the close button hides the graphics pane",
              page.evaluate(
                  "document.getElementById('gfx-overlay').hidden === true"))
        page.click("#gfxbtn")
        page.keyboard.press("Escape")
        check("Escape hides the graphics pane",
              page.evaluate(
                  "document.getElementById('gfx-overlay').hidden === true"))

        # the placement: in the SPLIT view the pane docks UNDER the
        # terminal (the right column splits in two, the editor keeps the
        # full height); in a SINGLE-PANE mode it is the full-screen
        # overlay it was before; hiding it gives the terminal its full
        # column back
        page.click("#gfxbtn")
        page.wait_for_timeout(150)
        geo = page.evaluate(
            """() => {
                var r = function (id) {
                    var b = document.getElementById(id)
                              .getBoundingClientRect();
                    return [b.x, b.y, b.width, b.height];
                };
                return { ov: r('gfx-overlay'), tm: r('termpane'),
                         ed: r('editpane') };
            }""")
        ov, tm, ed = geo["ov"], geo["tm"], geo["ed"]
        check("in the split view the pane docks under the terminal, in "
              "the same column",
              ov[1] >= tm[1] + tm[3] - 2 and abs(ov[0] - tm[0]) < 2
              and abs(ov[2] - tm[2]) < 2, str(geo))
        check("the right column splits in two (the halves about equal)",
              abs(tm[3] - ov[3]) < 30, str(geo))
        check("the editor keeps the full height beside the split column",
              ed[3] > tm[3] + 50, str(geo))
        page.click("#termfull")
        page.wait_for_timeout(150)
        geo2 = page.evaluate(
            """() => {
                var b = document.getElementById('gfx-overlay')
                          .getBoundingClientRect();
                return [b.x, b.y, b.width, b.height,
                        window.innerWidth, window.innerHeight];
            }""")
        check("in the single-pane (term-full) mode the pane is the "
              "overlay: fixed, full width, under the toolbar and above "
              "the footer (the controls stay reachable)",
              geo2[0] == 0 and geo2[1] > 0
              and abs(geo2[2] - geo2[4]) < 2
              and geo2[1] + geo2[3] < geo2[5],
              str(geo2))
        page.keyboard.press("Escape")   # hide the overlay
        page.wait_for_timeout(100)
        page.click("#termfull")         # back to the split view
        page.wait_for_timeout(150)
        geo3 = page.evaluate(
            """() => {
                var r = function (id) {
                    var b = document.getElementById(id)
                              .getBoundingClientRect();
                    return [b.x, b.y, b.width, b.height];
                };
                return { tm: r('termpane'), ed: r('editpane'),
                         hidden: document.getElementById('gfx-overlay')
                                   .hidden };
            }""")
        check("hiding the pane gives the terminal its full column back",
              geo3["hidden"] and abs(geo3["tm"][3] - geo3["ed"][3]) < 5,
              str(geo3))

        # the graphics pane's own full-screen mode: the ⛶ button in its
        # head -- both panes away, the canvas over the whole window
        # (footer included), the source/input/output/gfx tab strip in
        # the head to switch back
        page.click("#gfxbtn")
        page.wait_for_timeout(150)
        page.click("#gfxfull")
        page.wait_for_timeout(150)
        geo4 = page.evaluate(
            """() => {
                var vis = function (id) {
                    return getComputedStyle(
                        document.getElementById(id)).display !== 'none';
                };
                var b = document.getElementById('gfx-overlay')
                          .getBoundingClientRect();
                return { x: b.x, y: b.y, w: b.width, h: b.height,
                         W: window.innerWidth, H: window.innerHeight,
                         ed: vis('editpane'), tm: vis('termpane'),
                         tabs: vis('tabs-gfx'),
                         full: document.body.classList
                                   .contains('gfx-full') };
            }""")
        check("the ⛶ button makes the graphics pane full-screen (both "
              "panes away, the canvas over the whole window)",
              geo4["full"] and not geo4["ed"] and not geo4["tm"]
              and geo4["x"] == 0 and geo4["y"] == 0
              and abs(geo4["w"] - geo4["W"]) < 2
              and abs(geo4["h"] - geo4["H"]) < 2, str(geo4))
        check("the full-screen graphics view carries the source/input/"
              "output/gfx tab strip",
              geo4["tabs"])
        page.click("#tabs-gfx [data-view=output]")
        page.wait_for_timeout(150)
        check("the output tab leaves the full-screen graphics view (the "
              "terminal full-screen, the mode cleared)",
              "term-full" in (page.get_attribute("body", "class") or "")
              and not page.evaluate(
                  "document.body.classList.contains('gfx-full')"))
        page.click("#termfull")   # back to the split (the pane stays up)
        page.wait_for_timeout(150)
        page.click("#gfxfull")
        page.wait_for_timeout(150)
        page.click("#gfxfull")    # and back out through the same button
        page.wait_for_timeout(150)
        check("the ⛶ button toggles back to the split view with the pane "
              "docked",
              not page.evaluate(
                  "document.body.classList.contains('gfx-full')")
              and "gfx-dock" in (page.get_attribute("body", "class") or "")
              and not page.evaluate(
                  "document.getElementById('gfx-overlay').hidden"),
              str(page.get_attribute("body", "class")))
        page.click("#gfx-close")

        print("gfxweb:")
        # the end-to-end bridge, in the wasm runtime: a user's Picat
        # program writing  import graphics.  (the unmodified form -- it
        # works natively and, under webasm, against the gfx_web backend
        # the build preloads as /graphics.pi) opens a window, draws a red
        # rect, and show()s it.  show() serializes the scene to
        # /gfx_frame; the page's requestAnimationFrame loop reads it and
        # draws it to the graphics pane canvas.  This proves the whole
        # chain  Picat -> /gfx_frame -> the canvas  working under webasm
        # for unmodified user code.
        # The editor and the Run come FIRST, as the established order:
        # in the single-pane modes the graphics pane is a full-screen
        # layer that intercepts pointer events (in the split view it
        # docks under the terminal and does not cover the toolbar, but
        # run-first keeps the scenario placement-independent).  The
        # program writes /gfx_frame during the run; showing the pane
        # afterwards starts the loop, which draws the frame already there.
        page.click("#mode-src")
        # clear any leftover arguments: the inputfile scenario set the
        # args box to "input.txt", which makes the run write /input.txt
        # and call main/1 -- but this program is main/0
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    color(255, 0, 0),\n"
                  "    rect(100, 100, 50, 40),\n"
                  "    show(),\n"
                  "    println(\"graphics rendered in webasm\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("import graphics. loads and runs in the webasm runtime",
              "graphics rendered in webasm" in term, term[-200:])
        frame = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_frame',"
            " {encoding: 'utf8'}); } catch (e) { return null; } })()")
        check("the program wrote the /gfx_frame command stream",
              frame is not None and "rect 100 100 50 40 255 0 0" in frame,
              str(frame)[:120])
        page.evaluate("window.gfxShow(true)")   # start the loop, draw the frame
        page.wait_for_timeout(300)
        corner = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d').getImageData(2, 2, 1, 1).data;
                return [d[0], d[1], d[2]];
            }""")
        check("the page drew /gfx_frame to the canvas (the background)",
              corner[0] > 230 and corner[1] > 230 and corner[2] > 230,
              str(corner))
        page.evaluate("window.gfxShow(false)")

        # the high-level plotting layer, end to end in the wasm runtime:
        # the same unmodified  import graphics.  now drives axes/plot_xy
        # (the layer ported from graphics.pi into the gfx_web backend),
        # which serialize to /gfx_frame at the data->pixel coordinates and
        # draw onto the canvas -- proving the ported plotting layer works
        # in the browser, not only natively.  The editor/Run come first
        # (the overlay is hidden again), as above.
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    axes(40, 30, 220, 140, 0, 10, 0, 100),\n"
                  "    plot_xy([1, 2, 3, 4], [10, 40, 30, 70]),\n"
                  "    show(),\n"
                  "    println(\"plot rendered in webasm\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("import graphics. runs axes/plot_xy in the webasm runtime",
              "plot rendered in webasm" in term, term[-200:])
        frame = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_frame',"
            " {encoding: 'utf8'}); } catch (e) { return null; } })()")
        # axes(40,30,220,140,0,10,0,100):  ax_px(x)=40+22x, ax_py(y)=30+1.4y,
        # so the first segment (1,10)->(2,40) maps to (62,44)->(84,86)
        check("the plot serialized to /gfx_frame at the data->pixel coords",
              frame is not None
              and "line 62.0 44.0 84.0 86.0 2 70 120 180 1.0" in frame,
              str(frame)[:160])
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        drew = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var W = cv.width, H = cv.height;
                var d = cv.getContext('2d').getImageData(0, 0, W, H).data;
                var n = 0, minx = 1e9, maxx = -1;
                for (var y = 0; y < H; y++)
                  for (var x = 0; x < W; x++) {
                    var i = (y * W + x) * 4;
                    if (d[i] < 235 || d[i+1] < 235 || d[i+2] < 235) {
                      n++;
                      if (x < minx) minx = x;
                      if (x > maxx) maxx = x;
                    }
                  }
                return [n, maxx < 0 ? 0 : maxx - minx];
            }""")
        check("the plot drew onto the canvas (the grid + the polyline)",
              drew[0] > 50, str(drew))
        # the scene fills the pane: with /gfx_size "300 200" the page maps
        # the 300x200 scene onto the larger canvas, so the plot spans well
        # beyond the ~220px-wide top-left region an unscaled 1:1 render
        # would confine it to (the scene-to-canvas scaling, increment 4)
        check("the scene scaled to fill the pane (the plot spans beyond "
              "the unscaled width)",
              drew[1] > 300, str(drew))
        page.evaluate("window.gfxShow(false)")

        print("gfxexamine:")
        # the 2D examination, end to end in the wasm runtime: a user's
        # program writing  import graphics.  draws a scene, autofits it
        # and calls examine2d() -- the blocking interactive loop.
        # examine2d raises the graphics pane itself (bp.gfx_show),
        # publishes the current view region to /gfx_size (size + origin),
        # and reads the pointer/wheel/key gestures back from /gfx_events
        # (the single state-snapshot line the page's canvas listeners
        # write).  This drives the wheel (a zoom around the pointer), a
        # drag (a pan) and esc (the quit), proving the whole examination
        # chain -- Picat -> /gfx_events -> the view -> /gfx_size -> the
        # canvas -- works under webasm for unmodified user code.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(400, 300),\n"
                  "    color(220, 30, 30), rect(200, 150, 160, 110),\n"
                  "    color(20, 60, 200), disc(200, 150, 55),\n"
                  "    autofit(),\n"
                  "    examine2d(),\n"
                  "    println(\"examine ended\").\n")
        page.click("#run")
        # examine2d raises the pane itself (bp.gfx_show); wait for it
        page.wait_for_function(
            "document.getElementById('gfx-overlay').hidden === false",
            timeout=60000)
        check("examine2d raised the graphics pane (bp.gfx_show)", True)
        # wait for the view region (/gfx_size, four numeric values)
        page.wait_for_function(
            "(function () { try { var s = M.FS.readFile('/gfx_size',"
            "{encoding: 'utf8'}).trim().split(/\\s+/); "
            "return s.length === 4 && s.every(function (v) { "
            "return !isNaN(parseFloat(v)); }); } catch (e) { "
            "return false; } })()", timeout=60000)
        page.wait_for_timeout(400)
        drew = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var W = cv.width, H = cv.height;
                var d = cv.getContext('2d').getImageData(0, 0, W, H).data;
                var n = 0;
                for (var i = 0; i < d.length; i += 4)
                  if (d[i] < 235 || d[i+1] < 235 || d[i+2] < 235) n++;
                return n;
            }""")
        check("examine2d drew the scene to the canvas", drew > 2000,
              str(drew))

        def read_gfx_size():
            return page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_size',"
                "{encoding: 'utf8'}).trim(); } catch (e) { return ''; } })()")

        # the VISUAL signature of the canvas: the examination's gesture
        # checks below are FS-level (/gfx_size moves) -- this one proves
        # the page actually REDRAWS at the moved view (the regression:
        # a frame-only dirty key never redrew an examination, whose
        # /gfx_frame stays byte-identical while the view moves via
        # /gfx_size -- the gestures looked dead on the canvas)
        def canvas_sig():
            return page.evaluate(
                """() => {
                    var cv = document.getElementById('gfx-canvas');
                    var d = cv.getContext('2d').getImageData(
                        0, 0, cv.width, cv.height).data;
                    var h = 0;
                    for (var i = 0; i < d.length; i += 97)
                      h = (h * 31 + d[i]) >>> 0;
                    return h;
                }""")

        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-canvas')
                   .getBoundingClientRect();
                   return [r.x, r.y, r.width, r.height]; }""")
        cx = box[0] + box[2] / 2
        cy = box[1] + box[3] / 2
        # the wheel zoom changes the view region (the zoom factor)
        s0 = read_gfx_size()
        g0 = canvas_sig()
        page.mouse.move(cx, cy)
        page.mouse.wheel(0, -400)
        page.wait_for_timeout(400)
        s1 = read_gfx_size()
        check("the wheel zoom changed the view region (/gfx_size)",
              s0 != s1, s0 + " -> " + s1)
        g1 = canvas_sig()
        check("the wheel zoom is VISIBLE (the canvas redrew at the new "
              "view)", g0 != g1, str(g0) + " -> " + str(g1))
        # the drag pan changes the view region (the origin)
        page.mouse.down()
        page.wait_for_timeout(120)
        page.mouse.move(cx + 90, cy)
        page.wait_for_timeout(160)
        page.mouse.up()
        page.wait_for_timeout(250)
        s2 = read_gfx_size()
        check("the drag pan changed the view region (/gfx_size)",
              s1 != s2, s1 + " -> " + s2)
        g2 = canvas_sig()
        check("the drag pan is VISIBLE (the canvas redrew at the new "
              "view)", g1 != g2, str(g1) + " -> " + str(g2))
        # esc ends the examination and the run
        page.keyboard.press("Escape")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=60000)
        term = page.text_content("#terminal")
        check("esc ended examine2d and the run reported its end",
              "examine ended" in term, term[-200:])
        page.evaluate("window.gfxShow(false)")

        print("gftouch:")
        # the examination gestures with TOUCH (the report: "interaction
        # in examination and examine2d doesn't work with touch, only
        # with the mouse"): the page listens for POINTER events (mouse,
        # touch and pen alike) and the canvases carry touch-action:none,
        # so a touch drag reaches the page as a pan and two fingers
        # PINCH into the wheel zoom.  Driven with real touch events
        # (CDP Input.dispatchTouchEvent -> the browser's touch-to-
        # pointer pipeline), on a fresh examine2d run.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(400, 300),\n"
                  "    color(220, 30, 30), rect(200, 150, 160, 110),\n"
                  "    color(20, 60, 200), disc(200, 150, 55),\n"
                  "    autofit(),\n"
                  "    examine2d(),\n"
                  "    println(\"touch examine ended\").\n")
        page.click("#run")
        page.wait_for_function(
            "(function () { try { var s = M.FS.readFile('/gfx_size',"
            "{encoding: 'utf8'}).trim().split(/\\s+/); "
            "return s.length === 4 && s.every(function (v) { "
            "return !isNaN(parseFloat(v)); }); } catch (e) { "
            "return false; } })()", timeout=60000)
        page.wait_for_timeout(300)
        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-canvas')
                   .getBoundingClientRect();
               return [r.x + r.width / 2, r.y + r.height / 2]; }""")
        cx, cy = box
        client = page.context.new_cdp_session(page)

        def touch(kind, pts):
            client.send("Input.dispatchTouchEvent",
                        {"type": kind,
                         "touchPoints": [{"x": p[0], "y": p[1]}
                                         for p in pts]})

        def read_size():
            return page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_size',"
                "{encoding: 'utf8'}).trim(); } catch (e) { "
                "return ''; } })()")

        def read_clicks():
            return page.evaluate(
                "(function () { try { var L = M.FS.readFile('/gfx_events',"
                "{encoding: 'utf8'}).trim().split('\\n'); "
                "return L.length >= 7 ? L[6] : '?'; "
                "} catch (e) { return '?'; } })()")

        # the touch drag pans (the view region moves)
        s0 = read_size()
        touch("touchStart", [(cx, cy)])
        for k in (1, 2, 3, 4):
            touch("touchMove", [(cx + 15 * k, cy + 8 * k)])
            page.wait_for_timeout(40)
        touch("touchEnd", [])
        page.wait_for_timeout(400)
        s1 = read_size()
        check("the touch drag pans the examination (view region moves)",
              s0 != s1 and s1 != "", s0 + " -> " + s1)
        # the two-finger pinch zooms (the wheel accumulator moves)
        touch("touchStart", [(cx - 30, cy), (cx + 30, cy)])
        for k in (1, 2, 3, 4, 5):
            touch("touchMove",
                  [(cx - 30 - 12 * k, cy), (cx + 30 + 12 * k, cy)])
            page.wait_for_timeout(40)
        touch("touchEnd", [])
        page.wait_for_timeout(400)
        s2 = read_size()
        check("the two-finger pinch zooms the examination",
              s1 != s2 and s2 != "", s1 + " -> " + s2)
        # a tap is a click (the take_events path)
        c0 = read_clicks()
        touch("touchStart", [(cx, cy)])
        page.wait_for_timeout(60)
        touch("touchEnd", [])
        page.wait_for_timeout(300)
        c1 = read_clicks()
        check("a touch tap is a click (clickSeq moves)",
              c0 != "?" and c1 != "?" and int(c1) > int(c0),
              c0 + " -> " + c1)
        # clean up: esc ends the examination (the keyboard is fine here)
        page.keyboard.press("Escape")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=60000)

        print("gfbare:")
        # the BARE-form frame loop -- clear()/rect()/show() with no Win
        # held -- which used to freeze the page: the global map hands out
        # deep copies, so the gfx_tick pacing stamp died with the copy
        # every frame (each frame looked like the first, no gfx_yield,
        # the run spun inside one wasm call and never returned to the
        # page's event loop).  The show path now puts the window back
        # (gfx_store), so the bare loop paces like the Win form.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    loop(0).\n"
                  "loop(N) =>\n"
                  "    N >= 300 ->\n"
                  "        println(\"300 bare frames done\")\n"
                  "    ;\n"
                  "        N1 = N + 1,\n"
                  "        clear(),\n"
                  "        rect(50 + (N1 mod 200), 100, 30, 30),\n"
                  "        show(),\n"
                  "        loop(N1).\n")
        page.click("#run")
        t_bare = time.time()
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle')", timeout=60000)
        dt_bare = time.time() - t_bare
        term = page.text_content("#terminal")
        check("the capped bare-form loop is PACED, not spun (300 frames"
              " take seconds, not milliseconds)",
              "300 bare frames done" in term and dt_bare > 1.5,
              "%.2f s" % dt_bare)
        # an uncapped bare loop: the page must stay responsive mid-run
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    hold().\n"
                  "hold() =>\n"
                  "    clear(),\n"
                  "    rect(100, 100, 60, 60),\n"
                  "    show(),\n"
                  "    poll(),\n"
                  "    ( quit() -> true ; hold() ).\n")
        page.click("#run")
        page.wait_for_timeout(1500)
        check("an uncapped bare-form loop keeps the page responsive (the"
              " run yields every frame)", page.evaluate("1 + 1") == 2, "")
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        page.keyboard.press("q")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=60000)
        term = page.text_content("#terminal")
        check("the bare poll/quit loop ends on a real 'q' (the quit flag"
              " survives poll())", "error" not in term.lower(),
              term[-200:])
        page.evaluate("window.gfxShow(false)")

        print("gfxplot3d:")
        # the 3D point plot, end to end in the wasm runtime: a user's
        # program writing  import graphics.  calls plot3d/4 -- the
        # one-call 3D point cloud.  plot3d serializes the cloud + the
        # orbit camera to /gfx_3d, raises the pane and enters the
        # interactive examination (the blocking loop).  The page's WebGL
        # renderer reads /gfx_3d, builds the perspective frustum + the
        # orbit model-view and draws the points as instanced lit
        # spheres on the 3D canvas (#gfx-canvas3d), which /gfx_mode
        # selects over the 2D canvas.  This drives the orbit (a drag),
        # the zoom (the wheel) and esc (the quit), proving the whole 3D
        # chain -- Picat -> /gfx_3d -> the WebGL canvas -- works under
        # webasm for unmodified user code.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    Pts = [ [I - 3.0, J - 3.0, (I + J) / 4.0 - 1.5]"
                  " : I in 1..7, J in 1..7 ],\n"
                  "    X = [ P[1] : P in Pts ],\n"
                  "    Y = [ P[2] : P in Pts ],\n"
                  "    Z = [ P[3] : P in Pts ],\n"
                  "    plot3d(X, Y, Z, new_map()),\n"
                  "    println(\"plot3d ended\").\n")
        page.click("#run")
        # plot3d raises the pane itself (bp.gfx_show); wait for it
        page.wait_for_function(
            "document.getElementById('gfx-overlay').hidden === false",
            timeout=60000)
        check("plot3d raised the graphics pane (bp.gfx_show)", True)
        # wait for the 3D scene on /gfx_3d (a cam line + at least one pt)
        page.wait_for_function(
            "(function () { try { var s = M.FS.readFile('/gfx_3d',"
            "{encoding: 'utf8'}); return s.indexOf('cam ') === 0 && "
            "s.indexOf('pt ') >= 0; } catch (e) { return false; } })()",
            timeout=60000)
        # the mode signal selected the 3D canvas over the 2D one
        mode = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_mode',"
            "{encoding: 'utf8'}).trim(); } catch (e) { return ''; } })()")
        check("the library signalled the 3D mode (/gfx_mode = 3d)",
              mode == "3d", mode)
        check("the page selected the WebGL canvas for the 3D scene",
              page.evaluate(
                  "document.getElementById('gfx-canvas3d').hidden === false"))
        page.wait_for_timeout(400)
        # the WebGL renderer drew the cloud: count the lit (non-black)
        # pixels on the 3D canvas (readPixels; preserveDrawingBuffer
        # keeps the finished frame readable back)
        lit = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas3d');
                var gl = cv.getContext('webgl2') || cv.getContext('webgl');
                if (!gl) return -1;
                var px = new Uint8Array(cv.width * cv.height * 4);
                gl.readPixels(0, 0, cv.width, cv.height,
                              gl.RGBA, gl.UNSIGNED_BYTE, px);
                var n = 0;
                for (var i = 0; i < px.length; i += 4)
                  if (px[i] > 10 || px[i + 1] > 10 || px[i + 2] > 10) n++;
                return n;
            }""")
        check("the WebGL renderer drew the point cloud (lit spheres)",
              lit > 200, str(lit))

        def read_gfx_3d_cam():
            return page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_3d',"
                "{encoding: 'utf8'}).split('\\n')[0]; } "
                "catch (e) { return ''; } })()")

        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-stage')
                   .getBoundingClientRect();
                   return [r.x, r.y, r.width, r.height]; }""")
        cx = box[0] + box[2] / 2
        cy = box[1] + box[3] / 2
        # the drag orbits the camera (the yaw/pitch in the cam line move)
        c0 = read_gfx_3d_cam()
        page.mouse.move(cx, cy)
        page.mouse.down()
        page.wait_for_timeout(120)
        page.mouse.move(cx + 90, cy + 40)
        page.wait_for_timeout(160)
        page.mouse.up()
        page.wait_for_timeout(250)
        c1 = read_gfx_3d_cam()
        check("the drag orbited the camera (the /gfx_3d cam changed)",
              c0 != c1, c0 + " -> " + c1)
        # the wheel zooms the orbit distance (the cam's dist changes);
        # gfx_prime baselined the wheel at examination start, so this
        # scroll is a clean delta despite the earlier scenario's wheel
        page.mouse.wheel(0, -400)
        page.wait_for_timeout(300)
        c2 = read_gfx_3d_cam()
        check("the wheel zoom changed the orbit distance (the cam changed)",
              c1 != c2, c1 + " -> " + c2)
        # esc ends the examination and the run
        page.keyboard.press("Escape")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=60000)
        term = page.text_content("#terminal")
        check("esc ended the 3D examination and the run reported its end",
              "plot3d ended" in term, term[-200:])
        page.evaluate("window.gfxShow(false)")

        print("gfxplot3dc:")
        # the explicit colors, end to end: a user program calling
        # plot3d(X, Y, Z, C, Opts) with C cycling through a category,
        # another category, an RGB list and a number.  The library
        # resolves each entry -- the category through the symbol palette,
        # the RGB spec straight through, the number through the ramp over
        # its own range -- and carries the color PER POINT in the cloud,
        # so /gfx_3d must show those four colors rather than the z-height
        # ramp.  The cycle runs on I (the outer generator), so the 49
        # points split 14 red / 14 blue / 14 yellow / 7 green.  The page
        # lights the instanced spheres by scaling rgb by one factor, so
        # every hue keeps its channel ratios and stays separable by them.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    Pts = [ [I - 3.0, J - 3.0, (I + J) / 4.0 - 1.5]"
                  " : I in 1..7, J in 1..7 ],\n"
                  "    X = [ P[1] : P in Pts ],\n"
                  "    Y = [ P[2] : P in Pts ],\n"
                  "    Z = [ P[3] : P in Pts ],\n"
                  "    Sel = ['a', 'b', [250, 250, 40], 10.0],\n"
                  "    C = [ Sel[(I - 1) mod 4 + 1] : I in 1..7, J in 1..7 ],\n"
                  "    plot3d(X, Y, Z, C, new_map()),\n"
                  "    println(\"plot3d ended\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('gfx-overlay').hidden === false",
            timeout=60000)
        check("plot3d/4-C raised the graphics pane (bp.gfx_show)", True)
        page.wait_for_function(
            "(function () { try { var s = M.FS.readFile('/gfx_3d',"
            "{encoding: 'utf8'}); return s.indexOf('cam ') === 0 && "
            "s.indexOf('pt ') >= 0; } catch (e) { return false; } })()",
            timeout=60000)
        mode = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_mode',"
            "{encoding: 'utf8'}).trim(); } catch (e) { return ''; } })()")
        check("the library signalled the 3D mode (/gfx_mode = 3d)",
              mode == "3d", mode)
        check("the page selected the WebGL canvas for the colored scene",
              page.evaluate(
                  "document.getElementById('gfx-canvas3d').hidden === false"))
        # the explicit colors reached the channel: one per branch of the
        # resolution, over all 49 points
        scene = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_3d',"
            "{encoding: 'utf8'}); } catch (e) { return ''; } })()")
        pts = [l for l in scene.split("\n") if l.startswith("pt ")]
        check("/gfx_3d carries one point per C entry (49)",
              len(pts) == 49, str(len(pts)))
        for want, why in [("231 76 60", "category 'a' took the first palette hue"),
                          ("52 152 219", "category 'b' took the second hue"),
                          ("250 250 40", "the RGB list passed straight through"),
                          ("100 183 50", "the number took the ramp over its range")]:
            check("/gfx_3d carries " + want + " -- " + why,
                  want in scene, pts[0] if pts else "")
        page.wait_for_timeout(400)
        # the rendered hues, separated by channel ratios (the lighting
        # cannot move them); the black clear is filtered out by the sum
        hues = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas3d');
                var gl = cv.getContext('webgl2') || cv.getContext('webgl');
                if (!gl) return [-1, -1, -1, -1, -1];
                var px = new Uint8Array(cv.width * cv.height * 4);
                gl.readPixels(0, 0, cv.width, cv.height,
                              gl.RGBA, gl.UNSIGNED_BYTE, px);
                var lit = 0, red = 0, blue = 0, yellow = 0, green = 0;
                for (var i = 0; i < px.length; i += 4) {
                  var r = px[i], g = px[i + 1], b = px[i + 2];
                  if (r + g + b < 30) continue;
                  lit++;
                  if (r > 2 * g && r > 2 * b) red++;
                  else if (b > 2 * r && b > 1.2 * g) blue++;
                  else if (g > 1.5 * r && g > 2 * b) green++;
                  if (r > 4 * b && g > 4 * b) yellow++;
                }
                return [lit, red, blue, yellow, green];
            }""")
        print("  hues (lit/red/blue/yellow/green): " + str(hues))
        check("the WebGL renderer drew the explicit-color cloud",
              hues[0] > 200, str(hues[0]))
        # each hue must cover a real share of the lit pixels; the smallest
        # group is 7 of the 49 spheres, so 2% is loose on purpose -- it
        # fails only if a hue is missing or assigned to the wrong points
        for idx, nm in [(1, "the palette red hue"),
                        (2, "the palette blue hue"),
                        (3, "the RGB pass-through yellow"),
                        (4, "the number-scale green hue")]:
            check(nm + " reached the canvas (> 2% of the lit pixels)",
                  hues[idx] * 50 > hues[0],
                  str(hues[idx]) + " of " + str(hues[0]))
        # esc ends the examination and the run
        page.keyboard.press("Escape")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=60000)
        term = page.text_content("#terminal")
        check("esc ended the colored 3D examination and the run reported its end",
              "plot3d ended" in term, term[-200:])
        page.evaluate("window.gfxShow(false)")

        print("gfx3dsphere:")
        # the instanced-sphere DRAW, deterministically: a synthetic
        # /gfx_3d with ONE big sphere at the origin and the camera at a
        # known distance.  A correct instanced draw renders its
        # silhouette as a disc of an analytically known area (the
        # sphere's angular radius over the vertical fov); the draw this
        # replaces used drawArraysInstanced with the index count as the
        # VERTEX count -- out of range for the 221-vertex sphere
        # buffer: Chrome/ANGLE drew garbage triangles, strict browsers
        # (Firefox) rejected the whole draw with INVALID_OPERATION and
        # the 3D scene was pure black there.  Garbage cannot match the
        # analytic disc area, and the empty-error-queue check is
        # exactly the strictness Firefox enforces (the cross-browser
        # counterpart is test/gfx3d_browsers.py).
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.evaluate(
            "(function () {"
            "  M.FS.writeFile('/gfx_mode', '3d');"
            "  M.FS.writeFile('/gfx_3d',"
            "    'cam 0 0 4 1.73205080756888 0.5 100\\n'"
            "    + 'pt 0 0 0 255 0 0 2.0\\n');"
            "})()")
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(600)
        got = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas3d');
                var gl = cv.getContext('webgl2') || cv.getContext('webgl');
                if (!gl) return null;
                var W = cv.width, H = cv.height;
                var px = new Uint8Array(W * H * 4);
                gl.readPixels(0, 0, W, H, gl.RGBA, gl.UNSIGNED_BYTE, px);
                var n = 0, i;
                for (i = 0; i < px.length; i += 4)
                  if (px[i] > 10 || px[i + 1] > 10 || px[i + 2] > 10) n++;
                function at(x, y) {
                  var j = ((H - 1 - y) * W + x) * 4;   /* y down */
                  return px[j] > 10 || px[j + 1] > 10 || px[j + 2] > 10;
                }
                return [n, W, H, gl.getError(), at(W >> 1, H >> 1),
                        at(2, 2), at(W - 3, 2),
                        at(2, H - 3), at(W - 3, H - 3)];
            }""")
        check("the WebGL context is up for the synthetic sphere",
              got is not None, str(got))
        if got:
            n, W, H, err, ctr, c1, c2, c3, c4 = got
            R, D = 2.0, 4.0     # the sphere radius / the camera distance
            # the silhouette of a sphere of angular radius alpha =
            # asin(R/D) in a pinhole camera is a CIRCLE of radius
            # tan(alpha) * fovf * H/2 pixels (exact at any angle -- the
            # small-angle approximation is NOT usable here: alpha is
            # 30 deg, the full half-fov, and the disc touches the top
            # and bottom edges).  The 16x12-segment polyhedron's
            # silhouette is a few percent inside the smooth circle; the
            # antialiased fringe adds a little back -- the 0.75..1.25
            # band covers both and still rejects any garbage draw
            # (an out-of-range fetch reads zeros -> degenerate -> ~0).
            alpha = math.asin(R / D)
            rp = math.tan(alpha) * 1.73205080756888 * (H / 2.0)
            want = 0.94 * math.pi * rp * rp / (W * H)
            frac = n / (W * H)
            check("the instanced draw renders the sphere as its analytic "
                  "disc (the arrays-draw garbage cannot match)",
                  0.75 * want < frac < 1.25 * want,
                  "frac=%.4f want=%.4f" % (frac, want))
            check("the sphere is centred and the corners are background",
                  bool(ctr) and not (c1 or c2 or c3 or c4), str(got))
            check("the GL error queue is empty after the frame "
                  "(the strict-browser INVALID_OPERATION check)",
                  err == 0, str(err))
        page.evaluate("window.gfxShow(false)")

        print("gfxmesh:")
        # the mesh/item primitive family, end to end: a user program
        # drawing a clock face (a disc mesh), a hand (a poly mesh turned
        # 90 deg) and a wire cube (a wire_cube mesh) through mesh()/
        # item().  The bare (id-first) forms are used consistently -- the
        # global map keeps a deep copy of the window, so mixing a
        # window-first mesh with an id-first item would lose the mesh
        # registry.  The top view renders them on the 2D canvas: the disc
        # as a disc, the poly as the filled polygon the library scaled
        # and turned, and the wire cube as the square outline its two
        # z-squares and vertical edges project to from above (four
        # stroked line segments, no fill).
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    color(40, 40, 50),\n"
                  "    clearwindow(),\n"
                  "    Face = mesh('disc', 1.0),\n"
                  "    Hand = mesh('poly', [[0.0, -0.08], [1.0, 0.0],"
                  " [0.0, 0.08]]),\n"
                  "    Box = mesh('wire_cube', 1.0),\n"
                  "    _ = item(Face, 150.0, 100.0, 0.0, 80.0),\n"
                  "    _ = item(Hand, 150.0, 100.0, 0.0, 60.0, 90.0),\n"
                  "    _ = item(Box, 40.0, 40.0, 0.0, 20.0),\n"
                  "    show(),\n"
                  "    println(\"clock drawn\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("the mesh/item program ran in the webasm runtime",
              "clock drawn" in term, term[-200:])
        frame = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_frame',"
            " {encoding: 'utf8'}); } catch (e) { return ''; } })()")
        check("/gfx_frame carries the disc mesh (radius = Size*S)",
              "disc 150.0 100.0 80.0 40 40 50" in frame, frame[:160])
        check("/gfx_frame carries the poly mesh turned 90 deg",
              "poly 40 40 50 0.0 3 154.8 100.0 150.0 160.0 145.2 100.0"
              in frame, frame[:160])
        for seg in ("line 20.0 20.0 60.0 20.0 1 40 40 50 0.0",
                    "line 60.0 20.0 60.0 60.0 1 40 40 50 0.0",
                    "line 60.0 60.0 20.0 60.0 1 40 40 50 0.0",
                    "line 20.0 60.0 20.0 20.0 1 40 40 50 0.0"):
            check("/gfx_frame carries the wire_cube's side " + seg.split()[1]
                  + " " + seg.split()[2] + " -> " + seg.split()[3]
                  + " " + seg.split()[4], seg in frame, frame[:200])
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        stats = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var dark = 0, light = 0;
                for (var i = 0; i < d.length; i += 4) {
                  if (d[i] + d[i + 1] + d[i + 2] < 300) dark++;
                  else if (d[i] > 230 && d[i + 1] > 230 && d[i + 2] > 230)
                    light++;
                }
                return [dark, light];
            }""")
        check("the page drew the disc mesh to the canvas",
              stats[0] > 1000, str(stats))
        check("the canvas kept its background around the mesh",
              stats[1] > 1000, str(stats))
        # the wire cube's box is the only thing left of the disc (scene
        # x 20..60, the disc starts at x 70), so the dark pixels inside
        # its projected box can only be its stroked outline -- and the
        # box is mostly background, which is what makes it a WIREFRAME
        # rather than a filled square
        wire = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var CW = cv.width, CH = cv.height;
                var s = Math.min(CW / 300.0, CH / 200.0);
                var ox = (CW - 300.0 * s) / 2, oy = (CH - 200.0 * s) / 2;
                var x0 = Math.floor(ox + 20.0 * s), x1 = Math.ceil(ox + 60.0 * s);
                var y0 = Math.floor(oy + (200.0 - 60.0) * s);
                var y1 = Math.ceil(oy + (200.0 - 20.0) * s);
                var d = cv.getContext('2d')
                        .getImageData(x0, y0, x1 - x0, y1 - y0).data;
                var dark = 0, light = 0, n = 0;
                for (var i = 0; i < d.length; i += 4) {
                  n++;
                  if (d[i] + d[i + 1] + d[i + 2] < 300) dark++;
                  else if (d[i] > 230 && d[i + 1] > 230 && d[i + 2] > 230)
                    light++;
                }
                return [CW, CH, s, n, dark, light];
            }""")
        check("the page stroked the wire_cube's outline onto the canvas",
              wire[4] > 20, str(wire))
        check("the wire_cube stayed a wireframe (its box is not filled)",
              wire[5] * 4 > wire[4], str(wire))
        page.evaluate("window.gfxShow(false)")

        print("gfxloop:")
        # the frame loop, end to end: a real program driving show()/
        # poll()/quit() in a bounded while loop, then asking for the fps
        # report.  This is the scenario that proves the two browser-only
        # pieces the native suite cannot reach:
        #   - bp.gfx_now/1 (webasm/browser_stub.c, emscripten_get_now):
        #     the fps report can only print a sane rate if the clock
        #     really moves, and a frozen clock would divide by zero or
        #     report an absurd figure;
        #   - gfx_yield/1 inside gfx_tick: show() paces to ~60 fps through
        #     an Asyncify sleep, which is what hands control back to the
        #     page so the canvas repaints and the events arrive.  Without
        #     it the loop would spin the wasm and the run would never end.
        # The loop is bounded (20 frames, about a third of a second at the
        # pace) so the scenario stays quick, and it moves the item every
        # frame the way watch.pi and balls.pi do.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    Win = window(300, 200),\n"
                  "    color(Win, [40, 40, 50]),\n"
                  "    clearwindow(Win),\n"
                  "    B = mesh(Win, 'disc', 1.0),\n"
                  "    It = item(Win, B, 150.0, 100.0, 0.0, 60.0),\n"
                  "    N = new_array(1),\n"
                  "    N[1] := 0,\n"
                  "    while (N[1] < 20, not quit(Win))\n"
                  "        poll(Win),\n"
                  "        put(It, x, 60.0 + N[1] * 6.0),\n"
                  "        show(Win),\n"
                  "        N[1] := N[1] + 1\n"
                  "    end,\n"
                  "    fps_report(Win, \"loop\"),\n"
                  "    println([\"frames=\" ++ to_string(Win.get(frames))]),\n"
                  "    winclose(Win).\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("the frame loop ran to completion in the webasm runtime",
              "frames=20" in term, term[-300:])
        check("the library counted every frame",
              "loop: 20 frames in" in term, term[-300:])
        # the clock is real: 20 frames at the ~60 fps pace land in a few
        # hundred ms, so the rate is in the tens.  A frozen clock (the
        # native fallback) would report 0.0, and a wall-clock jump would
        # report something wild -- both fail this band
        import re as _re
        m = _re.search(r"loop: 20 frames in ([\d.]+) s \(([\d.]+) fps\)", term)
        rate = float(m.group(2)) if m else -1.0
        check("the fps report shows a real rate (the clock moves)",
              10.0 < rate < 500.0, m.group(0) if m else "no match in " + term[-300:])
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        stats = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var dark = 0;
                for (var i = 0; i < d.length; i += 4) {
                  if (d[i] + d[i + 1] + d[i + 2] < 300) dark++;
                }
                return dark;
            }""")
        check("the loop's last frame reached the canvas",
              stats > 1000, str(stats))
        page.evaluate("window.gfxShow(false)")

        print("gxfdmp:")
        # dump/1 and dump/2, end to end.  The native library reads its
        # GLX back buffer; the browser has none, so the page renders the
        # current /gfx_frame into an offscreen canvas of the window's own
        # size and writes a P6 PPM -- SYNCHRONOUSLY, straight from the
        # library through bp.gfx_dump, and deliberately not from the
        # frame loop, which gfxShow(false) stops and which a program
        # therefore cannot rely on when it dumps its finished scene.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    color(40, 40, 50),\n"
                  "    clearwindow(),\n"
                  "    disc(150, 100, 80),\n"
                  "    show(),\n"
                  "    dump(\"/scene.ppm\"),\n"
                  "    println(\"dumped\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("the dump program ran and reported the dump",
              "dumped" in term, term[-200:])
        # read the PPM back and check the header, the size and two pixels:
        # the disc's centre and a corner of the background.  The dump
        # renders at the WINDOW's size (300x200), not the pane's, so the
        # mapping is 1:1 and the scene's y-up coordinates land where the
        # scene puts them
        ppm = page.evaluate(
            """() => {
                try {
                  var b = M.FS.readFile('/scene.ppm');
                  var head = '';
                  for (var i = 0; i < 15; i++) head += String.fromCharCode(b[i]);
                  function px(x, y) {
                    var o = 15 + (y * 300 + x) * 3;
                    return [b[o], b[o + 1], b[o + 2]];
                  }
                  return { n: b.length, head: head,
                           centre: px(150, 100), corner: px(5, 5) };
                } catch (e) { return null; }
            }""")
        check("the dump wrote a P6 PPM of the window's own size",
              ppm is not None and ppm["n"] == 15 + 300 * 200 * 3
              and ppm["head"] == "P6\n300 200\n255\n",
              str(ppm["head"]) if ppm else "no file")
        check("the dump carries the disc at the scene's own coordinates",
              ppm is not None
              and all(abs(ppm["centre"][i] - c) <= 6
                      for i, c in enumerate([40, 40, 50])),
              str(ppm["centre"]) if ppm else "no file")
        check("the dump keeps the background where the scene has none",
              ppm is not None
              and all(abs(ppm["corner"][i] - c) <= 6
                      for i, c in enumerate([245, 245, 245])),
              str(ppm["corner"]) if ppm else "no file")

        print("gfxclick:")
        # take_events/1, end to end: a program draining the click events
        # in its frame loop, and a REAL mouse click on the canvas landing
        # in it.  The page publishes a state snapshot (the latest click's
        # canvas position plus a monotonic counter), not a queue, so the
        # library converts the canvas pixels back into window pixels
        # through the same view-region mapping the renderer uses -- the
        # centre of the pane must come back as the centre of the scene.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    Win = window(300, 200),\n"
                  "    color(40, 40, 50),\n"
                  "    clearwindow(Win),\n"
                  "    B = mesh(Win, 'disc', 1.0),\n"
                  "    It = item(Win, B, 150.0, 100.0, 0.0, 40.0),\n"
                  "    N = new_array(1),\n"
                  "    N[1] := 0,\n"
                  "    Hits = new_array(1),\n"
                  "    Hits[1] := 0,\n"
                  "    while (N[1] < 900, Hits[1] < 1)\n"
                  "        poll(Win),\n"
                  "        foreach (E in take_events(Win))\n"
                  "            if E.get(kind) == 'click' then\n"
                  "                Hits[1] := Hits[1] + 1,\n"
                  "                put(It, x, E.get(x)),\n"
                  "                put(It, y, E.get(y)),\n"
                  "                println([\"click \" ++ to_string(round(E.get(x)))"
                  " ++ \" \" ++ to_string(round(E.get(y)))])\n"
                  "            end\n"
                  "        end,\n"
                  "        show(Win),\n"
                  "        N[1] := N[1] + 1\n"
                  "    end,\n"
                  "    println([\"hits=\" ++ to_string(Hits[1])]),\n"
                  "    println([\"frames=\" ++ to_string(N[1])]),\n"
                  "    winclose(Win).\n")
        page.click("#run")
        # the program's show() does not raise the pane (only examine2d
        # does, through bp.gfx_show), so the test raises it and the click
        # has somewhere to land
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(1200)
        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-canvas')
                   .getBoundingClientRect();
                   return [r.x, r.y, r.width, r.height,
                           document.getElementById('gfx-overlay').hidden]; }""")
        check("the graphics pane is up and sized for the click",
              box[2] > 50 and box[3] > 50 and not box[4], str(box))
        # click REPEATEDLY, not once.  The wasm has to compile the program
        # before its first poll runs, and take_events primes on that first
        # poll -- so a single click that lands during compilation is
        # absorbed into the baseline and never reported.  Clicking through
        # the whole run guarantees one lands after the program is polling
        # (the program stops as soon as it sees a click, so the extras are
        # harmless)
        cx = box[0] + box[2] / 2
        cy = box[1] + box[3] / 2
        for _ in range(20):
            page.mouse.click(cx, cy)
            page.wait_for_timeout(250)
        page.wait_for_timeout(300)
        # did the PAGE see the click at all?  (diagnostic if the library
        # side is what failed)
        ev = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_events',"
            "{encoding: 'utf8'}).trim().split('\\n'); } catch (e) { "
            "return []; } })()")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("a real click reached take_events in the frame loop",
              "hits=1" in term,
              "terminal=" + term[-300:] + " /gfx_events=" + str(ev))
        # the position, checked against the mapping computed HERE rather
        # than against a hardcoded number: the pane's size is whatever the
        # layout gives it, so the expected scene position depends on the
        # canvas the library read.  Recomputing it from /gfx_canvas and
        # the click's own canvas pixels tests the library's conversion
        # against an independent one, which is the point
        import re as _re2
        m = _re2.search(r"click (-?\d+) (-?\d+)", term)
        got = (float(m.group(1)), float(m.group(2))) if m else (0.0, 0.0)
        canv = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_canvas',"
            "{encoding: 'utf8'}).trim(); } catch (e) { return ''; } })()")
        want = None
        try:
            cw, ch = [float(v) for v in canv.split()]
            s = min(cw / 300.0, ch / 200.0)
            ox = (cw - 300.0 * s) / 2.0
            oy = (ch - 200.0 * s) / 2.0
            want = ((float(ev[8]) - ox) / s, 200.0 - (float(ev[9]) - oy) / s)
        except Exception:
            pass
        check("the click is reported in window pixels (the same mapping"
              " the renderer uses)",
              want is not None and abs(got[0] - want[0]) <= 1.0
              and abs(got[1] - want[1]) <= 1.0,
              "got=" + str(got) + " want=" + str(want)
              + " canvas=" + canv + " /gfx_events=" + str(ev))
        page.evaluate("window.gfxShow(false)")

        print("gfxwaitclick:")
        # wait_click/2, end to end: a program blocked in wait_click, and
        # a REAL TOUCH TAP on the canvas ending it -- the page's pointer
        # events make a tap a click (gftouch proves the tap -> clickSeq
        # path), and wait_click diffs the same click counter take_events
        # reads, converting the canvas pixels back into window pixels
        # (the same mapping check as gfxclick)
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    Win = window(300, 200),\n"
                  "    color(40, 40, 50),\n"
                  "    clearwindow(Win),\n"
                  "    B = mesh(Win, 'disc', 1.0),\n"
                  "    It = item(Win, B, 150.0, 100.0, 0.0, 40.0),\n"
                  "    wait_click(X, Y),\n"
                  "    put(It, x, X),\n"
                  "    put(It, y, Y),\n"
                  "    show(Win),\n"
                  "    println([\"wc \" ++ to_string(round(X))"
                  " ++ \" \" ++ to_string(round(Y))]),\n"
                  "    winclose(Win).\n")
        page.click("#run")
        page.evaluate("window.gfxShow(true)")
        # let the wasm compile and wait_click reach its first check
        page.wait_for_timeout(1200)
        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-canvas')
                   .getBoundingClientRect();
               return [r.x + r.width / 2, r.y + r.height / 2]; }""")
        cx, cy = box
        client = page.context.new_cdp_session(page)
        # TAP REPEATEDLY, not once (the gfxclick reasoning): the wasm
        # has to compile the program before wait_click's first check
        # runs, and that check primes the click baseline -- a tap that
        # lands during compilation is absorbed and never reported.
        # Tapping through the whole run guarantees one lands after the
        # program is waiting (the program stops as soon as it sees a
        # click, so the extras are harmless)
        for _ in range(20):
            client.send("Input.dispatchTouchEvent",
                        {"type": "touchStart",
                         "touchPoints": [{"x": cx, "y": cy}]})
            page.wait_for_timeout(60)
            client.send("Input.dispatchTouchEvent",
                        {"type": "touchEnd", "touchPoints": []})
            page.wait_for_timeout(250)
        went_idle = True
        try:
            page.wait_for_function(
                "document.getElementById('state').textContent"
                ".includes('idle — last run ok')", timeout=180000)
        except Exception:
            went_idle = False
            st = page.text_content("#state")
            tm = page.text_content("#terminal")
            print("  gfxwaitclick: the run never went idle; state="
                  + str(st) + " terminal=" + str(tm[-400:]))
        term = page.text_content("#terminal")
        check("a real TOUCH TAP ended wait_click in the running program",
              went_idle and "wc " in term, "terminal=" + term[-300:])
        if went_idle:
            # the position, checked against the mapping computed HERE
            # rather than against a hardcoded number (the gfxclick
            # reasoning)
            import re as _re3
            m = _re3.search(r"wc (-?\d+) (-?\d+)", term)
            got = (float(m.group(1)), float(m.group(2))) if m else (0.0, 0.0)
            ev = page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_events',"
                "{encoding: 'utf8'}).trim().split('\\n'); } catch (e) { "
                "return []; } })()")
            canv = page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_canvas',"
                "{encoding: 'utf8'}).trim(); } catch (e) { return ''; } })()")
            want = None
            try:
                cw, ch = [float(v) for v in canv.split()]
                s = min(cw / 300.0, ch / 200.0)
                ox = (cw - 300.0 * s) / 2.0
                oy = (ch - 200.0 * s) / 2.0
                want = ((float(ev[8]) - ox) / s,
                        200.0 - (float(ev[9]) - oy) / s)
            except Exception:
                pass
            check("wait_click bound the tap's window-pixel position",
                  want is not None and abs(got[0] - want[0]) <= 1.0
                  and abs(got[1] - want[1]) <= 1.0,
                  "got=" + str(got) + " want=" + str(want)
                  + " canvas=" + canv + " /gfx_events=" + str(ev))
        page.evaluate("window.gfxShow(false)")

        print("gfxstrip:")
        # the streaming plot subsystem, end to end: plot()/1 draws a live
        # strip chart, and the library decimates the samples to one
        # min/max pair per pixel column and hands the whole trace to the
        # page as a SINGLE polyline command.  Two things are worth
        # pinning down here.  First the vertex ORDER -- left must be the
        # oldest sample and right the newest, because a reversed trace
        # is a silently wrong chart.  Second that the command stream
        # stays small: the polyline is one command however many samples
        # were pushed, so a page that redraws every frame does not
        # reparse a growing buffer.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    _ = window(300, 200),\n"
                  "    plot([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),\n"
                  "    plot_push(11),\n"
                  "    plot_update(),\n"
                  "    println(\"strip drawn\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("the strip-chart program ran in the webasm runtime",
              "strip drawn" in term, term[-200:])
        frame = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_frame',"
            " {encoding: 'utf8'}); } catch (e) { return ''; } })()")
        polylines = [L for L in frame.split("\n") if L.startswith("polyline ")]
        check("the whole trace is ONE polyline command",
              len(polylines) == 1, str(len(polylines)))
        if polylines:
            t = polylines[0].split()
            n = int(t[6])
            xs = [float(t[7 + 2 * k]) for k in range(n)]
            check("the trace has one vertex per sample",
                  n == 11, str(n))
            check("the oldest sample is the LEFT vertex",
                  xs[0] == min(xs) and xs[0] == 0.0, str(xs[:3]))
            check("the newest sample is the RIGHT vertex",
                  xs[-1] == max(xs), str(xs[-3:]))
            check("the vertices run left to right",
                  all(b > a for a, b in zip(xs, xs[1:])), str(xs))
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        stroke = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var n = 0, xs = [], ys = [];
                for (var i = 0; i < d.length; i += 4) {
                  if (d[i] < 60 && d[i + 1] > 120 && d[i + 1] < 220
                      && d[i + 2] > 20) {
                    n++;
                    var p = i / 4;
                    xs.push(p % cv.width);
                    ys.push(Math.floor(p / cv.width));
                  }
                }
                return {n: n,
                        minx: xs.length ? Math.min.apply(null, xs) : -1,
                        maxx: xs.length ? Math.max.apply(null, xs) : -1,
                        miny: ys.length ? Math.min.apply(null, ys) : -1,
                        maxy: ys.length ? Math.max.apply(null, ys) : -1};
            }""")
        check("the page stroked the trace to the canvas",
              stroke["n"] > 100, str(stroke))
        # a rising ramp drawn oldest-left: the low values are at the left
        # and the canvas y grows downward, so the leftmost stroke pixels
        # sit BELOW the rightmost ones
        check("the rising ramp goes up to the right (low values at the bottom left)",
              stroke["minx"] >= 0 and stroke["maxx"] > stroke["minx"]
              and stroke["miny"] < stroke["maxy"], str(stroke))
        page.evaluate("window.gfxShow(false)")

        print("gfxmatrix:")
        # the matrix display API, end to end: matrix()/1 paints a grid of
        # filled cells, one rect command per cell, in the layout
        # graphics.pi's draw_matrix_prim computes for its quads.  The
        # first matrix row must land on the TOP row of the canvas -- the
        # scene is y-up and the page flips y, so getting that backwards
        # would silently mirror every heatmap.  Numeric cells take the
        # 3-stop ramp over the matrix's range, so a 0..8 grid comes out
        # blue at the low end and red at the high end; those two colours
        # are far enough from the 245 grey background to be counted
        # exactly, which is what lets the check assert the row order
        # rather than just "something drew".
        page.click("#mode-src")
        page.fill("#argsbox", "")
        # matrix() windowes its own default 640x480 window when none is
        # up, which is how matshow_demo.pi calls it
        page.fill("#editor",
                  "import graphics.\n"
                  "main =>\n"
                  "    M = [[0, 1, 2], [3, 4, 5], [6, 7, 8]],\n"
                  "    matrix(M),\n"
                  "    println(\"matrix drawn\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("the matrix program ran in the webasm runtime",
              "matrix drawn" in term, term[-200:])
        frame = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_frame',"
            " {encoding: 'utf8'}); } catch (e) { return ''; } })()")
        # the default 640x480 window, 3x3 grid: C = min(640//3, 480//3)
        # = min(213, 160) = 160, X0 = (640-480)/2 = 80, Y0 = 0, Gap = 1,
        # side 158.  Cell (R,J) sits at (80 + (J-0.5)*160, (4-R)*160)
        check("/gfx_frame lays the grid out at the native's cell size",
              "rect 160.0 400.0 158.0 158.0 28 90 200 0.0" in frame, frame[:200])
        check("the first matrix row is the TOP row (largest y)",
              "rect 160.0 400.0" in frame and "rect 160.0 80.0" in frame,
              frame[:200])
        check("the low end of the range is blue",
              "rect 160.0 400.0 158.0 158.0 28 90 200 0.0" in frame, frame[:200])
        check("the high end of the range is red",
              "rect 480.0 80.0 158.0 158.0 200 45 40 0.0" in frame, frame[:200])
        check("the middle of the range is near-white",
              "rect 320.0 240.0 158.0 158.0 242 242 242 0.0" in frame, frame[:200])
        check("every cell of the 3x3 grid is emitted",
              sum(1 for L in frame.split("\n") if L.startswith("rect ")) == 9,
              str(sum(1 for L in frame.split("\n")
                      if L.startswith("rect "))))
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        cells = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var bl = [0, 0, 0], rd = [0, 0, 0], nb = 0, nr = 0;
                for (var i = 0; i < d.length; i += 4) {
                  var r = d[i], g = d[i + 1], b = d[i + 2];
                  var x = (i / 4) % cv.width, y = Math.floor((i / 4) / cv.width);
                  if (r < 80 && g > 60 && g < 130 && b > 150) {
                    nb++; bl[0] += x; bl[1] += y;
                  } else if (r > 150 && g < 90 && b < 90) {
                    nr++; rd[0] += x; rd[1] += y;
                  }
                }
                return {nblue: nb, nred: nr,
                        bx: nb ? bl[0] / nb : -1, by: nb ? bl[1] / nb : -1,
                        rx: nr ? rd[0] / nr : -1, ry: nr ? rd[1] / nr : -1};
            }""")
        check("the page filled the low-end cell (a filled square, not an outline)",
              cells["nblue"] > 500, str(cells))
        check("the page filled the high-end cell",
              cells["nred"] > 500, str(cells))
        # canvas y grows downward and the blue cell is the FIRST matrix
        # row, so its centroid must sit above the red cell's
        check("the first matrix row is drawn on top (blue above red)",
              cells["by"] < cells["ry"], str(cells))
        check("the columns run left to right (blue left of red)",
              cells["bx"] < cells["rx"], str(cells))
        page.evaluate("window.gfxShow(false)")

        print("gfxmods:")
        # the library modules the animation examples import alongside
        # graphics: util and timex.  Neither was in the webasm FS, so an
        # `import util.` or `import timex.` failed at load and NO
        # animation could run no matter how complete the graphics backend
        # was -- balls, chirp, cubeballs, graphics_tour, knight_tour,
        # matshow_demo and watch all import at least one of them.
        # timex is four one-line wrappers over bp.c_now_ms /
        # bp.c_mono_ms / bp.c_sleep_us, which live in generic.c and are
        # not part of the wasm build; browser_stub.c re-registers all
        # three on top of the emscripten clock and sleep, so this
        # scenario checks the whole chain: the import resolves, the
        # predicates run, and sleep_ms really yields (the elapsed time is
        # measured, not assumed).
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import graphics.\n"
                  "import util.\n"
                  "import timex.\n"
                  "main =>\n"
                  "    now_ms(A),\n"
                  "    mono_ms(B),\n"
                  "    sleep_ms(30),\n"
                  "    mono_ms(C),\n"
                  "    println([\"timex=\" ++ to_string([cond(A > 0, 1, 0),"
                  " cond(C >= B, 1, 0), cond(C - B >= 20, 1, 0)])]),\n"
                  "    println([\"util=\" ++ to_string(transpose([[1, 2],"
                  " [3, 4]]))]),\n"
                  "    _ = window(200, 100),\n"
                  "    color(40, 40, 50),\n"
                  "    rect(100, 50, 60, 30),\n"
                  "    show(),\n"
                  "    println(\"mods ok\").\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        term = page.text_content("#terminal")
        check("import util. and import timex. resolve in the webasm runtime",
              "mods ok" in term, term[-300:])
        check("timex's clock and sleep work (sleep_ms really yielded)",
              "timex=[1,1,1]" in term, term[-300:])
        check("util's pure-Picat helpers run",
              "util=[[1,3],[2,4]]" in term, term[-300:])
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        drew = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var n = 0;
                for (var i = 0; i < d.length; i += 4)
                  if (d[i] + d[i + 1] + d[i + 2] < 300) n++;
                return n;
            }""")
        check("the graphics call after the imports still draws",
              drew > 500, str(drew))
        page.evaluate("window.gfxShow(false)")

        print("knight:")
        # THE REAL EXAMPLE, UNMODIFIED.  Every scenario above writes its
        # own small program; this one loads exs/animation/knight_tour.pi
        # verbatim and runs it, which is the first end-to-end proof that
        # an unmodified animation from exs/animation/ works in the
        # browser rather than merely that the API it needs exists.
        #
        # It terminates on its own: main/1 takes a board size, a frame
        # pace, an assignment LIMIT and a dump file, so "8 6 12 /knight.
        # ppm" solves twelve assignments of the 8x8 circuit-CP tour and
        # dumps the mid-solve frame.  That exercises the whole stack at
        # once -- the CP library and its indomain hook, mesh/item,
        # color, draw, poll, quit, dump, fps_report, the frame pace and
        # the clock, plus the util and timex imports -- through the same
        # code path a user's Run button takes.
        #
        # The assertions are the ones test/knight_tour_check.sh makes
        # against the native rendering, so the two are comparable: a
        # 640x640 P6 PPM (8 squares of 80 px), 11 green visited squares
        # (the 12th is covered by the knight), the golden binding edges
        # over the domain heat map, and the orange knight disc.
        import base64

        kt = (Path(__file__).resolve().parents[2]
              / "exs/animation/knight_tour.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", kt)
        page.fill("#argsbox", "8 6 12 /knight.ppm")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=300000)
        term = page.text_content("#terminal")
        check("the unmodified knight_tour example ran to completion",
              "knight_tour:" in term, term[-300:])
        b64 = page.evaluate(
            """() => {
                try {
                  var u = M.FS.readFile('/knight.ppm');
                  var s = '';
                  for (var i = 0; i < u.length; i += 8192)
                    s += String.fromCharCode.apply(null,
                                               u.subarray(i, i + 8192));
                  return btoa(s);
                } catch (e) { return ''; }
            }""")
        check("it dumped a PPM through the webasm dump path",
              bool(b64), "empty" if not b64 else str(len(b64)))
        if b64:
            raw = base64.b64decode(b64)
            check("the dump is a P6 PPM of the 8x8 board (640x640)",
                  raw.startswith(b"P6\n640 640\n255\n")
                  and len(raw) == 15 + 640 * 640 * 3,
                  raw[:16].decode("latin1") + " len=" + str(len(raw)))
            px = raw[15:]
            sq = 640 // 8

            def get(x, y):
                o = (y * 640 + x) * 3
                return px[o], px[o + 1], px[o + 2]

            def close(a, b, t=30):
                return all(abs(u - v) <= t for u, v in zip(a, b))

            def greenish(r, c):
                # the edge lines cross the square centers, so sample the
                # four quadrant points off-center, as the native check does
                x = int((c - 0.5) * sq)
                y = int((r - 0.5) * sq)
                return any(close(get(xx, yy), (58, 118, 58))
                           for xx, yy in ((x - 15, y - 15), (x + 15, y - 15),
                                          (x - 15, y + 15), (x + 15, y + 15)))

            greens = sum(1 for r in range(1, 9) for c in range(1, 9)
                         if greenish(r, c))
            check("11 squares are visited (green), the 12th under the knight",
                  greens == 11, str(greens))
            gold = sum(1 for o in range(0, len(px), 3)
                       if abs(px[o] - 200) <= 25 and abs(px[o + 1] - 160) <= 25
                       and abs(px[o + 2] - 60) <= 25)
            check("the golden binding edges are over the domain heat map",
                  gold > 2000, str(gold))
            orange = sum(1 for o in range(0, len(px), 3)
                         if close((px[o], px[o + 1], px[o + 2]),
                                  (230, 90, 30), 25))
            check("the knight's orange disc is drawn", orange > 500,
                  str(orange))

        print("balls:")
        # ANOTHER REAL EXAMPLE, and this one is an UNBOUNDED frame loop:
        # exs/animation/balls.pi serves twelve bouncing balls until the
        # user quits.  It gets quit the way a user would -- a real 'q'
        # keypress on the document, which the page records in
        # /gfx_events and the library's poll turns into the quit flag.
        # That exercises the whole live loop at once: the frame pace and
        # its Asyncify yield (without which the wasm would spin and
        # never hand control back to the browser, so the keypress could
        # not be delivered at all), the event poll, the per-frame model
        # update, the redraw and the exit report.
        balls = (Path(__file__).resolve().parents[2]
                 / "exs/animation/balls.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", balls)
        page.fill("#argsbox", "")
        page.click("#run")
        # let it run a couple of seconds of frames before asking it to
        # stop, so the canvas has a real animated scene in it
        page.wait_for_timeout(2000)
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        page.keyboard.press("q")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=90000)
        term = page.text_content("#terminal")
        check("the unmodified balls example ran, and a real 'q' quit it",
              "balls:" in term, term[-300:])
        drawn = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var n = 0;
                for (var i = 0; i < d.length; i += 4)
                  if (d[i] + d[i + 1] + d[i + 2] < 600) n++;
                return n;
            }""")
        check("it drew its balls to the canvas before quitting",
              drawn > 1000, str(drawn))
        page.evaluate("window.gfxShow(false)")

        print("chirp:")
        # THE PLOT SUBSYSTEM, END TO END, WITH THE REAL EXAMPLE.
        # exs/animation/chirp.pi is a dynamic strip chart of a noisy
        # repeating radar chirp: an unbounded frame loop pushing two
        # samples per frame onto a plot primitive, redrawn every frame.
        # This is the first check that the whole streaming path --
        # plot/3 creating the primitive, plot_push/2 appending, the
        # progressive decimation, plot_update/1 re-rendering and the
        # polyline command -- produces a correct chart from real
        # example code rather than from a purpose-built test program.
        # It is quit with a real 'q' keypress, as balls is.
        chirp = (Path(__file__).resolve().parents[2]
                 / "exs/animation/chirp.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", chirp)
        page.fill("#argsbox", "")
        page.click("#run")
        page.wait_for_timeout(2500)
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        # the trace is a rising-and-falling signal, so the stroked pixels
        # must span a real vertical range, not a flat line
        span = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var n = 0, lo = 1e9, hi = -1;
                for (var i = 0; i < d.length; i += 4) {
                  if (d[i] < 90 && d[i + 1] > 120 && d[i + 1] < 220
                      && d[i + 2] > 20) {
                    n++;
                    var y = Math.floor((i / 4) / cv.width);
                    if (y < lo) lo = y;
                    if (y > hi) hi = y;
                  }
                }
                return {n: n, lo: lo, hi: hi, span: hi - lo};
            }""")
        check("the chirp trace was stroked to the canvas",
              span["n"] > 500, str(span))
        check("and it spans a real vertical range (a signal, not a flat line)",
              span["span"] > 20, str(span))
        page.keyboard.press("q")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=90000)
        term = page.text_content("#terminal")
        check("the unmodified chirp example ran, and a real 'q' quit it",
              "chirp:" in term, term[-300:])
        page.evaluate("window.gfxShow(false)")

        print("watch:")
        # exs/animation/watch.pi: a clock face, unbounded, quit with a
        # real 'q'.  It exercises the mesh/item path in motion -- the
        # hands are items whose rotation is rewritten every frame and
        # re-serialized, which is exactly what the item expansion at
        # serialization time is for
        watch = (Path(__file__).resolve().parents[2]
                 / "exs/animation/watch.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", watch)
        page.fill("#argsbox", "")
        page.click("#run")
        page.wait_for_timeout(2000)
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(300)
        # the count scales with the canvas: the pane docks under the
        # terminal in the split view (roughly a quarter of the old
        # full-screen overlay), so the same scene draws far fewer
        # pixels.  Check both an absolute floor and the ink FRACTION of
        # the canvas (the size-independent form of the same claim)
        face = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var n = 0;
                for (var i = 0; i < d.length; i += 4)
                  if (d[i] + d[i + 1] + d[i + 2] < 600) n++;
                return {n: n, frac: n / (cv.width * cv.height)};
            }""")
        check("the clock face was drawn to the canvas",
              face["n"] > 500 and face["frac"] > 0.004, str(face))
        page.keyboard.press("q")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=90000)
        term = page.text_content("#terminal")
        check("the unmodified watch example ran, and a real 'q' quit it",
              "watch:" in term, term[-300:])
        page.evaluate("window.gfxShow(false)")

        print("matshow:")
        # exs/animation/matshow_demo.pi: four matrix shows with a
        # wait_key between each.  wait_key returns early on the quit
        # flag, so a few real 'q' keypresses walk the whole program --
        # which makes this the end-to-end check of matrix/1,2 through
        # the real example rather than through a purpose-built one.
        matshow = (Path(__file__).resolve().parents[2]
                   / "exs/animation/matshow_demo.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", matshow)
        page.fill("#argsbox", "")
        # the Run click must come BEFORE the pane is shown: the overlay
        # intercepts pointer events once it is up, and #run becomes
        # unclickable
        page.click("#run")
        page.evaluate("window.gfxShow(true)")
        # press until the run completes, bounded so a program that does
        # not answer fails cleanly instead of hanging the suite
        done = False
        for _ in range(25):
            page.wait_for_timeout(400)
            page.keyboard.press("q")
            done = page.evaluate(
                "document.getElementById('state').textContent"
                ".includes('idle — last run ok')")
            if done:
                break
        check("the unmodified matshow_demo walked all four shows",
              done, "did not finish in 25 keypresses")
        drawn = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas');
                var d = cv.getContext('2d')
                        .getImageData(0, 0, cv.width, cv.height).data;
                var n = 0;
                for (var i = 0; i < d.length; i += 4)
                  if (d[i] + d[i + 1] + d[i + 2] < 690) n++;
                return n;
            }""")
        check("and painted its matrix cells to the canvas",
              drawn > 1000, str(drawn))
        page.evaluate("window.gfxShow(false)")

        print("tour:")
        # exs/animation/graphics_tour.pi: the 10-chapter guided tour --
        # nine narrative pauses (hold(): wait_key; any key advances it,
        # esc/q ends the tour) and, at the end, the two interactive
        # examination loops (examine2d, then examination), each ended by
        # esc/q.  This walks the whole tour the way a user would.  The
        # pauses are advanced with a NEUTRAL key: esc would close the
        # graphics pane itself (the page's own handler) and 'q' would end
        # the tour at the first pause, so neither can advance a chapter.
        # The two examination loops are ended with 'q' -- pressed
        # repeatedly, because a loop baselines the event counters when it
        # starts (gfx_prime) and a 'q' that arrives before that is
        # swallowed; the repeat lands one as soon as the loop is armed.
        # It is the end-to-end check of the tour's console output -- the
        # chapter banners and the window-size and fps reports, whose
        # printf calls used to pass their arguments as a list
        # (format_data_mismatch) and whose "~n" escapes printed
        # literally -- plus every chapter's drawing calls.
        tour = (Path(__file__).resolve().parents[2]
                / "exs/animation/graphics_tour.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", tour)
        page.fill("#argsbox", "")
        # the Run click must come BEFORE the pane is shown: the overlay
        # intercepts pointer events once it is up, and #run becomes
        # unclickable
        page.click("#run")
        page.evaluate("window.gfxShow(true)")

        def tour_state():
            return (page.text_content("#terminal") or "",
                    page.evaluate(
                        "document.getElementById('state').textContent"
                        ".includes('idle — last run ok')"))

        # phase A: advance the nine narrative pauses with a neutral key,
        # until chapter 10's banner reaches the terminal
        reached10 = False
        term = ""
        for _ in range(80):
            term, done = tour_state()
            if done:
                break
            if "=== 10." in term:
                reached10 = True
                break
            page.keyboard.press("a")
            page.wait_for_timeout(350)
        check("the tour walked its nine narrative pauses to chapter 10",
              reached10, term[-200:])

        # phase B: end the two examination loops with 'q'.  The prompt
        # line each loop prints just before it starts tells us when the
        # loop is armed (400ms of slack for its gfx_prime baseline); the
        # 'q' is then repeated until the NEXT prompt appears, so a
        # swallowed quit key cannot wedge the suite
        saw2d = False
        saw3d = False
        done = False
        canvas2d = None
        for _ in range(80):
            term, done = tour_state()
            if done:
                break
            if not saw2d and "examine2d() --" in term:
                saw2d = True
                # the canvas right now holds chapter 10's scene -- the
                # green rect + disc + text that show() published just
                # before this prompt, re-rendered by examine2d every
                # frame: the evidence the tour DRAWS, not just
                # narrates.  Counted by the GREEN channel specifically
                # (chapter 9's sphere is cyan: its blue channel
                # excludes it), so a stale frame cannot pass the check.
                # The 3D examination stacks its own canvas over this
                # one; the 2D canvas keeps this frame either way.
                canvas2d = page.evaluate(
                    """() => {
                        var cv = document.getElementById('gfx-canvas');
                        var d = cv.getContext('2d')
                                .getImageData(0, 0, cv.width, cv.height).data;
                        var n = 0;
                        for (var i = 0; i < d.length; i += 4)
                          if (d[i + 1] > 100 && d[i] < 80 && d[i + 2] < 80)
                            n++;
                        return n;
                    }""")
                page.wait_for_timeout(400)
            if not saw3d and "examination() --" in term:
                saw3d = True
                page.wait_for_timeout(400)
            page.keyboard.press("q")
            page.wait_for_timeout(400)
        check("the unmodified graphics_tour example ran its whole tour",
              done and saw2d and saw3d,
              f"done={done} examine2d={saw2d} examination={saw3d}")
        check("chapter 10's green scene was on the canvas (it draws, "
              "it is not a black window)",
              canvas2d is not None and canvas2d > 500, str(canvas2d))
        term, _ = tour_state()
        import re as _re_tour
        banners = _re_tour.findall(r"===\s+\d+\.", term)
        check("all ten chapter banners printed (the %n newlines and the "
              "separate printf arguments work)",
              len(banners) == 10, str(banners))
        check("chapter 1 reported the window size (the list-argument "
              "printf fix)", "the window is 900 x 600" in term,
              term[-300:])
        check("chapter 9 reported its frame loop (the second list-argument "
              "printf fix)", "drew 90 frames in" in term, term[-300:])
        check("the hold() pause prompt printed",
              "[press a key to continue, esc to quit]" in term, term[-300:])
        page.evaluate("window.gfxShow(false)")

        print("modcomp:")
        page.fill("#editor", "import c")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("import completes from the importable modules",
              page.input_value("#editor") == "import common_constr",
              repr(page.input_value("#editor")))
        page.fill("#editor", "import cp.\nmain => cp.s")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("cp.s completes only from cp's exports",
              page.input_value("#editor").endswith("cp.scc"),
              repr(page.input_value("#editor")))
        page.fill("#editor", "import util.\nmain => per")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("the plain completion draws from the imported module",
              page.input_value("#editor").endswith("permutation"),
              repr(page.input_value("#editor")))
        page.fill("#editor", "import jsonx.\nmain => jsonx.j")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("a FS module's exports come from its own source scan",
              page.input_value("#editor").endswith("jsonx.json_emit"),
              repr(page.input_value("#editor")))
        # the webasm build preloads the gfx_web backend under BOTH
        # /gfx_web.pi and /graphics.pi, so  import graphics.  works in
        # webasm (unmodified user code) and graphics is offered for
        # import tab completion exactly as it is natively.  Check the
        # importable list directly.
        page.fill("#editor", "")
        mods = page.evaluate("importableModules()")
        check("graphics is offered for import in the webasm",
              "graphics" in mods, str(mods))
        check("the gfx_web backend is importable in the webasm too",
              "gfx_web" in mods, str(mods))
        # graphics's exports come from its own source (the gfx_web
        # backend's predicate heads), so "rec" completes to rect just as
        # it would natively -- graphics is genuinely available here
        page.fill("#editor", "import graphics.\nmain => rec")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("graphics's exports are offered for completion in the webasm",
              page.input_value("#editor") == "import graphics.\nmain => rect",
              repr(page.input_value("#editor")))

        print("methodcomp:")
        page.fill("#editor", 'main => "abc".le')
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("a string object completes from the dot-callable pool",
              page.input_value("#editor") == 'main => "abc".len',
              repr(page.input_value("#editor")))
        page.fill("#editor", "main => A.ma")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("a variable object completes from the dot-callable pool",
              page.input_value("#editor") == "main => A.map",
              repr(page.input_value("#editor")))
        page.fill("#editor", 'main => "abc".split(",").le')
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("a chain's last segment completes from the pool",
              page.input_value("#editor") == 'main => "abc".split(",").len',
              repr(page.input_value("#editor")))
        page.fill("#editor", "import cp.\nmain => cp.s")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("an imported module stays module-qualified",
              page.input_value("#editor").endswith("cp.scc"),
              repr(page.input_value("#editor")))
        page.fill("#editor", "import aspic_r")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("aspic_runtime is in the import list",
              page.input_value("#editor") == "import aspic_runtime",
              repr(page.input_value("#editor")))
        page.fill("#editor", "import aspic_runtime_t")
        page.evaluate(
            "var e = document.getElementById('editor');"
            "e.setSelectionRange(e.value.length, e.value.length);"
            "e.focus()")
        page.keyboard.press("Tab")
        check("aspic_runtime_template is not in the import list",
              page.input_value("#editor") == "import aspic_runtime_t    ",
              repr(page.input_value("#editor")))

        print("runswitch:")
        page.fill("#editor", "main => println(1).")
        page.fill("#argsbox", "")   # no args: the run calls main/0
        page.click("#editfull")
        check("the editor went full screen",
              "edit-full" in (page.get_attribute("body", "class") or ""))
        check("the header (brand + example selector) is hidden in the "
              "single-pane mode",
              not page.is_visible("header"),
              str(page.is_visible("header")))
        check("the download button is available in the single-pane mode",
              page.is_visible("#savefile"), str(page.is_visible("#savefile")))
        page.click("#run")
        page.wait_for_function(
            "document.body.classList.contains('term-full')", timeout=30000)
        check("Run switched right away to the full-screen terminal",
              "term-full" in (page.get_attribute("body", "class") or ""))
        check("Run is available in the term-full mode too",
              page.is_visible("#runterm"), str(page.is_visible("#runterm")))
        check("the build stamp (the commit ID) is hidden in the "
              "single-pane mode",
              not page.is_visible("#buildid"),
              str(page.is_visible("#buildid")))
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        check("the run finished and its output is showing",
              "1" in (page.text_content("#terminal") or ""))
        page.click('#tabs-term [data-view="source"]')
        check("the source tab returned to the maximized editor",
              "edit-full" in (page.get_attribute("body", "class") or ""))
        page.click("#editfull")   # back to the split for the next tests
        check("the header is visible again in the split view",
              page.is_visible("header"), str(page.is_visible("header")))

        print("viewtabs:")
        # the single-view tabs: in the split view there are none (both
        # panes are up; the toolbar keeps the source/input switch and
        # the gfx button); in the single-pane modes the four views are
        # a tab strip (source | input | output | gfx) with the active
        # one highlighted, and the gfx control pulses in the accent
        # colour when graphics are active (/gfx_frame exists: a program
        # has drawn) but the pane is hidden -- the same pulse everywhere
        # it appears.  The pulse state is polled every 600ms, so the
        # waits below go past one tick.
        check("the split view has no tab strip",
              not page.is_visible("#tabs-edit")
              and not page.is_visible("#tabs-term"))
        check("the split view's gfx button is up",
              page.is_visible("#gfxbtn"))
        page.click("#editfull")
        page.wait_for_timeout(100)
        check("edit-full shows the edit tab strip and hides the switchers",
              page.is_visible("#tabs-edit")
              and not page.is_visible("#modes")
              and not page.is_visible("#gfxbtn"))
        check("the source tab is the active one",
              page.evaluate(
                  "document.querySelector('#tabs-edit [data-view=source]')"
                  ".classList.contains('active')"))
        page.click("#tabs-edit [data-view=input]")
        page.wait_for_timeout(100)
        check("the input tab becomes the active one",
              page.evaluate(
                  "document.querySelector('#tabs-edit [data-view=input]')"
                  ".classList.contains('active')")
              and not page.evaluate(
                  "document.querySelector('#tabs-edit [data-view=source]')"
                  ".classList.contains('active')"))
        page.click("#tabs-edit [data-view=output]")
        page.wait_for_timeout(100)
        check("the output tab switches to the full-screen terminal, with "
              "the term strip up and the output tab active",
              "term-full" in (page.get_attribute("body", "class") or "")
              and page.is_visible("#tabs-term")
              and page.evaluate(
                  "document.querySelector('#tabs-term [data-view=output]')"
                  ".classList.contains('active')"))
        page.evaluate("M.FS.writeFile('/gfx_frame', 'clear 0 0 0\\n',"
                      " {encoding: 'utf8'})")
        page.wait_for_timeout(900)
        check("gfx active but hidden: the gfx tab pulses (term strip)",
              page.evaluate(
                  "document.querySelector('#tabs-term [data-view=gfx]')"
                  ".classList.contains('gfx-pulse')"))
        page.click("#tabs-term [data-view=gfx]")
        page.wait_for_timeout(150)
        check("the gfx tab shows the pane, and the pulse stops while it "
              "is visible",
              page.evaluate(
                  "document.getElementById('gfx-overlay').hidden === false")
              and not page.evaluate(
                  "document.querySelector('#tabs-term [data-view=gfx]')"
                  ".classList.contains('gfx-pulse')"))
        page.keyboard.press("Escape")   # the overlay covers the tabs
        page.wait_for_timeout(900)
        check("hiding the pane brings the pulse back",
              page.evaluate(
                  "document.querySelector('#tabs-term [data-view=gfx]')"
                  ".classList.contains('gfx-pulse')"))
        page.click("#tabs-term [data-view=source]")
        page.wait_for_timeout(900)
        check("the source tab returns to the maximized editor, and the "
              "pulse follows to the edit strip's gfx tab",
              "edit-full" in (page.get_attribute("body", "class") or "")
              and page.evaluate(
                  "document.querySelector('#tabs-edit [data-view=source]')"
                  ".classList.contains('active')")
              and page.evaluate(
                  "document.querySelector('#tabs-edit [data-view=gfx]')"
                  ".classList.contains('gfx-pulse')"))
        page.click("#editfull")   # back to the split
        page.wait_for_timeout(900)
        check("the split view has no tab strip and its gfx button pulses",
              not page.is_visible("#tabs-edit")
              and page.is_visible("#gfxbtn")
              and page.evaluate(
                  "document.getElementById('gfxbtn')"
                  ".classList.contains('gfx-pulse')"))
        page.evaluate("M.FS.unlink('/gfx_frame')")
        page.wait_for_timeout(900)
        check("the pulse clears when the graphics go away",
              not page.evaluate(
                  "document.getElementById('gfxbtn')"
                  ".classList.contains('gfx-pulse')"))

        print("plot3ddemo:")
        # exs/animation/plot3d_demo.pi: the Lorenz attractor in two
        # views -- the z-height ramp, then the step index as an explicit
        # colour scale -- each plot3d call ending in the interactive 3D
        # examination (interactive defaults to 1, and plot3d_loop raises
        # the pane through bp.gfx_show right before examination arms).
        # It is the last animation example to run end to end.  The
        # example prints nothing, so there is no prompt line to wait
        # for: the scenario synchronises on the pane itself (hidden at
        # the start -- its appearance IS the first examination arming),
        # gives that examination a real drag first (the orbit camera
        # must move), then walks the TWO stages with repeated 'q': a 'q'
        # that lands before an examination baselines its events
        # (gfx_prime) is swallowed, so the repeats can never wedge the
        # run, and the press count itself proves both stages ran (one
        # press would mean the run ended after the first examination --
        # the second plot3d never examined).
        plot3ddemo = (Path(__file__).resolve().parents[2]
                      / "exs/animation/plot3d_demo.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", plot3ddemo)
        page.fill("#argsbox", "")
        page.evaluate("window.gfxShow(false)")   # a hidden pane is the signal
        page.click("#run")
        # the pane's appearance arms examination 1; the terminal-***
        # alternative fails fast on a load/run error instead of waiting
        # out the timeout
        page.wait_for_function(
            "document.getElementById('gfx-overlay').hidden === false || "
            "(document.getElementById('terminal').textContent || '')"
            ".includes('***')",
            timeout=90000)
        page.wait_for_timeout(400)   # examination primes its events

        def cam3d():
            return page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_3d',"
                "{encoding: 'utf8'}).split('\\n')[0]; } "
                "catch (e) { return ''; } })()")

        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-stage')
                   .getBoundingClientRect();
               return [r.x, r.y, r.width, r.height]; }""")
        cx = box[0] + box[2] / 2
        cy = box[1] + box[3] / 2
        c0 = cam3d()
        page.mouse.move(cx, cy)
        page.mouse.down()
        page.wait_for_timeout(120)
        page.mouse.move(cx + 90, cy + 40)
        page.wait_for_timeout(160)
        page.mouse.up()
        page.wait_for_timeout(250)
        c1 = cam3d()
        check("the drag orbited the camera during the first examination",
              c0 != "" and c0 != c1, c0 + " -> " + c1)
        # the WebGL renderer drew the attractor (the finished frame is
        # readable back: preserveDrawingBuffer, as in gfxplot3d)
        lit = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas3d');
                var gl = cv.getContext('webgl2') || cv.getContext('webgl');
                if (!gl) return -1;
                var px = new Uint8Array(cv.width * cv.height * 4);
                gl.readPixels(0, 0, cv.width, cv.height,
                              gl.RGBA, gl.UNSIGNED_BYTE, px);
                var n = 0;
                for (var i = 0; i < px.length; i += 4)
                  if (px[i] > 10 || px[i + 1] > 10 || px[i + 2] > 10) n++;
                return n;
            }""")
        check("the WebGL renderer drew the Lorenz cloud (lit spheres)",
              lit > 200, str(lit))
        # walk the two examination stages with repeated 'q'
        done = False
        presses = 0
        for _ in range(20):
            page.keyboard.press("q")
            presses += 1
            page.wait_for_timeout(450)
            done = page.evaluate(
                "document.getElementById('state').textContent"
                ".includes('idle — last run ok')")
            if done:
                break
        check("the unmodified plot3d_demo ran to completion",
              done, "did not finish in 20 keypresses")
        check("both examination stages ran (the run needed at least two "
              "'q' presses)", presses >= 2, str(presses))
        # the cloud itself: /gfx_3d carries the camera + the 3000 points
        # of the Lorenz samples (Skip = 300, N = 3000)
        cloud = page.evaluate(
            "(function () { try { return M.FS.readFile('/gfx_3d',"
            " {encoding: 'utf8'}); } catch (e) { return null; } })()")
        npts = cloud.count("\npt ") if cloud else -1
        check("/gfx_3d carries the Lorenz cloud (cam + 3000 points)",
              cloud is not None and cloud.startswith("cam ") and npts == 3000,
              "pts=" + str(npts))
        page.evaluate("window.gfxShow(false)")

        print("cubeballsdemo:")
        # exs/animation/cubeballs.pi: balls bouncing inside a wireframe
        # cube -- the example that was blocked on `import so` (the
        # native-only dlopen FFI it seeded the RNG through).  It now
        # seeds from timex's now_ms and runs on the browser 3D path:
        # camera(Win,...) puts cam='orbit' on the window, show() branches
        # to /gfx_3d (the balls as instanced-sphere pt lines, the cube as
        # its 12 ln edges) and poll() drains the 3D gesture set, so a
        # drag orbits the camera.  The scenario runs the frame loop,
        # checks the channel carries the whole scene, that the balls MOVE
        # (the physics), that the WebGL canvas draws them, that the drag
        # orbits, and that 'q' ends the loop with the library's fps
        # report naming the example.
        cubeballs = (Path(__file__).resolve().parents[2]
                     / "exs/animation/cubeballs.pi").read_text()
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", cubeballs)
        page.fill("#argsbox", "")
        page.click("#run")
        # the loop emits /gfx_3d on its first show(): wait for the camera
        # + at least one ball + one cube edge
        page.wait_for_function(
            "(function () { try { var s = M.FS.readFile('/gfx_3d',"
            "{encoding: 'utf8'}); return s.indexOf('cam ') === 0 && "
            "s.indexOf('pt ') >= 0 && s.indexOf('ln ') >= 0; } "
            "catch (e) { return false; } })()",
            timeout=120000)
        check("the frame loop put the orbit scene on /gfx_3d", True)
        # a running graphics program RAISES the pane on its first drawn
        # frame (docked under the terminal in the split view), and while
        # the loop keeps drawing the pulse follows the 3D channel: hide
        # the pane and the gfx button pulses on /gfx_3d alone
        check("a running graphics program raises the pane by itself "
              "(docked under the terminal)",
              page.evaluate(
                  "document.getElementById('gfx-overlay').hidden === false")
              and "gfx-dock" in (page.get_attribute("body", "class") or ""))
        page.evaluate("window.gfxShow(false)")
        page.wait_for_timeout(900)
        check("hiding the pane while the 3D loop draws pulses the gfx "
              "button (/gfx_3d counts as active)",
              page.evaluate(
                  "document.getElementById('gfxbtn').classList"
                  ".contains('gfx-pulse')"))
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(900)
        check("showing the pane again stops the pulse",
              not page.evaluate(
                  "document.getElementById('gfxbtn').classList"
                  ".contains('gfx-pulse')"))
        # the whole scene: 30 balls as pt lines, the cube as 12 ln edges
        def gfx3d_lines(prefix):
            t = page.evaluate(
                "(function () { try { return M.FS.readFile('/gfx_3d',"
                " {encoding: 'utf8'}); } catch (e) { return ''; } })()")
            return [l for l in t.split("\n") if l.startswith(prefix)]
        pts1 = gfx3d_lines("pt ")
        lns = gfx3d_lines("ln ")
        check("the scene carries the 30 ball spheres and the cube's "
              "12 edges", len(pts1) == 30 and len(lns) == 12,
              f"pts={len(pts1)} ln={len(lns)}")
        # the balls move: the physics runs between the two reads
        page.wait_for_timeout(600)
        pts2 = gfx3d_lines("pt ")
        check("the balls move (the frame loop runs the physics)",
              len(pts2) == 30 and pts2 != pts1,
              f"same={pts2 == pts1}")
        # the pane up: the WebGL canvas draws the scene (the spheres are
        # small at this camera distance -- the cube's edges carry most of
        # the lit pixels, as in the native dump check)
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(400)
        lit = page.evaluate(
            """() => {
                var cv = document.getElementById('gfx-canvas3d');
                var gl = cv.getContext('webgl2') || cv.getContext('webgl');
                if (!gl) return -1;
                var px = new Uint8Array(cv.width * cv.height * 4);
                gl.readPixels(0, 0, cv.width, cv.height,
                              gl.RGBA, gl.UNSIGNED_BYTE, px);
                var n = 0;
                for (var i = 0; i < px.length; i += 4)
                  if (px[i] > 10 || px[i + 1] > 10 || px[i + 2] > 10) n++;
                return n;
            }""")
        check("the WebGL renderer drew the balls and the cube",
              lit > 500, str(lit))
        # the drag orbits the camera: poll() drains the 3D gesture set
        # for an orbit window (the gfx_poll_for branch)
        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-stage')
                   .getBoundingClientRect();
               return [r.x, r.y, r.width, r.height]; }""")
        cx = box[0] + box[2] / 2
        cy = box[1] + box[3] / 2
        c0 = gfx3d_lines("cam ")[0] if gfx3d_lines("cam ") else ""
        page.mouse.move(cx, cy)
        page.mouse.down()
        page.wait_for_timeout(120)
        page.mouse.move(cx + 90, cy + 40)
        page.wait_for_timeout(160)
        page.mouse.up()
        page.wait_for_timeout(250)
        c1lines = gfx3d_lines("cam ")
        c1 = c1lines[0] if c1lines else ""
        check("the drag orbited the camera (poll's orbit branch)",
              c0 != "" and c0 != c1, c0 + " -> " + c1)
        # 'q' ends the loop; the library's fps report names the example
        page.keyboard.press("q")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=90000)
        term = page.text_content("#terminal")
        check("'q' ended the loop and the fps report printed",
              "cubeballs:" in term, term[-200:])
        page.evaluate("window.gfxShow(false)")

        print("stoprun:")
        # The Run buttons double as the STOP buttons while a program
        # runs (red, "Stop"): the click raises window.__picatStop, which
        # the wasm build reads at its two Asyncify yield points
        # (browser_stub.c's c_gfx_sleep / c_sleep_us -- the only
        # emscripten_sleep callers in the build).  There the run is
        # longjmp'd out of browser_rerun, which returns rc 130; doRun
        # reports stopped, finishRun prints "[stopped after ... ms]" and
        # the state goes 'idle -- stopped'.  A program that yields to the
        # browser (a frame loop, an examination, a sleep loop -- every
        # animation example) stops within one sleep of the click; a
        # program that never yields again (one long synchronous
        # computation) cannot be interrupted -- nothing in a
        # single-threaded wasm can be -- and run()'s timeStamp guard
        # then keeps the Stop click that queued during the run from
        # restarting the program.
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor",
                  "import timex.\n"
                  "main =>\n"
                  "    loop(0).\n"
                  "loop(N) =>\n"
                  "    N1 = N + 1,\n"
                  "    sleep_ms(10),\n"
                  "    ((N1 mod 10) == 0 -> println(N1) ; true),\n"
                  "    loop(N1).\n")
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('running')", timeout=60000)
        # while the program runs, the button IS the stop button
        label = page.text_content("#run").strip()
        cls = page.get_attribute("#run", "class") or ""
        check("the Run button becomes a red Stop while the program runs",
              "Stop" in label and "stopmode" in cls
              and not page.is_disabled("#run"),
              label + " / " + cls)
        # the loop is running: it prints its counter every 10 sleeps
        page.wait_for_function(
            "document.getElementById('terminal').textContent"
            ".includes('10')", timeout=60000)
        # the Stop click: the run ends within one sleep (10 ms)
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — stopped')", timeout=60000)
        term = page.text_content("#terminal")
        check("the stop ended the run and reported it",
              "[stopped after" in term, term[-160:])
        label = page.text_content("#run").strip()
        cls = page.get_attribute("#run", "class") or ""
        check("the button reverts to Run after the stop",
              "Run" in label and "Stop" not in label
              and "stopmode" not in cls, label + " / " + cls)
        # the next Run takes a fresh interpreter as usual (the stop
        # abandoned the old VM mid-run; run() cleared the flag)
        page.fill("#editor", 'main => println("after the stop").\n')
        page.click("#run")
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=120000)
        term = page.text_content("#terminal")
        check("a run after the stop works", "after the stop" in term,
              term[-120:])
        # the queued-click guard, logic first: run() must reject a click
        # whose timeStamp fell inside the finished run's window (the
        # window the page recorded in runStartTs/runEndTs).  A synthetic
        # click with a mid-window timeStamp walks the same path a real
        # queued click takes.
        st0 = page.evaluate(
            "document.getElementById('state').textContent")
        rejected = page.evaluate(
            "run({ timeStamp: (window.runStartTs + window.runEndTs) / 2 });"
            "document.getElementById('state').textContent")
        check("a click from inside the last run's window is rejected "
              "(no restart)",
              "idle — last run ok" in st0 and rejected == st0,
              st0 + " -> " + rejected)
        # the real thing: a Stop click queued DURING a synchronous run
        # (the main thread is blocked in wasm; the click waits).  The
        # run finishes, the queued click is processed -- the guard must
        # keep it from restarting the program.  The program is a
        # tail-recursive burn (~2.3 s native for 150M iterations,
        # several times that in wasm), so the click at +1.6 s lands
        # mid-run on any realistic machine; if it lands before the burn
        # starts instead (a very slow fresh-interpreter), it takes the
        # requestStop path and the run still ends exactly once -- both
        # paths must not restart.
        page.fill("#editor",
                  "main =>\n"
                  "    burn(150000000, 0),\n"
                  "    println(\"burned\").\n"
                  "burn(0, S) => println(S).\n"
                  "burn(N, S) =>\n"
                  "    N1 = N - 1,\n"
                  "    S1 = S + (N mod 7),\n"
                  "    burn(N1, S1).\n")
        box = page.evaluate(
            """() => { var r = document.getElementById('run')
                   .getBoundingClientRect();
               return [r.x + r.width / 2, r.y + r.height / 2]; }""")
        page.click("#run")
        page.wait_for_timeout(1600)          # the burn is under way
        page.mouse.click(box[0], box[1])     # queues (the thread is blocked)
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — last run ok')", timeout=180000)
        page.wait_for_timeout(800)           # the queued click is processed
        term = page.text_content("#terminal")
        st = page.evaluate(
            "document.getElementById('state').textContent")
        check("a Stop click queued during a synchronous run does not "
              "restart it",
              term.count("[finished in") == 1 and "burned" in term
              and "running" not in st, st + " / " + term[-120:])

        print("gfxexamples:")
        # the eight graphics examples of exs/animation/ are packed into
        # the build's examples preload (webasm/examples/, --preload-file
        # examples@/examples) with the x-graphics- prefix, so they show
        # up in the page's examples dropdown.  Checks: the packed set is
        # exactly the eight, each packed copy is byte-identical to the
        # exs/animation/ source (the drift guard -- the copies are
        # manual, the sources keep evolving), and one of them runs from
        # the dropdown end to end: select x-graphics-balls.pi, Run, the
        # frame loop puts its first /gfx_frame down, and the red STOP
        # button ends the unbounded loop (balls only ends on 'q', so a
        # clean stop IS the completion here).
        names = ["x-graphics-%s.pi" % n for n in
                 ("balls", "chirp", "cubeballs", "graphics_tour",
                  "knight_tour", "matshow_demo", "plot3d_demo", "watch")]
        packed = page.evaluate(
            "(function () { try { return M.FS.readdir('/examples')"
            ".filter(function (f) { return f.indexOf('x-graphics-') === 0;"
            " }).sort(); } catch (e) { return null; } })()")
        check("the eight graphics examples are packed in /examples",
              packed == names, str(packed))
        srcroot = Path(__file__).resolve().parents[2] / "exs/animation"
        drift = []
        for n in names:
            disk = (srcroot / n[len("x-graphics-"):]).read_text()
            infs = page.evaluate(
                "(function (p) { try { return M.FS.readFile(p,"
                "{encoding: 'utf8'}); } catch (e) { return null; } })"
                "('/examples/" + n + "')")
            if infs != disk:
                drift.append(n)
        check("the packed copies match exs/animation/ byte for byte",
              not drift, str(drift))
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.select_option("#examples", "x-graphics-balls.pi")
        page.wait_for_function(
            "document.getElementById('editor').value"
            ".includes('balls')", timeout=30000)
        page.click("#run")
        # the loop writes /gfx_frame on its first show()
        page.wait_for_function(
            "(function () { try { return M.FS.readFile('/gfx_frame',"
            "{encoding: 'utf8'}).length > 5; } catch (e) {"
            " return false; } })()", timeout=120000)
        check("the packed x-graphics-balls example runs from the "
              "dropdown", True)
        page.click("#run")     # the red STOP button
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('idle — stopped')", timeout=60000)
        term = page.text_content("#terminal")
        check("the STOP button ends the packed example",
              "[stopped after" in term, term[-160:])

        check("no page errors", not errors, str(errors[:3]))
        browser.close()

    srv.shutdown()
    print()
    if failures:
        print(f"FAIL: page test ({len(failures)} failed: "
              + ", ".join(failures) + ")")
        sys.exit(1)
    print("PASS: page test (boot/autosave/killyank/input editor/input file/"
          "open/tabcomp/keys/nopol/gfxrender/gfxpane/gfxweb/gfxexamine/"
          "gfxplot3d/gfxplot3dc/gfx3dsphere/gfxmesh/gfxloop/gxfdmp/gfxclick/"
          "gfxwaitclick/"
          "gfxmatrix/gfxstrip/gfxmods/knight/balls/chirp/watch/matshow/tour/"
          "modcomp/methodcomp/runswitch/viewtabs/plot3ddemo/cubeballsdemo/"
          "stoprun/gfxexamples/gftouch/gfbare)")


if __name__ == "__main__":
    main()
