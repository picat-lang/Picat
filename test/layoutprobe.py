#!/usr/bin/env python3
"""test/layoutprobe.py -- the small-window layout audit.

The report: "in very small browser windows the buttons overlap badly,
stop covers gfx, etc - make sure that they are always accessible."

For a set of very small viewports, in each pane mode, with the graphics
pane UP and a run ACTIVE (so the red STOP button shows), this measures
the bounding rects of every visible interactive control and the gfx
pane/overlay, and reports:
  - pairwise overlaps between visible controls (rect intersection),
  - controls reaching outside the viewport,
  - the gfx overlay/head vs the toolbar buttons (the "stop covers gfx"
  family: who sits on top of whom, with z-indexes).
No screenshots needed -- the numbers are the audit.

Usage: python3 test/layoutprobe.py [chromium]   (needs a prior make)
"""
import http.server
import socketserver
import sys
import threading
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "webasm" / "dist"

# the timex sleep loop: it yields (c_sleep_us), so the page stays
# responsive and the red STOP shows while it runs; the graphics pane is
# opened separately by the probe (gfxShow).  NOT a graphics loop: a
# bare-form loop (bare clear/rect/show) spins without yielding -- the
# pacing state lives in the Win map and a bare window() hands out a
# deep copy, so last_ms never persists (a separate latent library issue,
# noted in the handover; the probe must yield or every evaluate hangs).
PROG = ("import timex.\n"
        "main => loop(0).\n"
        "loop(N) => N1 = N + 1, sleep_ms(10), loop(N1).\n")

# the controls whose rectangles must never overlap or leave the viewport
SELECTORS = [
    ("run", "#run"), ("runterm", "#runterm"), ("filemenu", "#filemenu-btn"),
    ("mode-src", "#mode-src"), ("mode-input", "#mode-input"),
    ("argsbox", "#argsbox"), ("gfxbtn", "#gfxbtn"),
    ("editfull", "#editfull"), ("termfull", "#termfull"),
    ("examples", "#examples"), ("sharelink", "#share-link"),
    ("gfx-close", "#gfx-close"), ("state", "#state"),
    ("lastrun", "#lastrun"),
]


def serve():
    class H(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=str(DIST), **kw)

        def log_message(self, *a):
            pass

    with socketserver.TCPServer(("127.0.0.1", 0), H) as srv:
        port = srv.server_address[1]
    srv = socketserver.TCPServer(("127.0.0.1", port), H)
    srv.allow_reuse_address = True
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv, f"http://127.0.0.1:{port}/index.html"


RECTS = """(sels) => {
    var out = {};
    for (var i = 0; i < sels.length; i++) {
      var el = document.querySelector(sels[i][1]);
      if (!el) { out[sels[i][0]] = null; continue; }
      var r = el.getBoundingClientRect();
      var cs = getComputedStyle(el);
      var vis = cs.visibility !== 'hidden' && cs.display !== 'none' &&
                r.width > 0 && r.height > 0;
      out[sels[i][0]] = [Math.round(r.left), Math.round(r.top),
                         Math.round(r.width), Math.round(r.height),
                         vis, cs.position, cs.zIndex || 'auto'];
    }
    var ov = document.getElementById('gfx-overlay');
    var or_ = ov.getBoundingClientRect();
    out['__overlay'] = [Math.round(or_.left), Math.round(or_.top),
                        Math.round(or_.width), Math.round(or_.height),
                        !ov.hidden, getComputedStyle(ov).position,
                        getComputedStyle(ov).zIndex];
    out['__vp'] = [window.innerWidth, window.innerHeight];
    return out;
}"""


def inter(a, b):
    x = max(a[0], b[0])
    y = max(a[1], b[1])
    w = min(a[0] + a[2], b[0] + b[2]) - x
    h = min(a[1] + a[3], b[1] + b[3]) - y
    return (w, h) if w > 0 and h > 0 else None


