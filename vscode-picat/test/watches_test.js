/* Unit tests for the watch-helper text surgery (src/watches.js) --
   the comma rules of a Picat clause body. */
'use strict';
const path = require('path');
const W = require(path.join(__dirname, '..', 'src', 'watches.js'));

let fails = 0;
function check(name, cond, extra) {
  if (cond) { console.log('  ok: ' + name); }
  else {
    console.log('  FAIL: ' + name + (extra ? ' ' + extra : ''));
    fails++;
  }
}

function join(lines) { return lines.join('\n'); }

const BODY = [
  'main =>',
  '  X = 3,',
  '  Y = X + 1,',
  '  Z = Y * 2.'
];

console.log('addWatch:');
let r = W.addWatch(BODY.slice(), 2, 'Y');
check('a watch after a ,-line ends with , and the tag',
      r.lines && r.lines[3] === '  println(Y), ' + W.TAG, join(r.lines || []));
check('the following goal is untouched',
      r.lines && r.lines[4] === '  Z = Y * 2.');

r = W.addWatch(BODY.slice(), 3, 'Z');
check('a watch after the last goal moves the period down',
      r.lines && r.lines[3] === '  Z = Y * 2,' &&
      r.lines[4] === '  println(Z). ' + W.TAG,
      join(r.lines || []));

r = W.addWatch(BODY.slice(), 0, 'X');
check('a clause-head line is refused',
      !!r.error, r.error);

r = W.addWatch(['% a comment line', '  X = 3.'].slice(), 0, 'X');
check('a comment line is refused', !!r.error, r.error);

r = W.addWatch(BODY.slice(), 2, '');
check('an empty term is refused', !!r.error, r.error);

console.log('toggleWatches:');
const WITH_WATCH = [
  'main =>',
  '  X = 3,',
  '  Y = X + 1,',
  '  println(Y), ' + W.TAG,
  '  Z = Y * 2.'
];
r = W.toggleWatches(WITH_WATCH);
check('a ,-watch is commented with no comma repair',
      r.n === 1 && r.lines[3] === '  % println(Y), ' + W.TAG,
      join(r.lines));
check('the goal chain stays valid around it',
      r.lines[2].endsWith(',') && r.lines[4].trim() === 'Z = Y * 2.');

const WITH_LAST_WATCH = [
  'main =>',
  '  X = 3,',
  '  Z = Y * 2,',
  '  println(Z).' 
];
WITH_LAST_WATCH[3] = '  println(Z). ' + W.TAG;
r = W.toggleWatches(WITH_LAST_WATCH);
check('a .-watch is commented and the previous goal gets the period',
      r.lines[2].trim() === 'Z = Y * 2.' &&
      r.lines[3].trim() === '% println(Z). ' + W.TAG,
      join(r.lines));

r = W.toggleWatches(r.lines);
check('uncommenting restores the previous goal\'s comma',
      r.lines[2].trim() === 'Z = Y * 2,' &&
      r.lines[3].trim() === 'println(Z). ' + W.TAG,
      join(r.lines));

const TWO_WATCHES = [
  'main =>',
  '  X = 3,',
  '  println(X), ' + W.TAG,
  '  Z = Y * 2,',
  '  println(Z). ' + W.TAG
];
r = W.toggleWatches(TWO_WATCHES);
check('both watches commented; the last-goal repair skips watch lines',
      r.lines[1].trim() === 'X = 3,' &&
      r.lines[2].trim() === '% println(X), ' + W.TAG &&
      r.lines[3].trim() === 'Z = Y * 2.' &&
      r.lines[4].trim() === '% println(Z). ' + W.TAG,
      join(r.lines));
r = W.toggleWatches(r.lines);
check('the two-watch round trip returns to the live state',
      r.lines[1].trim() === 'X = 3,' &&
      r.lines[2].trim() === 'println(X), ' + W.TAG &&
      r.lines[3].trim() === 'Z = Y * 2,' &&
      r.lines[4].trim() === 'println(Z). ' + W.TAG,
      join(r.lines));

check('a file with no watches reports 0',
      W.toggleWatches(BODY.slice()).n === 0);

if (fails) {
  console.log('FAIL: watches test (' + fails + ' failed)');
  process.exit(1);
}
console.log('PASS: watches test');
