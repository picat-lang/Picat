#!/usr/bin/env python3
"""showcase_visual_check.py -- pixel-verify the showcase page's animation
geometry (the agent cannot view images, so the captures are MEASURED).

Builds three scratch copies of exs/webserver/templates/showcase.html, each
with a magenta outline injected around the board for exact geometry.  Two
measurement quirks were probed and compensated (2026-12-15):

  * RAW TEMPLATES carry mustache holes: served unrendered, the line
    `const N0 = {{default_n}};` is a JS SYNTAX ERROR and the whole page
    script dies silently (probed 2026-12-15: every static-server capture of
    the raw template showed 0 queens while the tail diagnostic scripts still
    ran).  The copies render the holes exactly as mustache does
    (default_n=8, max_n=12, + the text holes).  The page itself is fine --
    it renders complete through the real picat server.
  * The `rise` entry animation is DISABLED in the copies: with it active the
    first paint can land at t=0 (card at opacity 0).  Disabling it makes the
    capture timing-independent.
  * The page's params are BAKED into the copies
    (new URLSearchParams("demo=...&animate=0")) instead of passed as a query
    string -- deterministic, independent of the headless URL pipeline.

Copies:
  A  final state   -- drop .01s + baked demo&animate=0: all 8 queens at rest.
                      Asserts: board rect, 8 queens, every queen's blob
                      centroid within 0.12 squares of its square center.
  B  mid-fall      -- drop 20s + baked demo (no animate): the demo hook
                      places all 8 queens at once and the 20s stretch catches
                      them mid-fall.  Asserts EVERY queen is ABOVE its square
                      center but within one square -- each enters from just
                      above its OWN square (the old -170% tuning plunged
                      through the squares above: the "rain").
  C  old tuning    -- the previous -170% + overshoot bezier, same stretch.
                      REPORTED only: documents what the old "squares raining /
                      queens entering from below" actually measured.
  D  cycling       -- real-browser rapid back-and-forth: fetch stubbed with
                      two valid 8-queens solutions, params baked animate=0
                      (immediate renders), rise off, onerror -> red frame,
                      unhandledrejection -> cyan frame; a microtask polling
                      chain waits for the first render, then fires 20 clicks
                      (next/prev x10, ending on solution 1) and an in-page
                      DIAG paints the board outline MAGENTA iff the final
                      state is exactly 8 queens on solution 1's squares with
                      64 squares intact.  All microtask-bound -> deterministic.

Serves scratch/ over an ephemeral http port, verifies served bytes == built
bytes, captures with headless firefox to DISTINCT png names (never overwrite
the served html), then measures board rect / per-column white-blob centroids /
offsets from expected centers.  Exit 0 iff A and B hold.
Needs: python3 + PIL + firefox.
"""
import functools
import http.server
import os
import socketserver
import subprocess
import sys
import threading
import urllib.request

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "exs/webserver/templates/showcase.html")
SCR = os.path.join(ROOT, "scratch")
SOL0 = [3, 1, 6, 2, 5, 7, 4, 0]                  # 0-based column per row

MARK = ('<script>document.getElementById("board").style.outline='
        '"2px solid rgb(255,0,255)";</script>')
RISE_OFF = ("animation: rise .6s ease both;", "animation: none;")
PARAMS_LINE = "const params = new URLSearchParams(location.search);"
BAKE_A = ('const params = new URLSearchParams("demo=%5B4%2C2%2C7%2C3%2C6%2C8%2C5%2C1%5D'
          '&animate=0");')
BAKE_B = ('const params = new URLSearchParams("demo=%5B4%2C2%2C7%2C3%2C6%2C8%2C5%2C1%5D");')
GATE = ('if (FAST || DEMO) document.documentElement.classList.add("fast");',
        'if (FAST) document.documentElement.classList.add("fast");')
BAKE_D = 'const params = new URLSearchParams("animate=0");'
CYCLE_HEAD = ('<script>\n'
              'window.onerror = function() {\n'
              '  document.documentElement.style.outline = "6px solid rgb(255,0,0)";\n'
              '  return false;\n'
              '};\n'
              'window.addEventListener("unhandledrejection", function() {\n'
              '  document.documentElement.style.outline = "6px solid rgb(0,255,255)";\n'
              '});\n'
              'window.fetch = function() {\n'
              '  return Promise.resolve({ ok: true, status: 200,\n'
              '    json: function() { return Promise.resolve({ n: 8, ms: 0, count: 2,\n'
              '      solutions: [[1,5,8,6,3,7,2,4],[8,4,1,3,6,2,7,5]] }); } });\n'
              '};\n'
              '</script>')
