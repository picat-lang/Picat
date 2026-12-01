#!/bin/bash
# make_release_tgz.sh -- build a self-contained linux64 release tgz of the
# experimental Picat branch.
#
# What it does:
#   1. builds the picat binary with the SAME dynamic build and -O3 flags
#      as the main build (identical code, so it is no slower on any
#      machine).  A statically linked binary is NOT used: -static breaks
#      every FFI/dlopen path that loads complex shared libraries (the
#      GLX/OpenGL demo crashes inside the GL vendor library's init,
#      because the static binary's own glibc symbols interpose the
#      dynamic loader's resolution for the loaded libraries); libc-only
#      dlopens keep working, but GLX does not, so the release ships the
#      dynamic binary and requires glibc >= 2.38 + libstdc++ (see
#      tools/release-README.md.in)
#   2. stages the binary, the fdn_hook.pi file that must sit next to it,
#      the runtime modules of lib2/, the EXAMPLES (the exs/ sources,
#      .pi + .md, without the compiled .qi build artifacts), a `picat`
#      wrapper that sets PICATPATH relative to itself, and a release
#      README
#   3. packs everything as releases/picat-experimental-linux64-<commit>.tgz
#      (the commit is the HEAD the binary was built at; when the tgz is
#      cut as part of a commit, the name lags one commit behind the
#      tree -- pack from a clean tree to keep name, banner and content
#      identical)
#   4. verifies the tgz by unpacking it into a scratch dir and running
#      checks against the unpacked copy
#   5. rebuilds the normal DYNAMIC binary so the working tree build
#      artifact is unchanged afterwards
#
# Usage: bash tools/make_release_tgz.sh
# Output: releases/picat-experimental-linux64-<commit>.tgz

set -e

REPO=$(cd "$(dirname "$0")/.." && pwd)
EMU="$REPO/emu"
COMMIT=$(git -C "$REPO" rev-parse --short HEAD)
STAGE="$REPO/scratch/reldir"
PKGDIR="picat-experimental-linux64-$COMMIT"
TGZ="$REPO/$PKGDIR.tgz"
CHECK="$REPO/scratch/relcheck"

echo "== building the dynamic binary (commit $COMMIT)"
make -C "$EMU" -f Makefile.linux64 picat > "$REPO/scratch/build-release-dynamic.log" 2>&1
if [ ! -x "$EMU/picat" ]; then
    echo "FAIL: the dynamic binary was not built" >&2; exit 1
fi

# keep the root README's download link in sync with the tgz just cut
# (the raw.githubusercontent.com form serves the binary file; the
# github.com/<repo>/raw/ form does not).  Both historical URL shapes
# are matched; the cut FAILS LOUDLY if the link cannot be refreshed,
# so a renamed README never silently leaves a stale link behind.
DL_URL="https://raw.githubusercontent.com/picat-lang/Picat/refs/heads/experimental/releases/$PKGDIR.tgz"
sed -i \
    -e "s|https://raw.githubusercontent.com/picat-lang/Picat/refs/heads/experimental/releases/picat-experimental-linux64-[0-9a-f]*\\.tgz|$DL_URL|" \
    -e "s|https://github.com/picat-lang/Picat/raw/refs/heads/experimental/releases/picat-experimental-linux64-[0-9a-f]*\\.tgz|$DL_URL|" \
    "$REPO/README.md"
grep -q -F "$DL_URL" "$REPO/README.md" || {
    echo "FAIL: the README download link was not refreshed (pattern drifted?)" >&2; exit 1
}
echo "== README download link: $DL_URL"

