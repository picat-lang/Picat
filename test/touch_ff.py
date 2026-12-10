#!/usr/bin/env python3
"""test/touch_ff.py -- the touch gesture handlers in Firefox.

Real touch injection is chromium-only (CDP); Firefox gets synthetic
PointerEvents (pointerType touch) through the SAME handlers, which is
the JS path the report is about.  Checks: drag pans, pinch zooms, tap
clicks -- on an examine2d run, headed FF under xvfb.
"""
import sys, threading, http.server, socketserver
from pathlib import Path
from playwright.sync_api import sync_playwright
sys.path.insert(0, str(Path(__file__).resolve().parent))
import layoutprobe as lp   # DIST + the server helper
def serve():
    class H(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=str(lp.DIST), **kw)
        def log_message(self, *a): pass
    with socketserver.TCPServer(("127.0.0.1", 0), H) as srv:
        port = srv.server_address[1]
    srv = socketserver.TCPServer(("127.0.0.1", port), H)
    srv.allow_reuse_address = True
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv, f"http://127.0.0.1:{port}/index.html"
SYN = """([kind, pts]) => {
    var cv = document.getElementById('gfx-canvas');
    var r = cv.getBoundingClientRect();
    pts.forEach(function (p) {
        var ev = new PointerEvent(
            kind, {bubbles: true, cancelable: true,
                   pointerId: p[0], pointerType: 'touch',
                   isPrimary: p[0] === 1,
                   clientX: r.left + p[1], clientY: r.top + p[2],
                   button: kind === 'pointermove' ? -1 : 0,
                   buttons: kind === 'pointerup' ? 0 : 1});
        cv.dispatchEvent(ev);
    });
    return true;
}"""
srv, url = serve()
with sync_playwright() as p:
    b = p.firefox.launch(headless=False)
    page = b.new_page(viewport={"width": 1280, "height": 800})
    page.goto(url)
    page.wait_for_function(
        "document.getElementById('state').textContent.includes('ready')",
        timeout=180000)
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
              "    println(\"ff touch ended\").\n")
    page.click("#run")
    page.wait_for_function(
        "(function () { try { var s = M.FS.readFile('/gfx_size',"
        "{encoding: 'utf8'}).trim().split(/\\s+/); "
        "return s.length === 4 && s.every(function (v) { "
        "return !isNaN(parseFloat(v)); }); } catch (e) { "
        "return false; } })()", timeout=120000)
    page.wait_for_timeout(300)
    def rd(f):
        return page.evaluate(
            "(function () { try { return M.FS.readFile('%s',"
            "{encoding: 'utf8'}).trim(); } catch (e) { return ''; } })()" % f)
    s0 = rd('/gfx_size')
    # drag: pointerdown(1) at (200,200), moves, up
    page.evaluate(SYN, ["pointerdown", [[1, 200, 200]]])
    for k in (1, 2, 3, 4, 5):
        page.evaluate(SYN, ["pointermove", [[1, 200 + 15 * k, 200 + 8 * k]]])
        page.wait_for_timeout(40)
    page.evaluate(SYN, ["pointerup", [[1, 275, 240]]])
    page.wait_for_timeout(400)
    s1 = rd('/gfx_size')
    print("ff drag pan:", s0 != s1 and s1 != "", "|", s0, "->", s1)
    # pinch: two pointers spreading
    page.evaluate(SYN, ["pointerdown", [[1, 170, 200], [2, 230, 200]]])
    for k in (1, 2, 3, 4, 5):
        page.evaluate(SYN, ["pointermove",
                            [[1, 170 - 12 * k, 200], [2, 230 + 12 * k, 200]]])
        page.wait_for_timeout(40)
    page.evaluate(SYN, ["pointerup", [[1, 110, 200]]])
    page.evaluate(SYN, ["pointerup", [[2, 290, 200]]])
    page.wait_for_timeout(400)
    s2 = rd('/gfx_size')
    print("ff pinch zoom:", s1 != s2 and s2 != "", "|", s1, "->", s2)
    # tap = click
    c0 = rd('/gfx_events').split("\n")[6]
    page.evaluate(SYN, ["pointerdown", [[1, 200, 200]]])
    page.wait_for_timeout(60)
    page.evaluate(SYN, ["pointerup", [[1, 200, 200]]])
    page.wait_for_timeout(300)
    c1 = rd('/gfx_events').split("\n")[6]
    print("ff tap click:", c1 != "?" and int(c1) > int(c0), "|", c0, "->", c1)
    b.close()
srv.shutdown()