CYCLE_BURST = ('<script>\n'
               'Promise.resolve().then(function poll(n){\n'
               '  n = n || 0;\n'
               '  var b = document.getElementById("board");\n'
               '  var q = b ? b.querySelectorAll(".queen").length : 0;\n'
               '  if (q === 0 && n < 5000) {\n'
               '    Promise.resolve().then(function(){ poll(n + 1); });\n'
               '    return;\n'
               '  }\n'
               '  var order = [];\n'
               '  for (var i = 0; i < 10; i++) { order.push("next"); order.push("prev"); }\n'
               '  for (var k = 0; k < order.length; k++) document.getElementById(order[k]).click();\n'
               '  var q2 = b.querySelectorAll(".queen").length;\n'
               '  var sol = [0,4,7,5,2,6,1,3];   // 0-based cols of [1,5,8,6,3,7,2,4]\n'
               '  var ok = q2 === 8 && b.children.length === 64;\n'
               '  if (ok) for (var r = 0; r < 8; r++) {\n'
               '    var sq = b.children[r*8 + sol[r]];\n'
               '    if (!sq || !sq.querySelector(".queen")) { ok = false; break; }\n'
               '  }\n'
               '  b.style.outline = "3px solid " + (ok ? "rgb(255,0,255)" : "rgb(255,255,0)");\n'
               '});\n'
               '</script>')

failed = []


def check(label, cond, detail=""):
    print(f"{'OK  ' if cond else 'FAIL'} {label}" + (f"  [{detail}]" if detail else ""))
    if not cond:
        failed.append(label)


def build_copies():
    tpl = open(SRC).read()
    if "translateY(-85%)" not in tpl:
        print("SKIP: template no longer has the tuned drop -- update this check")
        sys.exit(2)
    # render the mustache holes exactly as the server would -- an unrendered
    # {{default_n}} inside the script is a JS syntax error that kills the
    # whole page script silently
    for hole, val in (("{{title}}", "N-Queens, animated"),
                      ("{{tagline}}", "a Picat CP solver behind a mustache template"),
                      ("{{engine}}", "lib2/webserver + lib2/mustache + the picat cp"),
                      ("{{default_n}}", "8"),
                      ("{{max_n}}", "12")):
        if hole not in tpl:
            print(f"SKIP: hole not found in template: {hole!r}")
            sys.exit(2)
        tpl = tpl.replace(hole, val)

    def copy(name, *repls):
        t = tpl
        for a, b in repls:
            if a not in t:
                print(f"SKIP: pattern not found in template: {a!r}")
                sys.exit(2)
            t = t.replace(a, b)
        t = t.replace("</body>", MARK + "</body>")
        with open(os.path.join(SCR, name), "w") as f:
            f.write(t)

    # neutralize the fade over a 20s stretch (a capture lands at ~5% opacity,
    # invisible to pixel measurement -- we measure POSITION)
    slow = (("animation: drop .45s", "animation: drop 20s"),
            ("opacity: 0; }", "opacity: 1; }"),
            GATE)
    old = (("translateY(-85%) scale(.75)", "translateY(-170%) scale(.5)"),
           ("cubic-bezier(.16, 1, .3, 1)", "cubic-bezier(.2, 1.5, .4, 1)"))
    copy("pxA.html", RISE_OFF, ("animation: drop .45s", "animation: drop .01s"),
         (PARAMS_LINE, BAKE_A))
    copy("pxB.html", RISE_OFF, *slow, (PARAMS_LINE, BAKE_B))
    copy("pxC.html", RISE_OFF, *slow, *old, (PARAMS_LINE, BAKE_B))

    # D: real-browser cycling copy (DIAG paints its own outline; no MARK)
    t = tpl
    for a, b in (RISE_OFF, (PARAMS_LINE, BAKE_D)):
        if a not in t:
            print(f"SKIP: pattern not found in template: {a!r}")
            sys.exit(2)
        t = t.replace(a, b)
    t = t.replace("<body>", "<body>\n" + CYCLE_HEAD, 1)
    t = t.replace("</body>", CYCLE_BURST + "</body>")
    with open(os.path.join(SCR, "pxD.html"), "w") as f:
        f.write(t)


