# The check mode: `picat -c`

The native build of the `experimental` branch accepts a `-c` flag:

```sh
picat -c FILE.pi
```

This **compiles and lints the file** — reporting compiler errors as
usual plus a static lint — without ever running the program.

## What the lint reports

The lint is implemented in <a href="../emu/err_hook.c" target="_blank" rel="noopener noreferrer">emu/err_hook.c</a> (compiled with the binary)
and runs at exit after the compile. It reports:

- **compiler errors** — as usual, with the exit code nonzero;
- **unbalanced brackets** — `(`/`[ mismatches in the source (comments
  and strings skipped);
- **keyword typos** — tokens that are close to a Picat keyword but not
  one (e.g. `doo` for `do`, `fi` for `if`), flagged by Levenshtein
  distance;
- **misspelled or duplicated clause groups** — a clause group whose
  name is a near-miss of a defined predicate, or defined twice;
- **singleton variables** — a variable that occurs only once in a
  clause (a likely typo: `Xy` used once where `X` was meant), with the
  line number;
- **suspicious unbound variables** — variables that stay unbound along
  a rule's success path where a bound value is expected.

Each finding is printed as `*** lint: line N: ...`. The exit code is
what matters for tooling (verified on this build):

- **0** = the compile succeeded, including files whose lint findings
  are warnings only (e.g. harmless singletons);
- **nonzero** = the compile failed (syntax/semantic errors).

So `-c` rejects broken files and accepts files with warning-level
findings; the warnings still appear on stderr for inspection.

## Semantics

- The file is **compiled but not run** — no `main`, no side effects.
- Compiled artifacts (the `.qi` bytecode next to the file) are written
  as usual, so a later plain run is fast.
- The exit code makes the flag usable in editors, scripts and CI as a
  syntax/style check.

## In editors and CI

```sh
picat -c src/mylib.pi          # exit 0 or nonzero
```

A save-hook or CI step can run it on every changed `.pi` file; the
`*** lint:` lines map to a diagnostics panel. The lint also runs (as
warnings only, never failing) on every normal compile — a plain
`picat prog.pi` prints the same singleton warnings to stderr.

## Related tools

- <a href="../lsp/picat_syntax_check.py" target="_blank" rel="noopener noreferrer">lsp/picat_syntax_check.py</a> (see
  <a href="syntax_checker.md" target="_blank" rel="noopener noreferrer">syntax_checker.md</a>) — the standalone,
  position-accurate *lexical* checker; no Picat binary needed. The
  lint and the lexical checker overlap on brackets/keywords
  deliberately: the lint sees the full language, the lexical checker
  points at exact line:column.
- The lint's did-you-mean suggestions: at runtime, an undefined
  procedure prints the nearest defined predicate by Levenshtein
  distance (also <a href="../emu/err_hook.c" target="_blank" rel="noopener noreferrer">emu/err_hook.c</a>).
- `PICAT_NO_ERRHOOK=1` skips the stderr-capture and the exit lint
  entirely (for embedding the interpreter where stderr must stay
  live).
