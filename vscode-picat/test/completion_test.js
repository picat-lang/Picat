/* Unit tests for the shared completion engine
   (webasm/browser/completion.js) -- the same contexts the webasm
   page's test_page.py exercises, in plain node. */
'use strict';
const path = require('path');
const PC = require(path.join(__dirname, '..', '..', 'webasm',
                             'browser', 'completion.js'));

let fails = 0;
function check(name, cond, extra) {
  if (cond) { console.log('  ok: ' + name); }
  else {
    console.log('  FAIL: ' + name + (extra ? ' ' + extra : ''));
    fails++;
  }
}

/* one completion step, the way both hosts drive the engine */
function complete(text, opts) {
  opts = opts || {};
  const pos = opts.pos || text.length;
  const w = PC.wordAtCaret(text, pos);
  const mods = PC.importableModules(text, opts.fs || []);
  const ctx = PC.completionContext(text, w.start, mods);
  return PC.candidatesFor(text, w.prefix, ctx, {
    mode: 'src', moduleNames: mods, readSource: opts.readSource
  });
}

console.log('plain:');
let c = complete('main => pri');
check('a plain word draws from the pool (print/printf/println)',
      c[0] === 'print' && c.indexOf('printf') > 0 && c.indexOf('println') > 0,
      JSON.stringify(c.slice(0, 4)));
/* the pool holds only names that are in scope without an import (the
   Picat docs: basic, math, io, sys are imported by default) -- a
   buffer that does not import cp/sat/util must not see their names */
c = complete('main => lab');
check('a plain word never offers an unimported cp name (labeling)',
      c.indexOf('labeling') < 0, JSON.stringify(c));
c = complete('main => sol');
check('a plain word never offers an unimported cp name (solve)',
      c.indexOf('solve') < 0, JSON.stringify(c));
c = complete('main => spl');
check('a plain word never offers an unimported util name (split)',
      c.indexOf('split') < 0, JSON.stringify(c));
c = complete('import cp.\nmain => sol');
check('an explicit import brings the cp names in (solve)',
      c.indexOf('solve') >= 0, JSON.stringify(c));
c = complete('import util.\nmain => spl');
check('an explicit import brings the util names in (split)',
      c.indexOf('split') >= 0, JSON.stringify(c));

console.log('import:');
c = complete('import c', { fs: ['common_constr.pi', 'jsonx.pi'] });
check('import completes from the importable modules',
      c[0] === 'common_constr', JSON.stringify(c.slice(0, 3)));
c = complete('import aspic_r', { fs: ['aspic_runtime_template.pi'] });
check('aspic_runtime is in the import list',
      c.indexOf('aspic_runtime') >= 0, JSON.stringify(c));
check('aspic_runtime_template is filtered out',
      c.indexOf('aspic_runtime_template') < 0, JSON.stringify(c));

console.log('qualified:');
c = complete('import cp.\nmain => cp.s');
check("cp.s completes only from cp's exports",
      c[0] === 'scc', JSON.stringify(c.slice(0, 3)));
c = complete('main => sat.re');
check('sat.re offers the C-level reset_store without a sat.pi at hand',
      c.indexOf('reset_store') >= 0, JSON.stringify(c));

console.log('bridge:');
c = complete('main => bp.c_wa');
check('bp.c_wa offers the FFI bridge cpred c_wall_ms',
      c.indexOf('c_wall_ms') >= 0, JSON.stringify(c));
c = complete('main => bp.pvm_s');
check('bp.pvm_s offers pvm_solution from the bridge list',
      c.indexOf('pvm_solution') >= 0, JSON.stringify(c));
c = complete('main => X.pi_fa');
check('an object left side still completes from the method pool only',
      c.length === 0, JSON.stringify(c));
c = complete('main => "abc".le');
check('a string object still completes from the dot-callable pool',
      c.indexOf('len') >= 0 && c.indexOf('length') >= 0,
      JSON.stringify(c));

console.log('graphics:');
c = complete('import graphics.\nmain => re', { fs: ['graphics.pi'] });
check('a graphics import offers rect',
      c.indexOf('rect') >= 0, JSON.stringify(c.slice(0, 5)));
c = complete('import graphics.\nmain => d', { fs: ['graphics.pi'] });
check('a graphics import offers the shape verbs (disc) and draw/dump',
      c.indexOf('disc') >= 0 && c.indexOf('draw') >= 0 &&
      c.indexOf('dump') >= 0, JSON.stringify(c));
c = complete('import graphics.\nmain => ex', { fs: ['graphics.pi'] });
check('a graphics import offers examination and examine2d',
      c[0] === 'examination' && c.indexOf('examine2d') > 0,
      JSON.stringify(c));
c = complete('import graphics.\nmain => graphics.r',
             { fs: ['graphics.pi'] });
check('graphics.r completes only from graphics exports',
      c[0] === 'rect', JSON.stringify(c.slice(0, 4)));
c = complete('import g', { fs: ['graphics.pi'] });
check('import g completes graphics when the host offers it',
      c[0] === 'graphics', JSON.stringify(c));
c = complete('import g', { fs: [] });
check('import g never completes graphics when the host has no file',
      c.indexOf('graphics') < 0, JSON.stringify(c));
/* a buffer may say "import graphics." where graphics.pi does not
   exist (the webasm build ships no graphics) -- the plain pool must
   not offer its exports there, while a host that has the file does */
c = complete('import graphics.\nmain => rec', { fs: [] });
check('an unavailable import contributes no exports',
      c.indexOf('rect') < 0, JSON.stringify(c));
c = complete('import graphics.\nmain => rec', { fs: ['graphics.pi'] });
check('an available import contributes its exports',
      c.indexOf('rect') >= 0, JSON.stringify(c.slice(0, 5)));

console.log('method:');
c = complete('main => "abc".le');
check('a string object completes from the dot-callable pool',
      c[0] === 'len', JSON.stringify(c.slice(0, 3)));
c = complete('main => A.ma');
check('a variable object completes from the dot-callable pool',
      c[0] === 'map', JSON.stringify(c.slice(0, 3)));
c = complete('main => "abc".split(",").le');
check("a chain's last segment completes from the pool",
      c[0] === 'len', JSON.stringify(c.slice(0, 3)));

console.log('source scan:');
c = complete('import jsonx.\nmain => jsonx.j', {
  fs: ['jsonx.pi'],
  readSource: function (p) {
    return p === '/jsonx.pi'
      ? 'json_emit(X) = Y.\njson_parse(S) = T.\n' : null;
  }
});
check("a FS module's exports come from its own source scan",
      c[0] === 'json_emit', JSON.stringify(c.slice(0, 3)));

console.log('input view:');
c = PC.candidatesFor('zzalpha\nzzal', 'zzal', { kind: 'plain' },
                     { mode: 'input' });
check('the input view completes from the buffer words',
      c[0] === 'zzalpha', JSON.stringify(c));

console.log('mid-word caret:');
let w = PC.wordAtCaret('main => nearray', 10);
check('a mid-word caret keeps the prefix before it',
      w.prefix === 'ne' && w.start === 8, JSON.stringify(w));
check('the word extends past the caret (end)',
      w.end === 15, JSON.stringify(w));

if (fails) {
  console.log('FAIL: completion test (' + fails + ' failed)');
  process.exit(1);
}
console.log('PASS: completion test');