def analyze(path):
    im = Image.open(path).convert("RGB")
    px = im.load()
    w, h = im.size
    minx = miny = 10 ** 9
    maxx = maxy = -1
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if r > 180 and b > 180 and g < 90:
                minx, maxx = min(minx, x), max(maxx, x)
                miny, maxy = min(miny, y), max(maxy, y)
    if maxx < 0:
        return None
    ix0, iy0 = minx + 4, miny + 4            # inset past outline+border
    iw, ih = (maxx - minx) - 8, (maxy - miny) - 8
    sqw, sqh = iw / 8.0, ih / 8.0
    cols = {c: [] for c in range(8)}
    for y in range(iy0, iy0 + ih):
        for x in range(ix0, ix0 + iw):
            r, g, b = px[x, y]
            if r >= 215 and g >= 215 and b >= 215:
                cols[min(7, int((x - ix0) / sqw))].append((x, y))
    offsets = {}
    for c, pts in cols.items():
        if not pts:
            continue
        r_row = SOL0.index(c)
        cy = iy0 + (r_row + 0.5) * sqh
        offsets[c] = (sum(p[1] for p in pts) / len(pts) - cy) / sqh
    return {"board": (maxx - minx, maxy - miny), "cols": offsets}


SOL_A0 = [3, 1, 6, 2, 5, 7, 4, 0]     # 0-based queen columns of the demo sol


def square_contrast(path, sol0=SOL_A0):
    """Sample non-queen cell centers on a settled board; return the light/dark
    parity averages and their per-channel difference.  The settled board must
    show its checkerboard: a "lit" tint that replaced the base colors once
    erased it entirely (measured parity diff 0.0, 2026-12-15 -- the tint was
    removed); this check guards against reintroducing any wash."""
    im = Image.open(path).convert("RGB")
    px = im.load()
    w, h = im.size
    minx = miny = 10 ** 9
    maxx = maxy = -1
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if r > 180 and b > 180 and g < 90:
                minx, maxx = min(minx, x), max(maxx, x)
                miny, maxy = min(miny, y), max(maxy, y)
    if maxx < 0:
        return None
    ix0, iy0 = minx + 6, miny + 6
    iw, ih = (maxx - minx) - 12, (maxy - miny) - 12
    sqw, sqh = iw / 8.0, ih / 8.0
    light = [0, 0, 0]
    dark = [0, 0, 0]
    nl = nd = 0
    for r in range(8):
        for c in range(8):
            if c == sol0[r]:
                continue                    # skip queen cells (glyph + glow)
            x = int(ix0 + (c + 0.5) * sqw)
            y = int(iy0 + (r + 0.5) * sqh)
            p = px[x, y]
            tgt = light if (r + c) % 2 == 0 else dark
            for i in range(3):
                tgt[i] += p[i]
            if (r + c) % 2 == 0:
                nl += 1
            else:
                nd += 1
    light = [v / nl for v in light]
    dark = [v / nd for v in dark]
    return light, dark, [light[i] - dark[i] for i in range(3)]


def capture(port, name):
    html_path = os.path.join(SCR, name)
    png_path = os.path.join(SCR, name.replace(".html", "_shot.png"))
    if os.path.exists(png_path):
        os.remove(png_path)
    built = open(html_path, "rb").read()
    url = f"http://127.0.0.1:{port}/{name}"     # params are baked, no query
    served = urllib.request.urlopen(url, timeout=10).read()
    if served != built:
        print(f"FAIL: served bytes != built bytes for {name}")
        sys.exit(1)
    subprocess.run(["firefox", "--headless", "--no-remote", f"--screenshot={png_path}",
                    "--window-size=1280,900", url], capture_output=True, timeout=120)
    if not os.path.exists(png_path):
        print(f"FAIL: firefox produced no screenshot for {name}")
        sys.exit(1)
    return png_path


