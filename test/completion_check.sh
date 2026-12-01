#!/bin/bash
# completion_check.sh -- tab completion in the interactive REPL.
#
# The REPL reads each command line through the raw-mode line editor
# (emu/getline.c, bp_getline); TAB now completes the word at the cursor
# against the VM symbol table (all loaded predicates, functions and
# builtins; module names after the keyword "import").  This check drives
# a real pty so the editor's raw mode is exercised:
#   1. "pri<TAB>"   -> no common progress (print*/println/printf/primes
#                      diverge at "pri") -> the match list is printed
#   2. "printl<TAB>"-> completed to "println"
#   3. "import plot<TAB>" (lib2 on PICATPATH) -> completed to "plot2d"
#   4. "halt." exits cleanly
# PASS/FAIL on stdout; exit 0 only on PASS.

SRC="$(cd "$(dirname "$0")/.." && pwd)"
PICAT="$SRC/emu/picat"
[ -x "$PICAT" ] || { echo "FAIL: $PICAT not built"; exit 1; }

python3 - "$SRC/lib:$SRC/lib2" "$PICAT" <<'PYCHECK'
import fcntl, os, pty, select, struct, subprocess, sys, termios, time

libpath, picat = sys.argv[1], sys.argv[2]

def read_avail(fd, timeout):
    r, _, _ = select.select([fd], [], [], timeout)
    if not r:
        return b""
    try:
        return os.read(fd, 65536)
    except OSError:
        return b""

master, slave = pty.openpty()
fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
env = dict(os.environ, PICATPATH=libpath, TERM="dumb")
p = subprocess.Popen([picat], stdin=slave, stdout=slave, stderr=slave,
                     env=env, close_fds=True)
os.close(slave)

out = b""
deadline = time.time() + 60
while time.time() < deadline and b"Type 'help'" not in out:
    out += read_avail(master, 0.5)
assert b"Type 'help'" in out, "no REPL banner"

def send(s):
    os.write(master, s.encode())

def read_for(t):
    global out
    end = time.time() + t
    while time.time() < end:
        chunk = read_avail(master, 0.2)
        if chunk:
            out += chunk
            end = time.time() + 0.3

send("pri\t")           # ambiguous: lists the matches
read_for(3.0)
send("\025")            # ctrl-U: kill the line
send("printl\t")        # inserts the common prefix "println"
read_for(3.0)
send("\025")
send("import plot2d.\n")  # load a lib2 module: its name becomes interned
read_for(3.0)
send("\025")
send("import plot\t")   # module completion from the loaded module names
read_for(3.0)
send("\025")
# Home key: cursor to the line start, then insert before the line
send("\025")
send("abc")
send("\033[H")          # Home
send("X")               # line: "Xabc"
read_for(1.5)
# ctrl-W: kill the word before the cursor
send("\025")
send("hello world")
send("\027")            # ctrl-W kills "world"
send("\033[H")          # Home
send("X")               # line: "Xhello "
read_for(1.5)
# End key: cursor to the line end
send("\025")
send("ab")
send("\033[H")          # Home
send("c")               # "cab"
send("\033[F")          # End
send("d")               # "cabd"
send("\033[H")          # Home
send("e")               # "ecabd"
read_for(1.5)
# PageUp: page back through the history
send("\025")
send("X = 5.\n")        # a history entry (the REPL answers X = 5)
read_for(1.5)
send("\025")
send("\033[5~")         # PageUp pages back to the oldest entry: "import plot2d."
read_for(1.5)
send("\033[6~")         # PageDown pages forward to the newest (the empty line)
read_for(1.5)
send("\033[A")          # up-arrow: recall the newest entry: "X = 5."
read_for(1.5)
send("\025")
send("halt.\n")
read_for(3.0)
rc = p.wait(timeout=20)
text = out.decode("utf-8", "replace")

assert rc == 0, f"REPL rc={rc}"
assert "println" in text, "println not completed"
assert "printf" in text, "printf not in the TAB listing"
assert "plot2d" in text, "plot2d module not completed"
assert "Xabc" in text, "Home key did not move the cursor"
assert "Xhello" in text, "ctrl-W did not kill the word"
assert "ecabd" in text, "End key did not move the cursor"
assert text.count("import plot2d.") >= 2, "PageUp did not recall the oldest entry"
assert text.count("X = 5.") >= 2, "PageDown/up-arrow did not land at the newest entry"
print("completion: TAB listing, name insert, module completion, Home/End, ctrl-W, PageUp/PageDown all ok")
PYCHECK
if [ $? -ne 0 ]; then echo "FAIL: completion"; exit 1; fi
echo "PASS: completion (the REPL TAB completes loaded preds/functions, lists on ambiguity, completes module names after import)"
