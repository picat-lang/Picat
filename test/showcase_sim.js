// showcase_sim.js -- run the showcase page's JavaScript under a fake DOM.
//
// The curl-based integration suite never executes the page JS, so front-end
// regressions are invisible to it.  This harness extracts the <script> from
// templates/showcase.html and runs it against a minimal fake DOM + fake
// fetch, in TWO phases:
//   1. normal session: load (n=8), switch to n=4, then RAPID next/prev
//      cycling (clicks mid-animation) -- board integrity, queen POSITIONS
//      (row r, 0-based column sol[r]-1), pager state, zero JS errors;
//   2. the ?demo= hook (the screenshot/visual-check path): renders the given
//      solution instantly -- positions + "demo solution" stats + pager.
// Run via test/showcase_js_check.sh (needs node).
"use strict";
const fs = require("fs");

// ---------- minimal fake DOM ----------
class CL {
  constructor() { this.s = new Set(); }
  add(c) { this.s.add(c); }
  remove(c) { this.s.delete(c); }
  contains(c) { return this.s.has(c); }
  toString() { return [...this.s].join(" "); }
}
class El {
  constructor(tag) {
    this.tagName = tag; this.children = []; this.classList = new CL();
    this.style = {}; this._text = ""; this.disabled = false; this.listeners = {};
  }
  set className(v) {
    this.classList = new CL();
    String(v).split(/\s+/).filter(Boolean).forEach((c) => this.classList.add(c));
  }
  get className() { return this.classList.toString(); }
  set innerHTML(v) { if (v === "") this.children = []; }
  get innerHTML() { return ""; }
  appendChild(c) { this.children.push(c); return c; }
  set textContent(v) { this._text = String(v); this.children = []; }
  get textContent() { return this._text; }
  addEventListener(t, f) { (this.listeners[t] = this.listeners[t] || []).push(f); }
  fire(t, ev) { (this.listeners[t] || []).forEach((f) => f(ev || {})); }
  click() { if (!this.disabled) this.fire("click", {}); }
  get clientWidth() { return 440; }
  get offsetWidth() { return 440; }
}
function makeEnv(search) {
  const ids = {};
  for (const id of ["card", "board", "msg", "stats", "pos", "n", "nval", "solve", "prev", "next"])
    ids[id] = new El("div");
  return {
    ids,
    document: {
      getElementById: (id) => ids[id],
      createElement: (t) => new El(t),
      documentElement: new El("html"),
      addEventListener: () => {},
    },
    window: { addEventListener: () => {} },
    location: { search },
  };
}

// ---------- fake fetch (1-based columns, like the real API) ----------
const SOL8A = [1, 5, 8, 6, 3, 7, 2, 4];
const SOL8B = SOL8A.map((c) => 9 - c);           // mirror of a valid solution
const SOL4A = [2, 4, 1, 3], SOL4B = [3, 1, 4, 2];
async function fakeFetch(url) {
  const n = parseInt(new URL(url, "http://x").searchParams.get("n"), 10);
  let sols = [];
  if (n === 8) sols = [SOL8A, SOL8B];
  else if (n === 4) sols = [SOL4A, SOL4B];
  return {
    ok: n >= 1 && n <= 12,
    status: n >= 1 && n <= 12 ? 200 : 400,
    json: async () => ({ n, ms: 1, count: sols.length, solutions: sols }),
  };
}

// ---------- extract the page JS ----------
const html = fs.readFileSync(process.argv[2] || "exs/webserver/templates/showcase.html", "utf8");
const js = html.split("<script>")[1].split("</script>")[0]
               .replace("{{default_n}}", "8").replace("{{max_n}}", "12");

const errors = [];
function report(kind, e) {
  errors.push(kind + ": " + (e && e.message ? e.message : e));
  console.log("!! " + kind + ": " + (e && e.message ? e.message : e));
  if (e && e.stack) console.log(e.stack.split("\n").slice(0, 7).join("\n"));
}
process.on("uncaughtException", (e) => report("uncaughtException", e));
process.on("unhandledRejection", (e) => report("unhandledRejection", e));

const runner = new Function("document", "window", "location", "fetch",
                            "setTimeout", "clearTimeout", "URLSearchParams", js);
function runPage(search) {
  const env = makeEnv(search);
  runner(env.document, env.window, env.location, fakeFetch,
         setTimeout, clearTimeout, URLSearchParams);
  return env;
}