def scan_cycle(path):
    """Phase D: count the DIAG/error frames -- red = JS error, cyan =
    unhandled rejection, magenta = exact final state, yellow = wrong."""
    im = Image.open(path).convert("RGB")
    px = im.load()
    w, h = im.size
    red = mag = yel = cyan = 0
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            r, g, b = px[x, y]
            edge = x < 10 or y < 10 or x >= w - 10 or y >= h - 10
            if edge and r > 200 and g < 60 and b < 60:
                red += 1
            if edge and g > 200 and b > 200 and r < 60:
                cyan += 1
            if r > 180 and b > 180 and g < 90:
                mag += 1
            if r > 180 and g > 180 and b < 90:
                yel += 1
    return red, mag, yel, cyan


def main():
    build_copies()

    class Quiet(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *a):
            pass

    socketserver.TCPServer.allow_reuse_address = True
    httpd = socketserver.TCPServer(("127.0.0.1", 0),
                                   functools.partial(Quiet, directory=SCR))
    port = httpd.server_address[1]
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    try:
        pA = capture(port, "pxA.html")
        pB = capture(port, "pxB.html")
        pC = capture(port, "pxC.html")
        pD = capture(port, "pxD.html")
    finally:
        httpd.shutdown()
    A, B, C = analyze(pA), analyze(pB), analyze(pC)
    Dred, Dmag, Dyel, Dcyan = scan_cycle(pD)
    print(f"D(cycling): red={Dred} cyan={Dcyan} magenta={Dmag} yellow={Dyel}")

    for name, res in (("A(final)", A), ("B(mid-fall,new)", B), ("C(mid-fall,OLD)", C)):
        if res is None:
            check(f"{name}: board outline found", False)
            continue
        bw, bh = res["board"]
        print(f"{name}: board {bw}x{bh}px  offsets(squares, +=below center): "
              + ", ".join(f"c{c}:{o:+.2f}" for c, o in sorted(res["cols"].items())))

    check("A: board rect ~460px", A is not None and 440 <= A["board"][0] <= 485,
          str(A["board"]) if A else "-")
    check("A: all 8 queens present", A is not None and len(A["cols"]) == 8)
    check("A: every queen centered (|offset| < 0.12)",
          A is not None and all(abs(o) < 0.12 for o in A["cols"].values()))
    sc = square_contrast(pA)
    check("A: board rect for the contrast sampling", sc is not None)
    if sc:
        light, dark, diff = sc
        print("A: settled-square parity averages light=" +
              str(tuple(round(v) for v in light)) + " dark=" +
              str(tuple(round(v) for v in dark)) + " diff=" +
              str(tuple(round(v) for v in diff)))
        check("A: chessboard visible on the settled board (parity contrast >= 4)",
              min(abs(v) for v in diff) >= 4,
              f"diff={tuple(round(v) for v in diff)}")

    check("B: all 8 queens captured mid-fall (the demo hook places them at once)",
          B is not None and len(B["cols"]) == 8)
    if B and len(B["cols"]) == 8:
        offs = list(B["cols"].values())
        check("B: every queen ABOVE its square (enters from above, mid-fall)",
              all(o < -0.02 for o in offs),
              f"min={min(offs):+.2f} max={max(offs):+.2f}")
        check("B: ...and within one square (no plunging through the row above)",
              all(o > -1.05 for o in offs),
              f"min={min(offs):+.2f} max={max(offs):+.2f}")
    if C and C["cols"]:
        co = list(C["cols"].values())
        print(f"NOTE: the OLD tuning held the queens at {min(co):+.2f}..{max(co):+.2f} "
              "squares above center -- inside the SQUARE ABOVE them (the 'rain'), "
              "and its overshoot bezier (control points > 1) dipped each queen "
              "BELOW the square before settling (the 'from below').  Both are "
              "gone in the new tuning.")

    check("D: no JS errors / rejections during 20 rapid flips",
          Dred == 0 and Dcyan == 0, f"red={Dred} cyan={Dcyan}")
    check("D: cycling ends on the EXACT solution (8 queens, board intact)",
          Dmag > 50 and Dyel == 0, f"magenta={Dmag} yellow={Dyel}")

    print("== visual check: " + ("ALL PASS ==" if not failed else f"FAILURES: {failed} =="))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()