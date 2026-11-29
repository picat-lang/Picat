# The Picat syntax checker — <a href="../lsp/picat_syntax_check.py" target="_blank" rel="noopener noreferrer">lsp/picat_syntax_check.py</a>

`main`'s Picat parser reports many source problems as a bare `error`
with no position. The `experimental` branch adds a standalone syntax
checker, <a href="../lsp/picat_syntax_check.py" target="_blank" rel="noopener noreferrer">lsp/picat_syntax_check.py</a>, that scans Picat source following
the lexical rules of the Picat reference implementation and reports
**line/column-accurate diagnostics** for the problems editors and
tools care about — useful for LSP integration, CI, and pre-commit
checks.

## Usage

```sh
python3 lsp/picat_syntax_check.py FILE.pi [MORE ...]
```

- exit code 0 = no diagnostics; nonzero = diagnostics found;
- each diagnostic is printed as `file:line:col: message`.

## What it reports

The scanner follows the lexical rules of the Picat 3.9 reference: `%`
to-end-of-line and `/* ... */` block comments, possibly multi-line
`"..."` strings, `'quoted'` atoms with backslash escapes, and
`( ) [ ] { }` as the four delimiters. Diagnostics:

- **unbalanced `( ) [ ] { }`** — a closer with no opener open (the
  message names the still-open delimiter), or an opener never closed;
- **unterminated string literal / quoted atom / block comment**;
- **a string literal that spans more than one line** — because Picat
  "allows" multi-line strings, a missing closing quote usually shows
  up as a silent multi-line string that swallows the rest of the file;
  the diagnostic points at the string's *start*, i.e. at the real
  cause rather than the last stray quote;
- **a clause header that uses `->` where `=>` is meant** (when the
  construct right before looks like the end of the previous rule);
- **a stray `,` or `;` right before the clause-ending `.`**;
- **`end` with no matching block; an `if`/`foreach`/`while` block that
  never gets its `end`; `else`/`elseif` with no `if`** (a do-while
  block ends with `while (Cond)` and needs no `end`);
- **`writef`/`printf`/`to_fstring` argument-count mismatches** — the
  number of argument-taking format specifiers (`%c %d %e %E %f %g %G
  %i %o %s %u %w %x %X`; `%%` and `%n` take none; flags/width/
  `.precision` are honoured) vs the number of arguments after the
  format — normally a runtime format error, caught here early. Only
  checked when the first argument is a string literal.

## Example

On a file with a missing `]`:

```sh
$ python3 lsp/picat_syntax_check.py broken.pi
broken.pi:7:5: unbalanced delimiters: ']' opened at 7:5 never closed
```

The same file under `picat` itself would report a bare `*** SYNTAX
ERROR *** (n) wrong rule.` somewhere far below the real cause.

## Editor integration

The script is a plain stdin-argument filter with a stable exit code,
so it slots into an editor's checker hook: run it on the buffer's file,
map the nonzero exit to a diagnostics panel, and click-to-position from
`line:col`.

## Self-test

```sh
python3 lsp/run_mutation_tests.py
```

generates mutations (delete a bracket, unbalance a string, swap `->`
for `=>`, ...) over Picat sources and verifies the checker reports each
one at the right position.

## Note: this checker vs `picat -c`

Two different tools:

- <a href="../lsp/picat_syntax_check.py" target="_blank" rel="noopener noreferrer">lsp/picat_syntax_check.py</a> — a *lexical* scanner, no Picat binary
  needed, position-accurate syntax diagnostics;
- `picat -c` (see <a href="check_mode.md" target="_blank" rel="noopener noreferrer">check_mode.md</a>) — the *real*
  compiler plus a static lint: compiler errors, unbalanced brackets,
  keyword typos, misspelled or duplicated clause groups, singletons,
  suspicious unbound variables. Slower (compiles the file), but it
  sees the full language, not just the token stream.

They complement each other; the lint's bracket/keyword checks and this
checker's lexical checks overlap deliberately.