// ---------- helpers ----------
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
function snapshot(env, label) {
  const board = env.ids.board, sqs = board.children;
  const stray = sqs.filter((e) => !e.classList.contains("sq")).length;
  let queens = 0, lit = 0, misplaced = 0;
  sqs.forEach((sq) => {
    if (sq.classList.contains("lit")) lit++;
    sq.children.forEach((q) => {
      if (q.classList.contains("queen")) queens++;
      else misplaced++;
    });
  });
  console.log(`${label}: board=${sqs.length} queens=${queens} lit=${lit}` +
              ` stray=${stray} misplaced=${misplaced} pos="${env.ids.pos.textContent}"` +
              ` prevDis=${env.ids.prev.disabled} nextDis=${env.ids.next.disabled}` +
              ` solved=${board.classList.contains("solved")} errs=${errors.length}`);
  return { sqs: sqs.length, queens, misplaced, errors: errors.length };
}
let failed = 0;
function check(label, cond) {
  console.log(`${cond ? "OK  " : "FAIL"} ${label}`);
  if (!cond) { failed++; process.exitCode = 1; }
}
// the queens of a 1-based solution must sit on row r, 0-based column sol[r]-1
function queensMatch(board, sol) {
  const n = sol.length;
  for (let r = 0; r < n; r++) {
    const sq = board.children[r * n + (sol[r] - 1)];
    if (!sq || !sq.children.some((q) => q.classList && q.classList.contains("queen")))
      return false;
  }
  return true;
}

// ---------- the two phases ----------
(async () => {
  // -- phase 1: the normal session --
  const env = runPage("");
  const board = env.ids.board;

  await sleep(2800);                       // initial solve(8) + animation settles
  const s0 = snapshot(env, "after load n=8");
  check("load: board has 64 squares", s0.sqs === 64);
  check("load: 8 queens", s0.queens === 8);
  check("load: queens on the right squares", queensMatch(board, SOL8A));

  env.ids.n.value = "4";
  env.ids.n.fire("change");                // switch to 4-queens
  await sleep(900);
  const s1 = snapshot(env, "after switch n=4");
  check("switch: board has 16 squares", s1.sqs === 16);
  check("switch: 4 queens", s1.queens === 4);
  check("switch: queens on the right squares", queensMatch(board, SOL4A));

  for (let i = 0; i < 15; i++) {           // rapid cycling, clicks mid-animation
    env.ids.next.click(); await sleep(120);
    env.ids.prev.click(); await sleep(120);
    if (i % 5 === 4) {
      const sn = snapshot(env, `cycle ${i + 1}`);
      check(`cycle ${i + 1}: 16 squares`, sn.sqs === 16);
      check(`cycle ${i + 1}: no misplaced nodes`, sn.misplaced === 0);
      check(`cycle ${i + 1}: queens on the right squares`, queensMatch(board, SOL4A));
    }
  }
  await sleep(2600);
  const fin = snapshot(env, "final settled");
  check("final: 16 squares", fin.sqs === 16);
  check("final: exactly 4 queens", fin.queens === 4);
  check("final: no misplaced nodes", fin.misplaced === 0);
  check("final: queens on the right squares", queensMatch(board, SOL4A));

  // -- phase 2: the ?demo= hook (the screenshot path) --
  const DEMO_SOL = [4, 2, 7, 3, 6, 8, 5, 1];
  const env2 = runPage("?demo=%5B4%2C2%2C7%2C3%2C6%2C8%2C5%2C1%5D&animate=0");
  await sleep(60);                          // let any stray timer run
  const d0 = snapshot(env2, "demo hook");
  check("demo: board has 64 squares", d0.sqs === 64);
  check("demo: 8 queens", d0.queens === 8);
  check("demo: queens on the right squares", queensMatch(env2.ids.board, DEMO_SOL));
  check("demo: stats say 'demo solution'", env2.ids.stats.textContent === "demo solution");
  check("demo: pager shows 1 of 1, both disabled",
        env2.ids.pos.textContent === "1 of 1" &&
        env2.ids.prev.disabled && env2.ids.next.disabled);

  check("all phases: no JS errors", errors.length === 0);
  console.log(failed === 0 ? "== showcase JS: ALL PASS ==" : "== showcase JS: FAILURES ==");
})().catch((e) => {
  console.log("!! IIFE died:", e && e.stack ? e.stack.split("\n").slice(0, 7).join("\n") : e);
  process.exitCode = 1;
});