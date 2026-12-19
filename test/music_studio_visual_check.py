# music_studio_visual_check.py -- drives exs/webserver/music_studio.pi
# (the Constrained Music Studio) with headless chromium: the page loads
# without JS errors, the genre select is filled server-side, clicking
# Generate runs the in-process CP composition (a 10 s piece, ~20-30 s),
# the status/meta lines fill, the piano-roll canvas actually draws
# (non-uniform pixels, measured with PIL -- a model that cannot view
# images), and Play becomes enabled.  The studio serves its own page,
# so this script only starts the picat server (the plain file server of
# the other visual checks is not needed).
#
# Run: python3 test/music_studio_visual_check.py
# Needs playwright (pip install playwright) and pillow.

import os
import subprocess
import sys
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
PICAT = ROOT / "emu" / "picat"
CWD = ROOT / "exs" / "webserver"
PORT = 8991

failures = []


def check(name, cond, msg=""):
    if cond:
        print(f"  ok: {name}")
    else:
        print(f"  FAIL: {name} {msg}")
        failures.append(name)


def main():
    logdir = ROOT / "scratch" / "music_studio_check"
    logdir.mkdir(exist_ok=True)
    log = open(logdir / "visual_server.log", "w")
    env = dict(os.environ)
    env["PICATPATH"] = "../../lib2:../../lib:cmusic"
    proc = subprocess.Popen(
        [str(PICAT), "music_studio.pi", str(PORT)],
        cwd=str(CWD), env=env, stdout=log, stderr=subprocess.STDOUT)
    errors = []
    try:
        # wait for the studio server to answer
        import urllib.request
        for _ in range(150):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{PORT}/", timeout=2)
                break
            except Exception:
                time.sleep(0.2)
        time.sleep(2)

        with sync_playwright() as p:
            browser = p.chromium.launch()
            page = browser.new_page(viewport={"width": 1100, "height": 900})
            page.on("pageerror", lambda e: errors.append(str(e)[:200]))
            page.goto(f"http://127.0.0.1:{PORT}/")
            time.sleep(1)

            print("the studio page:")
            check("no JS errors on load", not errors, "; ".join(errors))
            genres = page.evaluate("document.querySelectorAll('#genre option').length")
            check("the genre select is filled", genres >= 15, f"{genres} options")
            check("the piano roll starts empty",
                  page.evaluate("session === null"))

            print("generate (the in-process CP solve, ~20-30 s):")
            page.click("#generate")
            page.wait_for_function(
                "document.getElementById('status').textContent.startsWith('done:')",
                timeout=180000)
            status = page.evaluate("document.getElementById('status').textContent")
            check("the status reports the notes", "notes" in status, status)
            meta = page.evaluate("document.getElementById('meta').textContent")
            check("the meta line fills", "minor" in meta or "major" in meta, meta)
            check("Play is enabled",
                  page.evaluate("!document.getElementById('play').disabled"))

            print("the piano roll:")
            page.locator("#roll").screenshot(
                path=str(logdir / "roll.png"))
            from PIL import Image
            img = Image.open(str(logdir / "roll.png")).convert("L")
            px = img.tobytes()
            lo, hi = min(px), max(px)
            check("the canvas draws notes (non-uniform pixels)", hi - lo > 40,
                  f"contrast {hi - lo}")
            check("no JS errors overall", not errors, "; ".join(errors))
            browser.close()
    finally:
        proc.terminate()
        log.close()
    if failures:
        print(f"== music_studio_visual_check: {len(failures)} FAILED ==")
        raise SystemExit(1)
    print("== music_studio_visual_check: ALL PASS ==")


if __name__ == "__main__":
    main()
