#!/usr/bin/env python3
"""test/gfx3d_browsers.py -- the 3D pane across browsers.

The regression test for the "the 3D shows only black in Firefox
(although it shows something in Chrome); no interaction seems to work"
report.  The instanced sphere draw used to be drawArraysInstanced with
the INDEX count (1152) as the VERTEX count of the 221-vertex sphere
buffer -- an out-of-range fetch: Chrome/ANGLE tolerated it (garbage but
visible triangles), Firefox validated strictly and rejected the whole
draw with INVALID_OPERATION (pure black; only the GL_LINES wire pass
drew).  The interaction was never dead -- the drag/wheel/keys moved the
camera all along -- but with the spheres invisible there was nothing to
SEE respond.

For each browser this script checks:
  - a synthetic single sphere at a known camera distance renders as its
    analytic disc, centred, with background corners, and the GL error
    queue is empty after the frame (the strictness check -- Firefox
    rejects an out-of-range draw with INVALID_OPERATION),
  - the packed x-graphics-cubeballs.pi example (the scene with BOTH
    passes: the instanced spheres and the wire lines) draws, with an
    empty error queue,
  - the drag orbits the camera, the wheel zooms, 'q' ends the run.

Usage:
  python3 test/gfx3d_browsers.py chromium          # headless, any host
  xvfb-run -a env LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
      python3 test/gfx3d_browsers.py firefox       # headed under X
Headless Firefox has no GL driver on this container ("Exhausted GL
driver options"), so run it HEADED under xvfb-run with software GL.

Requires: playwright (pip install playwright; for the Firefox pass
`playwright install firefox`), a prior `make -C webasm`.
Exits 0 on pass, 1 on fail.
"""

import argparse
import http.server
import math
import socketserver
import sys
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
    return srv, f"http://127.0.0.1:{port}/index.html"


READPX = """() => {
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
      var j = ((H - 1 - y) * W + x) * 4;
      return px[j] > 10 || px[j + 1] > 10 || px[j + 2] > 10;
    }
    return [n, W, H, gl.getError(), at(W >> 1, H >> 1),
            at(2, 2), at(W - 3, 2), at(2, H - 3), at(W - 3, H - 3)];
}"""

CAM = ("(function(){try{return M.FS.readFile('/gfx_3d',"
       "{encoding:'utf8'}).split('\\n')[0];}catch(e){return '';}})()")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("browser", choices=("chromium", "firefox"))
    ap.add_argument("--headless", action="store_true",
                    help="chromium only (headless Firefox has no GL here)")
    args = ap.parse_args()

    srv, url = serve()
    with sync_playwright() as p:
        if args.browser == "firefox":
            b = p.firefox.launch(headless=args.headless)
        else:
            b = p.chromium.launch()
        page = b.new_page(viewport={"width": 1280, "height": 800})
        page.goto(url)
        page.wait_for_function(
            "document.getElementById('state').textContent"
            ".includes('ready')", timeout=180000)

        print(f"{args.browser}: the synthetic single sphere:")
        page.evaluate(
            "(function () {"
            "  M.FS.writeFile('/gfx_mode', '3d');"
            "  M.FS.writeFile('/gfx_3d',"
            "    'cam 0 0 4 1.73205080756888 0.5 100\\n'"
            "    + 'pt 0 0 0 255 0 0 2.0\\n');"
            "})()")
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(600)
        got = page.evaluate(READPX)
        check("the WebGL context is up", got is not None, str(got))
        if got:
            n, W, H, err, ctr, c1, c2, c3, c4 = got
            R, D = 2.0, 4.0     # the sphere radius / the camera distance
            # the silhouette of a sphere of angular radius alpha =
            # asin(R/D) in a pinhole camera is a CIRCLE of radius
            # tan(alpha) * fovf * H/2 pixels (exact at any angle; the
            # small-angle approximation is NOT usable here: alpha is
            # 30 deg, the full half-fov).  The 16x12-segment
            # polyhedron's silhouette is a few percent inside the
            # smooth circle, the antialiased fringe adds a little back
            # -- the 0.75..1.25 band covers both and still rejects any
            # garbage draw (an out-of-range fetch reads zeros ->
            # degenerate -> ~0).
            alpha = math.asin(R / D)
            rp = math.tan(alpha) * 1.73205080756888 * (H / 2.0)
            want = 0.94 * math.pi * rp * rp / (W * H)
            frac = n / (W * H)
            check("the sphere renders as its analytic disc (the "
                  "arrays-draw garbage cannot match)",
                  0.75 * want < frac < 1.25 * want,
                  "frac=%.4f want=%.4f" % (frac, want))
            check("the sphere is centred, the corners are background",
                  bool(ctr) and not (c1 or c2 or c3 or c4), str(got))
            check("the GL error queue is empty (the strict-browser "
                  "INVALID_OPERATION check)", err == 0, str(err))
        page.evaluate("window.gfxShow(false)")

        print(f"{args.browser}: x-graphics-cubeballs.pi:")
        page.select_option("#examples", "x-graphics-cubeballs.pi")
        page.wait_for_function(
            "document.getElementById('editor').value"
            ".includes('cubeballs')", timeout=30000)
        page.click("#run")
        page.wait_for_function(
            "(function(){try{var s=M.FS.readFile('/gfx_3d',"
            "{encoding:'utf8'});return s.indexOf('cam ')===0 && "
            "s.indexOf('pt ')>=0 && s.indexOf('ln ')>=0;}catch(e){"
            "return false;}})()", timeout=120000)
        page.evaluate("window.gfxShow(true)")
        page.wait_for_timeout(900)
        got = page.evaluate(READPX)
        check("the scene draws (the wire lines + the spheres), the error "
              "queue is empty", got is not None and got[0] > 1000
              and got[3] == 0, str(got))
        cam0 = page.evaluate(CAM)
        box = page.evaluate(
            """() => { var r = document.getElementById('gfx-stage')
                   .getBoundingClientRect();
               return [r.x + r.width / 2, r.y + r.height / 2]; }""")
        page.mouse.move(box[0], box[1])
        page.mouse.down()
        page.wait_for_timeout(120)
        page.mouse.move(box[0] + 90, box[1] + 40)
        page.wait_for_timeout(160)
        page.mouse.up()
        page.wait_for_timeout(450)
        cam1 = page.evaluate(CAM)
        check("the drag orbits the camera", cam0 != "" and cam0 != cam1,
              cam0 + " -> " + cam1)
        d0 = cam1.split(" ")[3]
        page.mouse.move(box[0], box[1])
        page.mouse.wheel(0, -300)
        page.wait_for_timeout(450)
        d1 = page.evaluate(CAM).split(" ")[3]
        check("the wheel zooms", d0 != d1, d0 + " -> " + d1)
        page.keyboard.press("q")
        try:
            page.wait_for_function(
                "document.getElementById('state').textContent"
                ".includes('idle')", timeout=20000)
            check("'q' ends the run", True)
        except Exception:
            check("'q' ends the run", False)
        b.close()
    srv.shutdown()
    print()
    if failures:
        print(f"FAIL: {args.browser} 3D check ({len(failures)} failed: "
              + ", ".join(failures) + ")")
        sys.exit(1)
    print(f"PASS: {args.browser} 3D check")


if __name__ == "__main__":
    main()