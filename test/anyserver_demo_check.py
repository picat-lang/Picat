#!/usr/bin/env python3
"""anyserver_demo_check.py -- the standalone anyserver demo of the
queens_browser page, served by a PLAIN python http.server (no Picat
involved on the server side): the assembled folder must deliver the
wasm Picat to the browser and the island must solve queens in the tab.

Runs test/make_anyserver_demo.sh first (needs a webasm build:
bash tools/make_webasm.sh), serves the folder with python -m
http.server, then checks with headless chromium:
  - the page loads (index.html, served by python http.server)
  - the island mounts (the field + the button render)
  - Solve runs the CP in the tab with NO API calls at all
    (the network log shows only static fetches)
  - the solution read from the DOM is a real non-attacking placement
  - no JS errors
"""
import json
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
DEMO = ROOT / "exs/webserver/anyserver_demo"
PORT = 8997
FREE = PORT


def free_port(p):
    import socket
    s = socket.socket()
    s.bind(("", p))
    n = s.getsockname()[1]
    s.close()
    return n


def fail(msg):
    print(f"anyserver_demo_check: FAIL -- {msg}")
    sys.exit(1)


def main():
    global FREE
    r = subprocess.run(["bash", str(ROOT / "test/make_anyserver_demo.sh")],
                       capture_output=True, text=True)
    if r.returncode != 0:
        fail(r.stdout + r.stderr)
    print(r.stdout.strip().splitlines()[0])

    FREE = free_port(PORT)
    srv = subprocess.Popen(
        ["python3", "-m", "http.server", str(FREE), "--directory", str(DEMO)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        up = False
        for _ in range(50):
            try:
                with urllib.request.urlopen(
                        f"http://127.0.0.1:{FREE}/", timeout=5) as resp:
                    body = resp.read()
                    ctype = resp.headers.get("content-type", "")
                up = True
                break
            except Exception:
                time.sleep(0.2)
        if not up:
            fail(f"python http.server did not come up on port {FREE}")
        if b"PicatDom.mount" not in body:
            fail("index.html served by python http.server lacks the mount call")
        print("ok: index.html served by plain python http.server "
              f"({len(body)}b, {ctype})")
        run_browser()
    finally:
        srv.terminate()
        srv.wait(timeout=10)
    print("== anyserver_demo_check: ALL PASS ==")


def run_browser():
    api = []
    errors = []
    with sync_playwright() as p:
        b = p.chromium.launch()
        page = b.new_page(viewport={"width": 1100, "height": 900})
        page.on("request", lambda req: api.append(req.url)
                if "/picat" not in req.url and "queens_island" not in req.url
                and not req.url.endswith("/") else None)
        page.on("pageerror", lambda e: errors.append(str(e)[:200]))
        page.goto(f"http://127.0.0.1:{FREE}/")
        for _ in range(200):
            if page.evaluate(
                    "!!document.querySelector('#app button#solve')"):
                break
            time.sleep(0.15)
        if not page.evaluate("!!document.querySelector('#app button#solve')"):
            fail("the island did not mount under the plain webserver")
        print("ok: the island mounts (the field + the button)")
        page.fill("#app input#n", "6")
        page.dispatch_event("input", "#app input#n")
        page.click("#app button#solve")
        for _ in range(200):
            if page.evaluate(
                    "document.querySelector('#app p.muted')"
                    ".textContent.startsWith('solved')"):
                break
            time.sleep(0.15)
        status = page.evaluate(
            "document.querySelector('#app p.muted').textContent")
        if not status.startswith("solved"):
            fail(f"the solve did not run: {status!r}")
        print(f"ok: {status} (the CP ran in the tab)")
        sol = page.evaluate("""
          [...document.querySelectorAll('#app table.board tr')].map(tr =>
            [...tr.querySelectorAll('td')].findIndex(td =>
                td.classList.contains('q')) + 1)
        """)
        if len(sol) != 6:
            fail(f"expected 6 queens, got {sol}")
        if not all(sol[i] != sol[j] and abs(sol[i] - sol[j]) != j - i
                   for i in range(6) for j in range(i + 1, 6)):
            fail(f"not a non-attacking placement: {sol}")
        print(f"ok: the solution from the DOM is a real "
              f"non-attacking placement {json.dumps(sol)}")
        if api:
            fail("unexpected non-static requests: " + "; ".join(api[:3]))
        print("ok: no API calls at all (all runs only in the browser)")
        if errors:
            fail("JS errors: " + "; ".join(errors[:3]))
        print("ok: no JS errors")
        b.close()


if __name__ == "__main__":
    main()
