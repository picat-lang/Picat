#!/usr/bin/env node
/* completion_audit.js -- can tab completion have completed every
 * word-like token of every example, from every prefix of it?
 *
 * THE QUESTION.  For every word-like token (a Picat identifier: letters,
 * digits, underscores and dots that START WITH A LETTER -- the regex is
 * [A-Za-z_][A-Za-z0-9_.]*, letter-initial tokens only) in every example
 * under exs/ (recursively),
 * and for every prefix P of
 * the token with |P| >= 1: take the WHOLE file, truncate only this
 * token to P, put the caret right after P, and ask the completion
 * engine what it offers.  The token "should have been completable":
 * the part of the word from |P| up to the end of the word or to the
 * next dot, whichever comes first, appended to P must be among the
 * offered candidates.  A prefix where that is not the case is a
 * DEVIATION; all of them are collected.
 *
 * Reading of the rule, spelled out: with token W and prefix P = W[:k],
 * let j be the index of the next '.' at or after k, or the end of W
 * when there is none; the expected completion is the segment from the
 * last dot before P up to W[:j].  When j == k the prefix already
 * completes the current dot-segment (the next char is a dot): the
 * remainder is empty and the engine by design never offers the
 * already-typed exact word (candidatesFor's `w !== prefix`), so the
 * check would be unsatisfiable -- that prefix is vacuous and is
 * counted, not checked.  A trailing '.' of a sentence ("... the main.")
 * is stripped from the token first -- it is punctuation, not part of
 * the word.
 *
 * WHY THE UNDERSCORES ARE PART OF THE TOKEN.  The engine's wordAtCaret
 * walks [A-Za-z0-9_], so an identifier like pg_svg is ONE word to it.
 * The first audit split tokens at underscores ([A-Za-z][A-Za-z0-9.]*),
 * and truncating the fragment created a chimera word (the pg of
 * pg_svg -> p_svg, the hole of pigeon_hole -> pigeon_h): the engine
 * correctly completed the chimera to the real word, but the fragment
 * expectation (pg, hole) is not a word anywhere and can never be
 * offered -- 60% of the first run's deviations were that artifact.
 *
 * THE TWO ENGINES.  The completion engine is shared with the webasm
 * playground, and the VS Code extension vendors a copy of it:
 *   webasm  -> webasm/browser/completion.js (the page's engine)
 *   vscode  -> vscode-picat/vendor/completion.js (the extension's copy;
 *              when vendor/ is missing the extension falls back to the
 *              webasm copy in dev mode, and so does this audit, with a
 *              warning in the report)
 * Each engine is audited on its own; the two reports are compared by
 * count, since a stale vendor/ copy would show up as a difference.
 *
 * PARALLELISM.  One forked node process PER FILE (not per shard): a
 * file's prefixes are never blocked by another file, and `top` / `ps`
 * show exactly which file each worker is checking, because the file
 * is in the worker's command line:
 *   node .../completion_audit.js --worker exs/animation/balls.pi ...
 * --jobs caps how many of them run at once (default: CPU count, under
 * two HARD CEILINGS: at most 64 worker processes and a fleet RAM
 * budget of at most 300 GB at 256 MB per worker).  The worker branch
 * ENDS the module for a worker: main() runs only in a top-level
 * (no --worker) process -- the fall-through bug of 2026-12-12 let
 * every worker reach main() and fork its own fleet, each of those the
 * same again: 6700+ node orphans, ~320 GB RSS, the machine dead.
 * The module-source reader MEMOIZES by module name: the repo sits on
 * an NFS mount and a per-query fs read per module made every engine
 * query very slow; the cache reads each module source at most once.
 *
 * USAGE.  node test/completion_audit.js [options]
 *   --engine webasm|vscode|both   which engines to audit (default both)
 *   --jobs N                      worker processes (default: CPU count,
 *                                 capped at 64 and by the 300 GB RAM
 *                                 budget, see PARALLELISM)
 *   --out DIR                     report directory (default scratch/completion-audit)
 *   --only REGEX                  audit only files whose path matches
 *   --max-lines N                 skip files longer than N lines (the
 *                                 engine parses the WHOLE truncated
 *                                 file per query, so a 10k-line file
 *                                 would pin one worker for minutes);
 *                                 default 10000, 0 = no cap; skipped
 *                                 files are listed in the summary
 *   --sample N                    print N sample deviations on stdout
 *
 * OUTPUT.  <out>/<engine>.deviations.txt  one line per deviation:
 *   file:offset token k=<prefix> expected=<W[:j]> offered=<first 6>
 * <out>/<engine>.summary.json      counts (files, tokens, prefixes
 *   checked, vacuous, deviations) + per-file deviation counts.
 */
