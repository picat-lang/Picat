#!/bin/bash
# fdn_speedup.sh -- the FDN=1 vs FDN=0 wall-time benchmark over every example
# that imports cp or cp2.
#
# Every found example runs on the SAME experimental binary twice per side:
# with FDN=1 (the fdn solver hook on) and with FDN=0 (exactly the stock
# behavior).  Each side is run twice and the minimum kept, so the first
# run's one-time .qi compilation does not pollute the timing.  The report
# lists per-example times, the speedup (t_FDN0 / t_FDN1), and flags every
# example where FDN=1 is slower than FDN=0 (a "slowdown" case).
#
# The examples are discovered by grepping "import cp." / "import cp2." in
# exs/ (root, cp/, cp2/) and the hakan suite (root, ppl/, nn_hakank/).
# Examples that import other modules (pb, sat, ...) are not benchmarked.
#
#   bash fdn_speedup.sh [JOBS]
#
# JOBS is the parallelism of the batch runs (default 64).  Outputs land in
# a scratch dir printed in the header; the summary table goes to stdout.
# TIMEOUT (default 60s) bounds one run; a side that times out reports
# "timeout" and the speedup is not computed.

JOBS=${1:-64}
EXS=${EXS:-/home/jovyan/snapshotable/q38fokus/Picat-src/exs}
HAKAN=${HAKAN:-/home/jovyan/snapshotable/q38fokus/hakan_examples}
BIN=${BIN:-/home/jovyan/snapshotable/q38fokus/Picat-src/emu/picat}
TIMEOUT=${TIMEOUT:-60}
OUT=${FDN_SPEEDUP_OUT:-$(mktemp -d /dev/shm/fdnspeed.XXXXXX)}
mkdir -p "$OUT"

unset FDN_VERBOSE FDN_TIME FDN_REJECTS FDN_DIAG2 FDN_HOOK