echo "== staging"
rm -rf "$STAGE"
mkdir -p "$STAGE/$PKGDIR/bin" "$STAGE/$PKGDIR/lib2" "$STAGE/$PKGDIR/exs"
cp "$EMU/picat" "$STAGE/$PKGDIR/bin/picat"
cp "$EMU/fdn_hook.pi" "$STAGE/$PKGDIR/bin/fdn_hook.pi"
cp "$EMU/satshim" "$STAGE/$PKGDIR/bin/satshim"
cp "$REPO"/lib2/*.pi "$STAGE/$PKGDIR/lib2/"
# the examples: the full exs/ tree minus the compiled .qi artifacts and
# the pixel dumps the check runs leave behind (.ppm)
cp -r "$REPO/exs/." "$STAGE/$PKGDIR/exs/"
find "$STAGE/$PKGDIR/exs" -name "*.qi" -delete
find "$STAGE/$PKGDIR/exs" -name "*.ppm" -delete
strip "$STAGE/$PKGDIR/bin/picat" "$STAGE/$PKGDIR/bin/satshim"

cat > "$STAGE/$PKGDIR/picat" <<EOF
#!/bin/bash
# Picat experimental (linux64, dynamically linked) launcher.
# Sets PICATPATH to this distribution's lib2 so all shipped modules load.
DIR=\$(cd "\$(dirname "\$(readlink -f "\$0")")" && pwd)
export PICATPATH="\$DIR/lib2\${PICATPATH:+:\$PICATPATH}"
exec "\$DIR/bin/picat" "\$@"
EOF
chmod +x "$STAGE/$PKGDIR/picat"

sed -e "s/@COMMIT@/$COMMIT/g" "$REPO/tools/release-README.md.in" > "$STAGE/$PKGDIR/README.md"

echo "== packing"
TGZ_OUT="$REPO/releases/$(basename "$TGZ")"
tar czf "$TGZ_OUT" -C "$STAGE" "$PKGDIR"
TGZ="$TGZ_OUT"

echo "== verifying (unpack + run)"
rm -rf "$CHECK"; mkdir -p "$CHECK"
tar xzf "$TGZ" -C "$CHECK"
P="$CHECK/$PKGDIR/picat"

fail=0
banner=$(timeout 10 "$P" 2>/dev/null | head -1) || true
case "$banner" in Picat*) echo "  banner: $banner";; *) echo "  FAIL: no banner ('$banner')"; fail=1;; esac

printf 'main => println("ok").\n' > "$CHECK/plain.pi"
timeout 30 bash -c "'$P' '$CHECK/plain.pi' | grep -q ok" && echo "  plain example: ok" || { echo "  FAIL: plain example"; fail=1; }
"$P" -c "$CHECK/plain.pi" >/dev/null 2>&1 && echo "  -c clean file: rc 0" || { echo "  FAIL: -c clean"; fail=1; }

printf 'import cp.\nmain => X :: 1..5, X #= 3, solve([X]), println(X).\n' > "$CHECK/cptest.pi"
timeout 60 bash -c "'$P' '$CHECK/cptest.pi' | grep -q 3" && echo "  cp example: ok" || { echo "  FAIL: cp example"; fail=1; }

printf 'import satext.\nmain => true.\n' > "$CHECK/modtest.pi"
timeout 60 bash -c "'$P' '$CHECK/modtest.pi' >/dev/null 2>&1" && echo "  lib2 module via wrapper: rc 0" || { echo "  FAIL: lib2 module"; fail=1; }

# the examples: shipped and runnable from the unpacked copy
[ -f "$CHECK/$PKGDIR/exs/animation/matshow_demo.pi" ] && echo "  examples shipped: ok" || { echo "  FAIL: examples not shipped"; fail=1; }
[ -f "$CHECK/$PKGDIR/exs/opengl/gltri.pi" ] || { echo "  FAIL: gltri example missing"; fail=1; }
printf 'import no_such_module_zz.\nmain => true.\n' > "$CHECK/broken.pi"
timeout 10 "$P" -c "$CHECK/broken.pi" >/dev/null 2>&1 && { echo "  FAIL: -c broken file"; fail=1; } || echo "  -c broken file (failed import): rc 1"

# the FFI: dlopen + dlsym + so_call against the unpacked binary (the
# libc-only path that must keep working in every build)
printf 'import so.\nmain => so_open("libc.so.6", C), so_sym(C, "getpid", F), so_call(int, F, [], P), (P > 0 -> println("ok"); println("bad")).\n' > "$CHECK/ffitest.pi"
timeout 30 bash -c "'$P' '$CHECK/ffitest.pi' | grep -q ok" && echo "  FFI (libc dlopen): ok" || { echo "  FAIL: FFI (libc dlopen)"; fail=1; }

# the GLX/OpenGL demo: the regression for the static-binary dlopen bug
# (the demo crashed inside the GL vendor library's init under -static).
# Needs xvfb-run + a Mesa GL; skipped with a note if xvfb-run is absent.
if command -v xvfb-run > /dev/null && [ -f "$REPO/exs/opengl/gltri.pi" ]; then
    cp "$REPO/exs/opengl/gltri.pi" "$CHECK/gltri.pi"
    GLP="$CHECK/gltri.ppm"
    rm -f "$GLP"
    ( cd "$CHECK" && timeout 90 xvfb-run -a -s "-screen 0 1024x768x24" \
      env __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_ALWAYS_SOFTWARE=1 \
      "$P" ./gltri.pi > gltri.log 2>&1 )
    if [ -s "$GLP" ] && head -2 "$GLP" | grep -q "^P6"; then
        echo "  GLX demo (xvfb + llvmpipe): ok"
    else
        echo "  FAIL: GLX demo (see $CHECK/gltri.log)"; fail=1
    fi
else
    echo "  note: xvfb-run absent -- the GLX demo check skipped"
fi

echo "== done"

# on a successful cut, remove the superseded tgz (the re-cut rule: the
# previous release tgz does not stay); on a FAILED cut the old tgz
# remains untouched
if [ "$fail" -eq 0 ]; then
    for OLD in "$REPO"/releases/picat-experimental-linux64-*.tgz; do
        [ -e "$OLD" ] || continue
        [ "$OLD" = "$TGZ" ] || rm -f "$OLD"
    done
fi
rm -rf "$CHECK" "$STAGE"
if [ "$fail" -ne 0 ]; then echo "FAILED" >&2; exit 1; fi
echo "OK: $TGZ ($(du -h "$TGZ" | cut -f1))"