'use strict';
const path = require('path');
const fs = require('fs');
const cp = require('child_process');
const os = require('os');

const ROOT = path.join(__dirname, '..');
const ENGINE_FILES = {
  webasm: path.join(ROOT, 'webasm', 'browser', 'completion.js'),
  vscode: path.join(ROOT, 'vscode-picat', 'vendor', 'completion.js'),
};

function walk(dir, out) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (e.name.endsWith('.pi')) out.push(p);
  }
  return out;
}

/* the word-like scanner: a Picat identifier -- letters/digits/
   underscores and dots, STARTING WITH A LETTER (the regex is
   [A-Za-z_][A-Za-z0-9_.]*, letter-initial tokens kept only).  The
   underscores are part of the token because the engine's wordAtCaret
   walks [A-Za-z0-9_], so pg_svg is ONE word to it; a token split at
   an underscore would truncate into a DIFFERENT real word (the pg of
   pg_svg -> p_svg, the hole of pigeon_hole -> pigeon_h) that the
   engine correctly completes, while the fragment expectation (pg,
   hole) is a word nowhere and can never be offered.  A trailing
   sentence period is punctuation, not part of the word. */
const WORD_RE = /[A-Za-z_][A-Za-z0-9_.]*/g;
function scanTokens(text) {
  const toks = [];
  let m;
  WORD_RE.lastIndex = 0;
  while ((m = WORD_RE.exec(text)) !== null) {
    if (m[0].startsWith('_')) continue;   /* not letter-initial */
    let w = m[0];
    while (w.endsWith('.')) w = w.slice(0, -1);
    if (w.length) toks.push({ start: m.index, word: w });
  }
  return toks;
}

/* the module universe, the way the VS Code host builds it
   (refreshPiFiles in extension.js): the workspace .pi files at ANY
   depth (exs/ is the workspace; capped at 500 like the extension's
   findFiles) plus the standard-library dirs -- basenames feed the
   importable-modules completion, full paths the source scan.  The
   audit's old list had lib2/lib only, so an import of a WORKSPACE
   module (import pvm. with pvm.pi in exs/parallel/pvm/, import
   pg_ascii. with pg_ascii.pi in exs/debug/) could never complete,
   while the real extension completes it. */
function moduleMap() {
  const map = new Map();
  walk(path.join(ROOT, 'exs'), []).sort().slice(0, 500).forEach((f) => {
    const b = path.basename(f);
    if (!map.has(b)) map.set(b, f);
  });
  for (const d of [path.join(ROOT, 'lib2'), path.join(ROOT, 'lib')]) {
    let entries = [];
    try { entries = fs.readdirSync(d); } catch (e) { /* absent */ }
    for (const f of entries) {
      if (f.endsWith('.pi') && !map.has(f)) map.set(f, path.join(d, f));
    }
  }
  return map;
}

/* the module-source reader.  A source that genuinely does not exist is
   memoized as null; a source whose read THREW is not memoized (a
   transient NFS glitch must not knock a module's export scan out of
   every later query of that worker) and is reported, because a silent
   missing module changes the candidate sets and made two runs of the
   same engine disagree. */
