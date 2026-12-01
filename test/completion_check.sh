#!/bin/bash
# completion_check.sh -- tab completion in the interactive REPL.
#
# The REPL reads each command line through the raw-mode line editor
# (emu/getline.c, bp_getline); TAB completes the word at the cursor
# against the VM symbol table, and in an import context also against the
# module FILE names (.pi/.qi base names) in the current folder and the
# PICATPATH folders.  This check drives real ptys so the editor's raw
# mode is exercised:
#   run 1 (cwd = wherever):
#   1. "pri<TAB>"    -> no common progress (print*/println/printf/primes
#                       diverge at "pri") -> the match list is printed
#   2. "printl<TAB>" -> completed to "println"
#   3. "import plot<TAB>" -> completed to "plot2d" from the PICATPATH
#                       file names, WITHOUT importing it first
#   4. Home/End/ctrl-W/PageUp/PageDown key checks
#   run 2 (cwd = a scratch folder with a dummy module):
#   5. "import zz<TAB>" -> completed to "zzdemo_mod" from the CURRENT
#                       folder
# PASS/FAIL on stdout; exit 0 only on PASS.

SRC="$(cd "$(dirname "$0")/.." && pwd)"
PICAT="$SRC/emu/picat"
[ -x "$PICAT" ] || { echo "FAIL: $PICAT not built"; exit 1; }

CWD_DIR="$SRC/../scratch/completion_cwd"
rm -rf "$CWD_DIR"
mkdir -p "$CWD_DIR"
printf 'module zzdemo_mod.\n\nhello(1) => println("hi").\n' > "$CWD_DIR/zzdemo_mod.pi"

python3 - "$SRC/lib:$SRC/lib2" "$PICAT" "$CWD_DIR" <<'PYCHECK'
import fcntl, os, pty, select, struct, subprocess, sys, termios, time

libpath, picat, cwddir = sys.argv[1], sys.argv[2], sys.argv[3]

def read_avail(fd, timeout):
    r, _, _ = select.select([fd], [], [], timeout)
    if not r:
        return b""
    try:
        return os.read(fd, 65536)
    except OSError:
        return b""

def run_repl(cwd, actions, asserts, what):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
    env = dict(os.environ, PICATPATH=libpath, TERM="dumb")
    p = subprocess.Popen([picat], stdin=slave, stdout=slave, stderr=slave,
                         env=env, cwd=cwd, close_fds=True)
    os.close(slave)
    out = b""
    deadline = time.time() + 60
    while time.time() < deadline and b"Type 'help'" not in out:
        out += read_avail(master, 0.5)
    assert b"Type 'help'" in out, f"{what}: no REPL banner"

    def send(s):
        os.write(master, s.encode())

    def read_for(t):
        nonlocal out
        end = time.time() + t
        while time.time() < end:
            chunk = read_avail(master, 0.2)
            if chunk:
                out += chunk
                end = time.time() + 0.3

    try:
        for s in actions:
            if s.startswith("R"):
                read_for(float(s[1:]))
            else:
                send(s)
    finally:
        try:
            send("halt.\n")
            read_for(1.0)
            p.wait(timeout=15)
        except Exception:
            p.kill()
    text = out.decode("utf-8", "replace")
    for name, cond in asserts:
        assert cond(text), f"{what}: {name}"
    return text

