/* watches.js -- the watch-helper text surgery, pure (no VS Code
   imports): both the extension command and the unit tests drive it.

   A watch is a debug println inserted after the current line, instead
   of a manually written debug println.  The inserted line is tagged
   with a trailing "% @watch" comment so toggleWatches can find it.

   The comma rules of a Picat clause body (goals separated by commas,
   free line breaks):
   - the current line ending with "," : the watch goes on the next line
     ending with "," (more goals follow);
   - the current line ending with "." (the last goal): the period moves
     down -- the current line gets "," and the watch ends with ".";
     known limitation: if the last goal fails, a watch placed after it
     never runs, so add the watch on an earlier goal;
   - anything else (a comment line, a clause head, a stray line) is
     refused.

   toggleWatches comments/uncomments every tagged line, with comma
   repair: a watch ending with "." is the clause's last goal, so
   commenting it must turn the previous goal's "," into "." (a
   commented println after a trailing comma would leave an invalid
   trailing comma), and uncommenting must restore it.  The repair
   skips other watch lines, which may be commented out themselves. */
'use strict';

const TAG = '% @watch';

function isWatchLine(line) {
  return line.indexOf(TAG) >= 0;
}

/* the text of one inserted watch line; lastGoal decides , or . */
function watchText(term, lastGoal, indent) {
  return (indent || '') + 'println(' + term + ')' +
    (lastGoal ? '.' : ',') + ' ' + TAG;
}

/* add one watch: lines is the array of document lines, idx the line
   the caret is on, term the selected term text (already flattened).
   Returns { lines, watchIdx } or { error }. */
function addWatch(lines, idx, term) {
  if (!term) return { error: 'select a term or place the caret on a variable' };
  const cur = lines[idx].replace(/\s+$/, '');
  if (/^\s*%/.test(cur)) return { error: 'cannot add a watch on a comment line' };
  let lastGoal, repaired;
  if (/\.(\s*)$/.test(cur)) {
    lastGoal = true;
    repaired = cur.replace(/\.(\s*)$/, ',');
  } else if (/,\s*$/.test(cur)) {
    lastGoal = false;
    repaired = cur;
  } else {
    return { error: 'the caret must be on a goal line (ending with , or .)' };
  }
  const indent = (lines[idx].match(/^\s*/) || [''])[0];
  const out = lines.slice();
  out[idx] = repaired;
  out.splice(idx + 1, 0, watchText(term, lastGoal, indent));
  return { lines: out, watchIdx: idx + 1 };
}

/* the previous goal line: upward from i, skipping blank lines and
   watch lines (which may be commented out themselves) */
function prevGoalLine(lines, i) {
  for (let j = i - 1; j >= 0; j--) {
    const t = lines[j].trim();
    if (!t) continue;
    if (isWatchLine(lines[j])) continue;
    return j;
  }
  return -1;
}

/* toggle every tagged line in the file.  Returns { lines, n } (n =
   the number of tagged lines found) or { error }. */
function toggleWatches(lines) {
  const out = lines.slice();
  let n = 0;
  for (let i = 0; i < out.length; i++) {
    if (!isWatchLine(out[i])) continue;
    n++;
    const trimmed = out[i].trim();
    const indent = (out[i].match(/^\s*/) || [''])[0];
    /* strip only the tag (a commented line starts with a comment, so a
       greedy trailing-comment strip would eat the whole line) */
    const contentEndsWithDot = /\.(\s*)$/.test(
      out[i].replace(/\s*% @watch\s*$/, ''));
    if (/^%/.test(trimmed)) {
      /* commented: uncomment; the watch's goals return, so the
         previous goal must get its "," back */
      out[i] = out[i].replace(/^(\s*)%\s?/, '$1');
      if (contentEndsWithDot) {
        const j = prevGoalLine(out, i);
        if (j >= 0 && /\.\s*$/.test(out[j])) {
          out[j] = out[j].replace(/\.\s*$/, ',');
        }
      }
    } else {
      /* live: comment; the watch's goals vanish, so the previous
         goal becomes the last one */
      out[i] = indent + '% ' + trimmed;
      if (contentEndsWithDot) {
        const j = prevGoalLine(out, i);
        if (j >= 0 && /,\s*$/.test(out[j])) {
          out[j] = out[j].replace(/,\s*$/, '.');
        }
      }
    }
  }
  return { lines: out, n: n };
}

module.exports = { TAG, isWatchLine, watchText, addWatch, toggleWatches };