function makeReadSource(report) {
  const map = moduleMap();
  const cache = new Map();
  return function (p) {
    const base = String(p).replace(/^\/+/, '');
    if (cache.has(base)) return cache.get(base);
    const f = map.get(base);
    if (f) {
      try {
        const src = fs.readFileSync(f, 'utf8');
        cache.set(base, src);
        return src;
      } catch (e) {
        if (report) report.push(base + ': ' + (e.message || e));
        return null;
      }
    }
    cache.set(base, null);
    return null;
  };
}

function moduleFsList() {
  /* SORTED: readdir/walk order on the NFS mount varied between
     processes and the engine's candidate set turned out to depend on
     the module order -- the audit must be reproducible */
  return [...moduleMap().keys()].sort();
}

/* one engine query, the way both hosts drive it (completion_test.js) */
function makeChecker(enginePath, readErrors) {
  const PC = require(enginePath);
  const readSource = makeReadSource(readErrors);
  const fsList = moduleFsList();
  return function check(text, cursor) {
    const w = PC.wordAtCaret(text, cursor);
    const mods = PC.importableModules(text, fsList);
    const ctx = PC.completionContext(text, w.start, mods);
    return PC.candidatesFor(text, w.prefix, ctx, {
      mode: 'src', moduleNames: mods, readSource: readSource,
    });
  };
}

/* where does a token sit?  comment / string / code -- the deviation
   report is only triageable with this: a word in a comment was never
   going to be in the completion pool, a word in CODE that the engine
   cannot complete is the interesting kind */
function tokenContext(text, offset) {
  const lineStart = text.lastIndexOf('\n', offset) + 1;
  let lineEnd = text.indexOf('\n', offset);
  if (lineEnd < 0) lineEnd = text.length;
  const line = text.slice(lineStart, lineEnd);
  if (line.trim().startsWith('%')) return 'comment';
  const before = line.slice(0, offset - lineStart);
  let quotes = 0;
  for (const ch of before) if (ch === '"') quotes++;
  if (quotes % 2 === 1) return 'string';
  return 'code';
}

/* audit one file; returns {file, tokens, prefixes, vacuous, deviations} */
function auditFile(file, check) {
  const text = fs.readFileSync(file, 'utf8');
  const toks = scanTokens(text);
  let prefixes = 0, vacuous = 0;
  const deviations = [];
  for (const t of toks) {
    const W = t.word;
    const ctx = tokenContext(text, t.start);
    for (let k = 1; k < W.length; k++) {
      const dot = W.indexOf('.', k);
      const j = dot < 0 ? W.length : dot;
      /* the segment at the caret: after the last dot before it */
      const segStart = W.lastIndexOf('.', k - 1) + 1;
      const expected = W.slice(segStart, j);
      /* j == k: the prefix already completes the current dot-segment
         (the next char is a dot) -- nothing is left to insert and the
         engine by design never offers the already-typed exact word
         (candidatesFor's `w !== prefix`), so checking it would fail
         every time (the first run's X.length k=1 / expected=X class);
         counted, not checked.  !expected: a double-dot token, same. */
      if (j === k || !expected) { vacuous++; continue; }
      prefixes++;
      const trunc = text.slice(0, t.start) + W.slice(0, k) +
                    text.slice(t.start + W.length);
      let cands;
      try {
        cands = check(trunc, t.start + k);
      } catch (e) {
        deviations.push({ file: file, offset: t.start, token: W, k: k,
                          ctx: ctx, expected: expected,
                          error: String(e.message || e) });
        continue;
      }
      if (cands.indexOf(expected) < 0) {
        deviations.push({ file: file, offset: t.start, token: W, k: k,
                          ctx: ctx, expected: expected,
                          offered: cands.slice(0, 6), n: cands.length });
      }
    }
  }
  return { file: file, tokens: toks.length, prefixes: prefixes,
           vacuous: vacuous, deviations: deviations };
}

/* ---------------- worker mode: ONE file per process ----------------
 * The file is in argv on purpose: `top` and `ps` then show which file
 * each worker is checking.  Output is JSON lines on stdout: first the
 * counts, then one line per deviation. */
