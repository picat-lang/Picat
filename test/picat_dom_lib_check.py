# picat_dom_lib_check.py -- drives webasm/dist/host.html (a plain host
# page using the Picat DOM library, picat-dom.js) with headless chromium:
# the island mounts into #counter-app and Picat renders its content, the
# island's Picat handlers react to clicks, the WIRED section keeps the
# page's own markup (data-picat-input / data-picat-click elements) and
# the Picat handlers update the data-picat-bind element through the
# state JSON, the state is shown on the page, and the per-instance stop
# is isolated: stopping the island leaves the wired app running, and a
# restart takes a fresh interpreter.  Requires a prior webasm build
# (bash tools/make_webasm.sh) and playwright (pip install playwright).
#
# Run: python3 test/picat_dom_lib_check.py

import http.server
import socketserver
import threading
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "webasm" / "dist"

failures = []


def check(name, cond, msg=""):
    if cond:
        print(f"  ok: {name}")
    else:
        print(f"  FAIL: {name} {msg}")
        failures.append(name)


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=str(DIST), **kw)

    def log_message(self, *a):
        pass


def serve():
    with socketserver.TCPServer(("127.0.0.1", 0), Handler) as srv:
        port = srv.server_address[1]
    srv = socketserver.TCPServer(("127.0.0.1", port), Handler)
    srv.allow_reuse_address = True
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    return srv, port


def wait_island_rendered(page, tries=100):
    """the island paints on a 60 ms poll after the interpreter boots"""
    import time
    for _ in range(tries):
        if page.evaluate("!!document.querySelector('#counter-app p')"):
            return True
        time.sleep(0.15)
    return False


def wait_wire_state(page, needle, tries=100):
    import time
    for _ in range(tries):
        j = page.evaluate("document.getElementById('state-json').textContent")
        if j and needle in j:
            return True
        time.sleep(0.15)
    return False


def wait_wire_state_briefly(page, needle, tries=6):
    import time
    for _ in range(tries):
        j = page.evaluate("document.getElementById('state-json').textContent")
        if j and needle in j:
            return True
        time.sleep(0.25)
    return False


def main():
    srv, port = serve()
    errors = []
    try:
        with sync_playwright() as p:
            browser = p.chromium.launch()
            page = browser.new_page(viewport={"width": 1100, "height": 900})
            page.on("pageerror", lambda e: errors.append(str(e)[:200]))
            page.goto(f"http://127.0.0.1:{port}/host.html")

            print("island (Picat renders #counter-app):")
            ok_boot = wait_island_rendered(page)
            check("the island's Picat markup is painted", ok_boot)
            count = page.evaluate("document.querySelector('#counter-app p').textContent")
            check("the island renders the initial count", "count: 0" in count, count)

            print("island handlers (Picat functions, no JavaScript):")
            page.click("#counter-app button#plus")
            page.wait_for_function(
                "document.querySelector('#counter-app p').textContent.includes('count: 1')")
            check("plus drives the handler", True)
            page.click("#counter-app button#plus")
            page.wait_for_function(
                "document.querySelector('#counter-app p').textContent.includes('count: 2')")
            check("a second click drives it again", True)
            page.click("#counter-app button#minus")
            page.wait_for_function(
                "document.querySelector('#counter-app p').textContent.includes('count: 1')")
            check("minus drives the guarded handler", True)

            print("wired (the page's own markup, Picat handlers):")
            # the greeting updates on CHANGE (blur), not on every
            # keystroke: per-keystroke updates read as broken repetition
            page.fill("#who", "Ada")
            check("typing alone does not commit the greeting yet",
                  not wait_wire_state_briefly(page, "Hello, Ada!"))
            page.dispatch_event("#who", "change")
            check("the change (blur) commits the greeting",
                  wait_wire_state(page, "Hello, Ada!"))
            greeting = page.evaluate("document.querySelector('[data-picat-bind=greeting]').textContent")
            check("the bind element shows the state", "Hello, Ada!" in greeting, greeting)

            page.click("#shout")
            page.wait_for_function(
                "document.querySelector('[data-picat-bind=greeting]').textContent.includes('HELLO, Ada!!!')")
            check("shout repeats the name in caps", True)

            print("per-instance stop (the island stops, the wired app keeps running):")
            page.click("#island-stop")
            page.wait_for_function(
                "document.getElementById('island-status').textContent === 'stopped'",
                timeout=20000)
            check("the island stops at the yield point", True)
            page.fill("#who", "Grace")
            page.dispatch_event("#who", "change")
            check("the wired app still runs (isolation)",
                  wait_wire_state(page, "Hello, Grace!"))
            check("the wired bind element shows the new state",
                  "Hello, Grace!" in page.evaluate(
                      "document.querySelector('[data-picat-bind=greeting]').textContent"))

            print("island restart (a fresh interpreter):")
            page.click("#island-restart")
            page.wait_for_function(
                "document.querySelector('#counter-app p') && document.querySelector('#counter-app p').textContent.includes('count: 0')")
            check("the fresh island renders the initial state", True)
            page.click("#counter-app button#plus")
            page.wait_for_function(
                "document.querySelector('#counter-app p').textContent.includes('count: 1')")
            check("the fresh island's handlers work", True)

            check("no JS errors", not errors, "; ".join(errors))
            browser.close()
    finally:
        srv.shutdown()
    if failures:
        print(f"== picat_dom_lib_check: {len(failures)} FAILED ==")
        raise SystemExit(1)
    print("== picat_dom_lib_check: ALL PASS ==")


if __name__ == "__main__":
    main()