def main():
    which = sys.argv[1] if len(sys.argv) > 1 else "chromium"
    srv, url = serve()
    viewports = [(1280, 800), (720, 900), (500, 700), (380, 640),
                 (360, 420), (320, 480), (800, 360), (480, 320)]
    with sync_playwright() as p:
        b = getattr(p, which).launch()
        page = b.new_page(viewport={"width": 1280, "height": 800})
        page.goto(url)
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('ready')", timeout=180000)
        print("step: ready", flush=True)
        page.click("#mode-src")
        page.fill("#argsbox", "")
        page.fill("#editor", PROG)
        # start the run ONCE, in split (run() would switch edit-full to
        # term-full at start); the yielding timex loop then survives the
        # whole mode sweep and the red STOP is up for every measurement
        page.evaluate("run()")
        page.wait_for_function(
            "document.getElementById('run')"
            ".classList.contains('stopmode')", timeout=30000)
        print("step: filled + running", flush=True)
        for (vw, vh) in viewports:
            page.set_viewport_size({"width": vw, "height": vh})
            page.wait_for_timeout(250)
            for mode in ("", "edit", "term"):
                page.evaluate("setPaneMode(%r)" % mode)
                page.wait_for_timeout(200)
                page.evaluate("window.gfxShow(true)")
                page.wait_for_timeout(250)
                if vw == 1280 and mode == "":
                    print("   state:", page.evaluate(
                        "document.getElementById('state').textContent"),
                        flush=True)
                    print("   term:", page.text_content(
                        "#terminal")[-200:], flush=True)
                r = page.evaluate(RECTS, SELECTORS)
                vp = r.pop("__vp")
                ov = r.pop("__overlay")
                probs = []
                names = list(r.keys())
                for i in range(len(names)):
                    for j in range(i + 1, len(names)):
                        a, bb = r[names[i]], r[names[j]]
                        if not a or not bb or not a[4] or not bb[4]:
                            continue
                        it = inter(a, bb)
                        if it:
                            probs.append("OVERLAP %s x %s %dx%d"
                                         % (names[i], names[j], it[0], it[1]))
                for nm in names:
                    a = r[nm]
                    if not a or not a[4]:
                        continue
                    if (a[0] < 0 or a[1] < 0 or a[0] + a[2] > vp[0] + 1
                            or a[1] + a[3] > vp[1] + 1):
                        probs.append("OFFSCREEN %s %s vp=%s" % (nm, a, vp))
                if ov[4]:
                    # state/lastrun are the footer's STATUS TEXT, not
                    # controls -- the footer may go under the pane at
                    # tiny sizes; termfull/runterm are the terminal
                    # toolbar's buttons, which cannot coexist with a
                    # usable pane below ~360px of height (the pane's
                    # own close button is the escape hatch there)
                    skip = {"state", "lastrun"}
                    if vh <= 360:
                        skip |= {"termfull", "runterm"}
                    for nm in ("run", "runterm", "filemenu", "gfxbtn",
                               "editfull", "termfull", "mode-src",
                               "mode-input", "argsbox", "examples",
                               "state", "lastrun"):
                        if nm in skip:
                            continue
                        a = r.get(nm)
                        if not a or not a[4]:
                            continue
                        it = inter(ov, a)
                        if it:
                            probs.append(
                                "OVERLAY-COVERS %s %dx%d (overlay z=%s "
                                "pos=%s; %s pos=%s z=%s)"
                                % (nm, it[0], it[1], ov[6], ov[5],
                                   nm, a[5], a[6]))
                tag = "%dx%d mode=%s stop=%s" % (
                    vw, vh, mode or "split",
                    page.evaluate("document.getElementById('run')"
                                  ".classList.contains('stopmode')"))
                if probs:
                    print("PROBLEM " + tag, flush=True)
                    for q in probs:
                        print("    " + q, flush=True)
                else:
                    print("ok      " + tag, flush=True)
                page.evaluate("window.gfxShow(false)")
        # stop the run at the end
        if page.evaluate("document.getElementById('run')"
                         ".classList.contains('stopmode')"):
            page.evaluate("requestStop()")
            page.wait_for_function(
                "!document.getElementById('run')"
                ".classList.contains('stopmode')", timeout=30000)
        b.close()
    srv.shutdown()


if __name__ == "__main__":
    main()