if (process.argv.includes('--worker')) {
  const file = process.argv[process.argv.indexOf('--worker') + 1];
  const ei = process.argv.indexOf('--engine');
  const eng = ei >= 0 ? process.argv[ei + 1] : 'webasm';
  let enginePath = ENGINE_FILES[eng];
  if (!enginePath || !fs.existsSync(enginePath)) enginePath = ENGINE_FILES.webasm;
  const readErrors = [];
  const check = makeChecker(enginePath, readErrors);
  const r = auditFile(file, check);
  process.stdout.write(JSON.stringify({
    counts: true, file: file, tokens: r.tokens, prefixes: r.prefixes,
    vacuous: r.vacuous, readErrors: readErrors,
  }) + '\n');
  for (const d of r.deviations) process.stdout.write(JSON.stringify(d) + '\n');
  /* let stdout FLUSH: process.exit on a pipe discards the buffered
     tail, which made whole deviation blocks vanish between runs; the
     fork ipc channel is the only handle keeping the loop alive, so
     disconnect and let node exit naturally (stdout is then the only
     handle; the main() call at the bottom is guarded off for a
     worker, so the module ends here) */
  if (process.connected) process.disconnect();
}

/* ---------------- main mode ---------------- */
function arg(name, dflt) {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : dflt;
}

