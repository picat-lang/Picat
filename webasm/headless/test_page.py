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
               (localStorage), File > New clears the editors and the
               stored state, so a reopen does not resurrect them
  inputeditor  the source/input switch keeps both contents, the pane
               label names the input file the argument names
  inputfile    a program reads the input editor's content as input.txt
               with the regular Picat predicates (open + read_line),
               run with input.txt as argument
  openfile     File > Open replaces the editor that is showing (the
               source when the source is up, the input when it is)

Usage:  python3 webasm/headless/test_page.py [--headless]
Requires: playwright (pip install playwright), the prior `make` in
webasm/ (dist/picat.js + picat.wasm + picat.data exist).
"""

import argparse
import functools
import http.server
import socketserver
import sys
import tempfile
import threading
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
        ctx = browser.new_context()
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
        page.click("#termedit")
        check("the editor button returned to the maximized editor",
              "edit-full" in (page.get_attribute("body", "class") or ""))
        page.click("#editfull")   # back to the split for the next tests
        check("the header is visible again in the split view",
              page.is_visible("header"), str(page.is_visible("header")))

        check("no page errors", not errors, str(errors[:3]))
        browser.close()

    srv.shutdown()
    print()
    if failures:
        print(f"FAIL: page test ({len(failures)} failed: "
              + ", ".join(failures) + ")")
        sys.exit(1)
    print("PASS: page test (boot/autosave/input editor/input file/"
          "open/tabcomp/modcomp/methodcomp/runswitch)")


if __name__ == "__main__":
    main()