# ---- discover the cp/cp2 examples ------------------------------------
JOBLIST="$OUT/jobs.tsv"
: > "$JOBLIST"
add() {  # tag dir name
    local tag="$1" d="$2" name="$3"
    [ -e "$d/$name" ] || return 0
    grep -qE '^[[:space:]]*import[[:space:]]+cp2?\.' "$d/$name" 2>/dev/null || return 0
    printf '%s\t%s\t%s\n' "$tag" "$d" "$name" >> "$JOBLIST"
}
for f in "$EXS"/*.pi;                do add exs        "$EXS"        "$(basename "$f")"; done
for f in "$EXS"/cp/*.pi;             do add exs/cp     "$EXS/cp"     "$(basename "$f")"; done
for f in "$EXS"/cp2/*.pi;            do add exs/cp2    "$EXS/cp2"    "$(basename "$f")"; done
for f in "$HAKAN"/*.pi;              do add hakan      "$HAKAN"      "$(basename "$f")"; done
for f in "$HAKAN"/ppl/*.pi;          do add hakan/ppl  "$HAKAN/ppl"  "$(basename "$f")"; done
for f in "$HAKAN"/nn_hakank/*.pi;    do add hakan/nn   "$HAKAN/nn_hakank" "$(basename "$f")"; done

echo "# fdn speedup: jobs=$(wc -l < "$JOBLIST") timeout=${TIMEOUT}s bin=$BIN"
echo "# outputs in $OUT"

# ---- writable copies so every run compiles fresh ----------------------
rm -rf "$OUT/trees"; mkdir -p "$OUT/trees"
for d in $(awk -F'\t' '{print $2}' "$JOBLIST" | sort -u); do
    rel=${d#$EXS}; rel=${d#$HAKAN}; rel=$(echo "$rel" | tr '/' '_'); rel=${rel#_}
    [ -z "$rel" ] && rel=root
    cp -r "$d" "$OUT/trees/$rel"; chmod -R u+w "$OUT/trees/$rel"
    # keep any pre-compiled module .qi (cp2.qi/udf.qi next to the examples):
    # the examples import cp2 via them; the example's own .qi, if any, only
    # saves the first run's compile, which the min-of-2 absorbs anyway
    # map the original dir to the writable copy
    printf '%s\t%s\n' "$d" "$OUT/trees/$rel" >> "$OUT/dirmap.tsv"
done

# ---- run one example: 2 runs per side, keep the min -------------------
run_one() {
    local tag="$1" d="$2" name="$3"
    local bin="$SPD_BIN" out="$SPD_OUT" t="$SPD_TIMEOUT"
    local copy=$(awk -F'\t' -v dd="$d" '$1==dd{print $2}' "$out/dirmap.tsv")
    local f1 f2 on1 on2 off1 off2
    f1="$copy/$name"
    [ -e "$f1" ] || { printf '%s\t%s\tnocopy\n' "$tag" "$name"; return; }
    /usr/bin/time -o "$out/t.$$.txt" -f %e env FDN=1 timeout "$t" "$bin" "$f1" >/dev/null 2>"$out/err.$$.txt"
    on1=$(cat "$out/t.$$.txt" 2>/dev/null)
    /usr/bin/time -o "$out/t.$$.txt" -f %e env FDN=1 timeout "$t" "$bin" "$f1" >/dev/null 2>"$out/err.$$.txt"
    on2=$(cat "$out/t.$$.txt" 2>/dev/null)
    /usr/bin/time -o "$out/t.$$.txt" -f %e env FDN=0 timeout "$t" "$bin" "$f1" >/dev/null 2>"$out/err.$$.txt"
    off1=$(cat "$out/t.$$.txt" 2>/dev/null)
    /usr/bin/time -o "$out/t.$$.txt" -f %e env FDN=0 timeout "$t" "$bin" "$f1" >/dev/null 2>"$out/err.$$.txt"
    off2=$(cat "$out/t.$$.txt" 2>/dev/null)
    onm=$(printf '%s\n%s\n' "$on1" "$on2" | grep -E '^[0-9.]+$' | sort -n | head -1)
    offm=$(printf '%s\n%s\n' "$off1" "$off2" | grep -E '^[0-9.]+$' | sort -n | head -1)
    [ -z "$onm" ] || [ -z "$offm" ] || case "$onm$offm" in *[!0-9.]*) printf '%s\t%s\tfail\n' "$tag" "$name"; return ;; esac
    printf '%s\t%s\t%s\t%s\n' "$tag" "$name" "$onm" "$offm"
}
export -f run_one

SPD_BIN="$(readlink -f "$BIN")" SPD_OUT="$OUT" SPD_TIMEOUT=$TIMEOUT \
    parallel -j "$JOBS" --colsep '\t' run_one {1} {2} {3} :::: "$JOBLIST" \
    > "$OUT/times.tsv" 2> "$OUT/parallel.err"

# ---- report -----------------------------------------------------------
awk -F'\t' 'BEGIN{
    printf "%-14s %-46s %9s %9s %9s  %s\n", "group", "example", "FDN=1(s)", "FDN=0(s)", "speedup", "verdict";
    ns=0; nn=0; nd=0; ls=0; ln=0
}
$3=="fail" || $3=="nocopy" { printf "%-14s %-46s %9s %9s %9s  %s\n", $1, $2, $3, "-", "-", $3; nd++; next }
$3=="timeout" || $4=="timeout" { printf "%-14s %-46s %9s %9s %9s  %s\n", $1, $2, $3, $4, "-", "timeout"; nd++; next }
{
    sp = $4/$3
    v = (sp < 0.9 ? "SLOWDOWN" : (sp > 1.1 ? "faster" : "same"))
    printf "%-14s %-46s %9.2f %9.2f %9.2f  %s\n", $1, $2, $3, $4, sp, v
    if (sp < 0.9) { ns++; print > "'"$OUT"'/slowdowns.txt" }
    else if (sp > 1.1) { nf++; ls += log(sp) }
    else nn++
}
END{
    printf "\n%d examples: %d faster (geomean %.2fx), %d same, %d SLOWDOWN, %d other\n", ns+nn+nf+nd, nf, (nf>0?exp(ls/nf):0), nn, ns, nd
}' "$OUT/times.tsv"
echo "# times in $OUT/times.tsv"
