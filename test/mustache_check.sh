#!/bin/sh
# mustache_check.sh -- run test/mustache_check.pi (the mustache engine check).
#
#   sh test/mustache_check.sh [PICAT_BIN]
#
# cd's to the repo root, removes any stale mustache.qi (a stale cache shadows
# lib2/mustache.pi edits), writes the template file the template/2 case reads,
# and runs the check.
#
# The exit status is decided by the ALL PASS marker, NOT by picat's exit
# code: this build exits 0 on an uncaught throw (see the lib2/pb.pi note),
# and a red run fails via throw -- so the marker is the reliable signal
# (the generic_check.sh / miniweb_check.sh convention).
cd "$(dirname "$0")/.." || exit 1
P=${1:-emu/picat}
# Picat caches imported modules' .qi in the MAIN SCRIPT's directory and a
# stale cache shadows edited sources with no freshness check.
rm -f test/mustache.qi lib2/mustache.qi \
      exs/webserver/mustache.qi scratch/mustache.qi
mkdir -p scratch
cat > scratch/mustache_file_test.tpl << 'EOF'
<h1>{{title}}</h1>
EOF
OUT=scratch/mustache_check.out
PICATPATH=.:./lib2 $P test/mustache_check.pi > "$OUT" 2>&1
RC=$?
cat "$OUT"
if [ "$RC" -eq 0 ] && grep -q "^ALL PASS" "$OUT"; then
    exit 0
fi
exit 1