#!/bin/bash
# printf_check.sh -- the printf/to_fstring empty-string regression:
# in BP, [] is the EMPTY STRING and also an ATOM (nil_sym, name "[]");
# the formatters used to turn the empty string into its term
# representation ("[]" / '[]') instead of printing nothing.
#
# Usage:
#   ./test/printf_check.sh
#
# Needs the picat binary at emu/picat and python3 (the output check).
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/.."
PICAT="$SRC/emu/picat"
PROBE="$SRC/scratch/printf_check_probe.pi"
LOG="$SRC/scratch/printf_check_out.txt"

if [ ! -x "$PICAT" ]; then
    echo "FAIL: picat binary not found at $PICAT"
    exit 1
fi
command -v python3 > /dev/null || { echo "FAIL: python3 not on PATH"; exit 1; }

mkdir -p "$SRC/scratch"
cat > "$PROBE" <<'EOF'
module printf_check_probe.

main =>
    printf("A:>%4s<\n", []),
    printf("B:>%s<\n", []),
    printf("C:>%4s<\n", "ab"),
    printf("D:>%s<\n", "abc"),
    printf("E:>%w<\n", []),
    printf("F:>%4s<\n", "abcde"),
    printf("G:>%d<\n", 42),
    printf("H:>%5.2f<\n", 1.5),
    printf("I:>%s<\n", "héllo"),
    halt.
EOF

cd "$SRC"
PICATPATH="$SRC/lib2" timeout 60 "$PICAT" "$PROBE" > "$LOG" 2>&1
RC=$?
rm -f "$PROBE"
cd "$SRC"

if [ $RC -ne 0 ]; then
    echo "FAIL: probe exited with rc=$RC"
    tail -3 "$LOG"
    rm -f "$LOG"
    exit 1
fi

if python3 - "$LOG" <<'EOF'
import sys

out = open(sys.argv[1], encoding="utf-8").read()
ok = True
def check(name, expected):
    global ok
    line = [l for l in out.splitlines() if l.startswith(name + ":")]
    if not line or line[0] != f"{name}:{expected}":
        print(f"FAIL {name}: got {line[0] if line else '<nothing>'}, want {expected}")
        ok = False

check("A", ">    <")   # %4s with []: four spaces, was ">  []<"
check("B", "><")       # %s with []: nothing, was "[]"
check("C", ">  ab<")
check("D", ">abc<")
check("E", ">[]<")     # %w writes the term
check("F", ">abcde<")  # wider than the field
check("G", ">42<")
check("H", "> 1.50<")
check("I", ">héllo<")
sys.exit(0 if ok else 1)
EOF
then
    echo "PASS: printf/to_fstring empty-string specs (9 probes)"
    rm -f "$LOG"
    exit 0
else
    echo "FAIL: output validation (log in $LOG)"
    exit 1
fi
