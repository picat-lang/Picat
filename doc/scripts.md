# Executable Picat scripts — <a href="../tools/picat-run" target="_blank" rel="noopener noreferrer">tools/picat-run</a>

The `experimental` branch adds a small POSIX shell wrapper,
<a href="../tools/picat-run" target="_blank" rel="noopener noreferrer">tools/picat-run</a>, that starts a Picat program like a Python or shell
script:

```
./prog arg1 arg2
```

with a first line such as

```
#!/usr/bin/env picat-run
```

and without any change to Picat's parser.

**The detailed guide is the tool's document:**
<a href="../tools/picat-run.md" target="_blank" rel="noopener noreferrer">tools/picat-run.md</a> — why `#!/usr/bin/env
picat` does not work, how the wrapper works, installation, tests, and
what it does not do. This page is the summary.

## Why the wrapper is needed

Two independent obstacles, both verified with the release binary:

1. **The parser rejects the `#!` line** — it reads `#!` as the start of
   an operator such as `#!=` (<a href="../emu/token.c" target="_blank" rel="noopener noreferrer">emu/token.c</a>); unlike `%`, a `#!` line
   is not a comment.
2. **Picat only loads files named `*.pi`** — an extensionless script,
   `/dev/stdin`, or a process substitution all fail with
   `existence_error`, so `env` cannot hand picat the script and a
   filter cannot pipe cleaned-up text into it.

## How it works

`picat-run script [args...]`:

1. copies the script into a fresh `mktemp -d` directory as
   `<basename without .pi>.pi` (the extension rule met), with line 1
   turned into a comment;
2. prepends the script's original directory to `PICATPATH` (so the
   script's own modules are found);
3. runs `${PICAT:-picat}` on the copy with all arguments forwarded.

The temp directory is removed at exit; the interpreter sees an
ordinary `.pi` file.

## Install and test

```sh
cp tools/picat-run /usr/local/bin/        # or another PATH directory
sh tools/test_picat_run.sh                # the wrapper's test suite
```

<a href="../tools/test_picat_run.sh" target="_blank" rel="noopener noreferrer">tools/test_picat_run.sh</a> covers the `#!` handling, the argument
forwarding, the `PICATPATH` setup, and the failure cases.