async function main() {
  let engines = (arg('--engine', 'both')).split(',');
  if (engines.length === 1 && engines[0] === 'both') {
    engines = ['webasm', 'vscode'];
  }
  /* the HARD CEILINGS (2026-12-12): at most 64 worker processes, and
     the fleet's RAM budget never above 300 GB -- 256 MB budgeted per
     worker (node base + the engine pools + the memoized module
     sources + the audited file).  The fall-through fleet bug (a
     worker ran main() and forked its own fleet, exponentially) once
     pinned ~320 GB across 6700 orphaned node processes. */
  const MAX_JOBS = 64;
  const MAX_RAM = 300 * 1024 * 1024 * 1024;
  const PER_WORKER = 256 * 1024 * 1024;
  const ramJobs = Math.max(1,
    Math.floor(Math.min(os.totalmem(), MAX_RAM) / PER_WORKER));
  const asked = Number(arg('--jobs', os.cpus().length));
  const jobs = Math.max(1, Math.min(Number.isFinite(asked) ? asked
                                    : os.cpus().length, MAX_JOBS, ramJobs));
  const outDir = arg('--out', path.join(ROOT, 'scratch', 'completion-audit'));
  const only = arg('--only', null);
  const sample = Number(arg('--sample', 20));
  fs.mkdirSync(outDir, { recursive: true });

  let files = walk(path.join(ROOT, 'exs'), []).sort();
  if (only) files = files.filter((f) => new RegExp(only).test(f));
  const maxLines = Number(arg('--max-lines', 10000));
  const skipped = [];
  if (maxLines > 0) {
    files = files.filter((f) => {
      const n = fs.readFileSync(f, 'utf8').split('\n').length;
      if (n > maxLines) { skipped.push(f); return false; }
      return true;
    });
  }

  const summaryAll = {};
  for (const eng of engines) {
    let enginePath = ENGINE_FILES[eng];
    let warned = false;
    if (!enginePath || !fs.existsSync(enginePath)) {
      if (eng !== 'vscode') {
        console.error('no engine file for ' + eng);
        process.exit(1);
      }
      /* the extension's dev-mode fallback: the webasm copy */
      enginePath = ENGINE_FILES.webasm;
      warned = true;
    }
    const t0 = Date.now();
    const perFile = [];
    const queue = files.slice();
    let active = 0;
    await new Promise((resolve) => {
      const pump = () => {
        if (!queue.length && !active) return resolve();
        while (active < jobs && queue.length) {
          const file = queue.shift();
          active++;
          const child = cp.fork(__filename,
            ['--worker', file, '--engine', eng],
            { stdio: ['ignore', 'pipe', 'inherit', 'ipc'] });
          let buf = '';
          let rec = null;   /* this child's record: deviations must not
                               land in another child's record when the
                               counts lines interleave */
          child.stdout.on('data', (d) => {
            buf += d;
            let i;
            while ((i = buf.indexOf('\n')) >= 0) {
              const line = buf.slice(0, i);
              buf = buf.slice(i + 1);
              if (!line) continue;
              const m = JSON.parse(line);
              if (m.counts) {
                rec = { file: m.file, tokens: m.tokens,
                        prefixes: m.prefixes, vacuous: m.vacuous,
                        readErrors: m.readErrors || [], deviations: [] };
                perFile.push(rec);
              } else if (rec) {
                rec.deviations.push(m);
              }
            }
          });
          /* 'close', not 'exit': exit can fire before the child's
             stdout is flushed and the file's deviation tail would
             be lost (it made two runs of the same engine differ) */
          child.on('close', () => { active--; pump(); });
        }
      };
      pump();
    });

    const sum = { engine: eng, enginePath: enginePath,
                  vendorFallbackWarning: warned, jobs: jobs,
                  seconds: Math.round((Date.now() - t0) / 100) / 10,
                  files: files.length, skipped: skipped, tokens: 0, prefixes: 0,
                  vacuous: 0, deviations: 0, readErrors: [],
                  byContext: { code: 0, comment: 0, string: 0 },
                  perFile: {} };
    for (const r of perFile) {
      sum.tokens += r.tokens; sum.prefixes += r.prefixes;
      sum.vacuous += r.vacuous; sum.deviations += r.deviations.length;
      if (r.readErrors && r.readErrors.length) {
        sum.readErrors.push(...r.readErrors.map((e) => r.file + ': ' + e));
      }
      for (const d of r.deviations) sum.byContext[d.ctx]++;
      if (r.deviations.length) {
        sum.perFile[path.relative(ROOT, r.file)] = r.deviations.length;
      }
    }
    const lines = [];
    for (const r of perFile) {
      for (const d of r.deviations) {
        lines.push('[' + d.ctx + '] ' + path.relative(ROOT, d.file) + ':' +
          d.offset + ' ' + d.token + ' k=' + d.k +
          ' prefix=' + d.token.slice(0, d.k) +
          ' expected-segment=' + d.expected +
          (d.error ? ' ERROR=' + d.error
           : ' offered=' + JSON.stringify(d.offered) + ' n=' + d.n));
      }
    }
    fs.writeFileSync(path.join(outDir, eng + '.deviations.txt'),
                     lines.join('\n') + (lines.length ? '\n' : ''));
    fs.writeFileSync(path.join(outDir, eng + '.summary.json'),
                     JSON.stringify(sum, null, 2) + '\n');
    if (sum.readErrors.length) {
      console.log(eng + ': MODULE READ ERRORS: ' +
                  JSON.stringify(sum.readErrors.slice(0, 5)));
    }
    console.log(eng + ': files ' + sum.files + ' tokens ' + sum.tokens +
      ' prefixes ' + sum.prefixes + ' vacuous ' + sum.vacuous +
      ' deviations ' + sum.deviations + ' (code ' + sum.byContext.code +
      ', comment ' + sum.byContext.comment + ', string ' +
      sum.byContext.string + ') in ' + sum.seconds + ' s' +
      (warned ? '  (vendor/ missing: audited the webasm copy)' : ''));
    for (const l of lines.slice(0, sample)) console.log('   ' + l);
    summaryAll[eng] = sum;
  }
  fs.writeFileSync(path.join(outDir, 'compare.json'),
                   JSON.stringify(summaryAll, null, 2) + '\n');
  console.log('reports in ' + path.relative(ROOT, outDir));
}

/* only a top-level run (no --worker) may start main: a worker that
   reached this line forked its own fleet, each of those the same
   again -- an exponential process explosion that exhausted the
   machine (6700+ node orphans, ~320 GB RSS).  The worker branch above
   is the whole module for a worker. */
if (!process.argv.includes('--worker')) {
  main().catch((e) => {
    console.error('FAIL: completion audit:', e && e.stack ? e.stack : e);
    process.exit(1);
  });
}
