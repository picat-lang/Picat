# dom_ui_check.py -- drives webasm/dist/ui.html with headless chromium:
# the boot reaches a rendered counter (the page is ONE el-term rendered
# by lib2/dom_web.pi), the Picat handlers react to clicks, the todo
# example takes input + add, Stop ends the run at the yield point, and
# the restart takes a fresh interpreter.  Requires a prior webasm build
# (bash tools/make_webasm.sh) and playwright (pip install playwright).
#
# Run: python3 test/dom_ui_check.py

import http.server
import socketserver
import sys
import threading
import time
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
    return srv, f"http://127.0.0.1:{port}/ui.html"


COUNT = "document.querySelector('#root .count')"


def main():
    srv, url = serve()
    errors = []
    with sync_playwright() as p:
        b = p.chromium.launch()
        page = b.new_page(viewport={"width": 1100, "height": 800})
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.goto(url)

        print("boot:")
        page.wait_for_selector("#root button#plus", timeout=180000)
        check("the badge is stamped (no placeholder)",
              "__PICAT_BUILD_ID__" not in (page.text_content("#badge") or ""))
        check("the counter rendered with count 0",
              (page.text_content("#root .count") or "").strip() == "count: 0")

        print("counter handlers (Picat functions, no JavaScript):")
        page.click("#plus")
        page.wait_for_function(f"{COUNT}.textContent.includes('count: 1')",
                               timeout=10000)
        page.click("#minus")
        page.wait_for_function(f"{COUNT}.textContent.includes('count: 0')",
                               timeout=10000)
        page.click("#plus")
        page.click("#plus")
        page.wait_for_function(f"{COUNT}.textContent.includes('count: 2')",
                               timeout=10000)
        check("clicks drive the handlers", True)

        print("todo handlers (input + add, state in a Picat map):")
        page.select_option("#examples", "x_dom_todo.pi")
        page.click("#restart")
        page.wait_for_selector("#root input#what", timeout=180000)
        page.fill("#what", "milk")
        page.click("#add")
        page.wait_for_selector("#root ul li", timeout=10000)
        check("add appends the item",
              "milk" in (page.inner_text("#root ul") or ""))
        check("the input is cleared after add", page.input_value("#what") == "")
        page.fill("#what", "bread")
        page.click("#add")
        page.wait_for_function(
            "document.querySelectorAll('#root ul li').length === 2",
            timeout=10000)
        check("two items and the count line",
              "2 item(s)" in (page.inner_text("#root") or ""))

        print("input paces (clicking into the field, empty add):")
        page.fill("#what", "eggs")
        page.click("#what")   # reposition the caret: must not dispatch
        time.sleep(0.5)
        check("clicking into the field keeps the typed text",
              page.input_value("#what") == "eggs", page.input_value("#what"))
        page.click("#what")
        page.click("#add")    # click into the field then Add with text
        page.wait_for_function(
            "document.querySelectorAll('#root ul li').length === 3",
            timeout=10000)
        check("the click did not clobber the draft (no [] item)",
              "eggs" in (page.inner_text("#root ul") or "")
              and "[]" not in (page.inner_text("#root ul") or ""),
              page.inner_text("#root ul"))
        page.click("#add")    # empty draft: nothing appended
        time.sleep(0.6)
        check("an empty add adds nothing (no [] item)",
              page.evaluate("document.querySelectorAll('#root ul li').length") == 3
              and "[]" not in (page.inner_text("#root ul") or ""),
              page.inner_text("#root ul"))

        print("stop:")
        page.click("#stop")
        page.wait_for_function(
            "document.getElementById('status').textContent"
            ".includes('stopped')", timeout=20000)
        check("stop ends the run at the yield point", True)

        b.close()
    srv.shutdown()
    check("no JS errors", not errors, "; ".join(errors[:3]))
    if failures:
        print(f"== dom_ui_check: FAIL ({len(failures)}) ==")
        sys.exit(1)
    print("== dom_ui_check: ALL PASS ==")


if __name__ == "__main__":
    main()
