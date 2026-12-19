# queens_browser_check.py -- drives exs/webserver/queens_browser.pi (the
# N-queens studio that runs entirely in the browser) with headless
# chromium: the page and the static routes answer (the island program as
# text/plain, the wasm files with the right content types), the island
# mounts (the field + the button render), clicking Solve runs the CP
# IN THE TAB (no API calls -- the network log shows only static
# fetches), the board draws, and the solution read from the DOM is a
# real non-attacking queens placement.  The script starts its own
# server (needs a webasm build: bash tools/make_webasm.sh).
#
# Run: python3 test/queens_browser_check.py
# Needs playwright (pip install playwright).

import os
import subprocess
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
PICAT = ROOT / "emu" / "picat"
CWD = ROOT / "exs" / "webserver"
PORT = 8992

failures = []


def check(name, cond, msg=""):
    if cond:
        print(f"  ok: {name}")
    else:
        print(f"  FAIL: {name} {msg}")
        failures.append(name)


def main():
    logdir = ROOT / "scratch" / "queens_browser_check"
    logdir.mkdir(exist_ok=True)
    log = open(logdir / "server.log", "w")
    env = dict(os.environ)
    env["PICATPATH"] = "../../lib2:../../lib"
    proc = subprocess.Popen(
        [str(PICAT), "queens_browser.pi", str(PORT)],
        cwd=str(CWD), env=env, stdout=log, stderr=subprocess.STDOUT)
    errors = []
    api_calls = []
    try:
        import urllib.request
        for _ in range(150):
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{PORT}/",
                                            timeout=2) as r:
                    r.read()
                break
            except Exception:
                time.sleep(0.2)
        time.sleep(2)

        # the static routes first (no browser needed)
        import urllib.error
        for path, want_ct in [
                ("/queens_island.pi", "text/plain"),
                ("/picat.js", "application/javascript"),
                ("/picat.wasm", "application/wasm"),
                ("/picat-dom.js", "application/javascript")]:
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{PORT}{path}",
                                            timeout=60) as r:
                    body = r.read()
                    check(f"{path} answers 200", r.status == 200)
                    if want_ct:
                        check(f"{path} carries the content type",
                              want_ct in r.headers.get("Content-Type", ""),
                              r.headers.get("Content-Type", ""))
                    check(f"{path} has a body", len(body) > 1000, str(len(body)))
            except Exception as e:
                check(f"{path} answers 200", False, str(e))
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{PORT}/nope", timeout=10)
            check("an unknown path answers 404", False)
        except urllib.error.HTTPError as e:
            check("an unknown path answers 404", e.code == 404, str(e.code))

        # the browser: the island mounts and solves in the tab
        with sync_playwright() as p:
            browser = p.chromium.launch()
            page = browser.new_page(viewport={"width": 1100, "height": 900})
            page.on("pageerror", lambda e: errors.append(str(e)[:200]))
            page.on("request",
                    lambda r: api_calls.append(r.url) if "/api/" in r.url else None)
            page.goto(f"http://127.0.0.1:{PORT}/")

            print("the island (the browser's wasm Picat):")
            for _ in range(200):
                if page.evaluate("!!document.querySelector('#app button#solve')"):
                    break
                time.sleep(0.15)
            check("the island renders (the field + the button)",
                  page.evaluate("!!document.querySelector('#app button#solve')"))
            check("the field's initial value is 8",
                  page.evaluate("document.querySelector('#app input#n').value") == "8")

            print("solve (the CP runs in the tab, no API calls):")
            page.fill("#app input#n", "6")
            page.dispatch_event("input", "#app input#n")
            page.click("#app button#solve")
            for _ in range(200):
                if page.evaluate(
                        "document.querySelector('#app p.muted').textContent.startsWith('solved')"):
                    break
                time.sleep(0.15)
            status = page.evaluate("document.querySelector('#app p.muted').textContent")
            check("the status reports a solve", status.startswith("solved"), status)
            check("no API calls at all (all runs only in the browser)",
                  not api_calls, "; ".join(api_calls[:3]))

            print("the board:")
            rows = page.evaluate("document.querySelectorAll('#app table.board tr').length")
            cols = page.evaluate(
                "document.querySelectorAll('#app table.board tr:first-child td').length")
            qcells = page.evaluate("document.querySelectorAll('#app table.board td.q').length")
            check("a 6x6 board", rows == 6 and cols == 6, f"{rows}x{cols}")
            check("6 queen cells", qcells == 6, str(qcells))
            sol = page.evaluate(
                "[...document.querySelectorAll('#app table.board tr')].map(tr =>"
                "  [...tr.querySelectorAll('td')].findIndex("
                "    td => td.classList.contains('q')) + 1)")
            valid = (len(sol) == 6 and
                     all(sol[i] != sol[j] and abs(sol[i] - sol[j]) != j - i
                         for i in range(6) for j in range(i + 1, 6)))
            check("the solution from the DOM is a real non-attacking placement",
                  valid, str(sol))
            check("no JS errors", not errors, "; ".join(errors))
            browser.close()
    finally:
        proc.terminate()
        log.close()
    if failures:
        print(f"== queens_browser_check: {len(failures)} FAILED ==")
        raise SystemExit(1)
    print("== queens_browser_check: ALL PASS ==")


if __name__ == "__main__":
    main()