# ---- run 1: the main flow (cwd = the repo root) ----
run_repl(
    None,
    [
        "\025pri\t", "R3.0",       # ambiguous: lists the matches
        "\025printl\t", "R3.0",    # inserts the common prefix "println"
        "\025import plot2\t", "\033[H", "R1.5",  # module completion from the PICATPATH files; Home forces the full-line redraw
        "\025cp.so\t", "R2.0",     # qualified completion: cp's own names -> "cp.solve"
        "\025sat.so\t", "R2.0",    # -> "sat.solve" (sat's own set)
        "\025cp::so\t", "R2.0",    # the :: form -> "cp::solve"
        "\025sor\t", "R2.0", "\t", "R2.0",  # two tabs: the listing, "sort" not repeated
        "\025cp.\t", "R2.0",       # the listing shows bare names, not cp.acyclic
        "\025X = 123\033\17755.\n", "R2.0",  # alt-backspace deletes the word: X = 55
        "\025X = 9\025", "R2.0", "\037", "R2.0", ".\n", "R2.0",  # ^U then undo restores: X = 9 again
        "\0251+2\037X = 7.\n", "R2.0",      # undo removes the whole typed run: X = 7
        "\025abc", "\033[H", "X", "R1.5",        # Home: line "Xabc"
        "\025hello world", "\027", "\033[H", "X", "R1.5",  # ctrl-W: "Xhello "
        "\025ab", "\033[H", "c", "\033[F", "d", "\033[H", "e", "R1.5",  # End: "ecabd"
        "\025hello world", "\033[H", "\033[1;3C", "X", "\014", "R1.5",  # alt-right: "hello Xworld" (ctrl-L forces the full-line redraw)
        "\025ab cd", "\033[F", "\033[1;3D", "X", "\014", "R1.5",         # alt-left: "ab Xcd"
        "\025import plot2d.\n", "R1.5",
        "\025X = 5.\n", "R1.5",
        "\025\033[5~", "R1.5",     # PageUp: the oldest entry "import plot2d."
        "\025\033[6~", "R1.5",     # PageDown: the newest (the empty line)
        "\025\033[A", "R1.5",      # up-arrow: the newest entry "X = 5."
    ],
    [
        ("println not completed", lambda t: "println" in t),
        ("printf not in the TAB listing", lambda t: "printf" in t),
        ("plot2d module not completed from the files",
         lambda t: t.count("import plot2d") >= 2),
        ("qualified cp completion did not complete to cp.solve",
         lambda t: "cp.solve" in t.replace("\r", "").replace("\x07", "")),
        ("qualified sat completion did not complete to sat.solve",
         lambda t: "sat.solve" in t.replace("\r", "").replace("\x07", "")),
        ("the :: completion form did not complete to cp::solve",
         lambda t: "cp::solve" in t.replace("\r", "").replace("\x07", "")),
        ("the listing repeated the word on the line (sortsort)",
         lambda t: "sortsort" not in t.replace("\r", "").replace("\x07", "")),
        ("the sort listing missing or not below the line",
         lambda t: "\nsort_down  sort_down_remove_dups" in t.replace("\r", "").replace("\x07", "")),
        ("the qualified listing kept the module prefix (cp.acyclic)",
         lambda t: "cp.acyclic" not in t.replace("\r", "").replace("\x07", "")),
        ("the qualified listing not bare or not below the line",
         lambda t: "\nacyclic  acyclic_d" in t.replace("\r", "").replace("\x07", "")),
        ("alt-backspace did not delete the word before the cursor",
         lambda t: "X = 55" in t.replace("\r", "").replace("\x07", "")),
        ("undo after ctrl-U did not restore the line",
         lambda t: t.count("X = 9") >= 2),
        ("undo did not remove the whole typed run",
         lambda t: "X = 7" in t.replace("\r", "").replace("\x07", "")),
        ("Home key did not move the cursor", lambda t: "Xabc" in t),
        ("ctrl-W did not kill the word", lambda t: "Xhello" in t),
        ("End key did not move the cursor", lambda t: "ecabd" in t),
        ("alt-right did not move one word", lambda t: "hello Xworld" in t),
        ("alt-left did not move one word", lambda t: "ab Xcd" in t),
        ("PageUp did not recall the oldest entry",
         lambda t: "Picat> X = 55." in t.replace("\r", "").replace("\x07", "")),
        ("PageDown/up-arrow did not land at the newest entry",
         lambda t: t.count("X = 5.") >= 2),
    ],
    "run1")

# ---- run 2: the CURRENT folder completion (cwd = the scratch folder) ----
run_repl(
    cwddir,
    [
        "\025import zz\t", "\033[H", "R1.5",  # "zzdemo_mod" from the current folder; Home forces the full-line redraw
        "halt.\n",
    ],
    [
        ("zzdemo_mod not completed from the current folder",
         lambda t: "Picat> import zzdemo_mod" in t.replace("\r", "").replace("\x07", "")),
    ],
    "run2")

# ---- run 3: the name? help (cwd = the repo root) ----
# a line ending with '?' + enter shows the help of its last word below the
# line, the line STAYS in the editor (like the completion listing), and is
# never sent to the compiler
run_repl(
    None,
    [
        "\025plot?\n", "R3.0",       # help for plot from the sources; the line stays
        "\025?\n", "R2.0",           # bare ?: the hint, line stays
        "\025X = plot?\n", "R2.0",   # the last word is plot
        "\025cp.solve?\n", "R3.0",   # qualified help: from cp.pi only
        "\025sat.solve?\n", "R3.0",  # from sat.pi only
        "\025cp::solve?\n", "R3.0",  # the :: form
        "\025X = 1.\n", "R1.5",      # editing proceeds: a normal command compiles
    ],
    [
        ("no help shown for plot", lambda t: "=== plot ===" in t),
        ("the help line did not stay in the editor",
         lambda t: t.replace("\r", "").replace("\x07", "").count("Picat> plot?") >= 2),
        ("no hint for the bare ?", lambda t: "no name before ?" in t),
        ("the bare ? line did not stay",
         lambda t: t.replace("\r", "").replace("\x07", "").count("Picat> ?") >= 1),
        ("no help for the last word", lambda t: t.count("=== plot ===") >= 2),
        ("no qualified help for cp.solve", lambda t: "=== cp.solve ===" in t),
        ("no qualified help for sat.solve", lambda t: "=== sat.solve ===" in t),
        ("no qualified help for the :: form", lambda t: "=== cp::solve ===" in t),
        ("editing did not proceed after the help", lambda t: "X = 1" in t),
        ("the help line reached the compiler", lambda t: "***" not in t),
    ],
    "run3")

print("completion: TAB listing, name insert, module completion (PICATPATH + current folder), qualified names (cp.solve, sat.solve, cp::solve), Home/End, ctrl-W, alt-left/right, PageUp/PageDown, alt-backspace, undo (ctrl-shift--), name? help (incl. qualified) all ok")
PYCHECK
if [ $? -ne 0 ]; then echo "FAIL: completion"; exit 1; fi
echo "PASS: completion (the REPL TAB completes loaded preds/functions, lists on ambiguity, completes module names from the PICATPATH and current-folder files after import, Home/End/ctrl-W/PageUp keys)"
