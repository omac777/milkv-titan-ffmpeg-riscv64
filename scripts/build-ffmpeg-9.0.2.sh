#!/usr/bin/env bash
# FFmpeg n9.0.2 build -> Chromium-ABI-compatible replacement libraries.
#
# Why this exists
#   Chromium (fc45 riscv64) links the SYSTEM libavcodec/libavformat/libavutil and
#   binds 44 versioned FFmpeg symbols, including
#       av_stream_get_first_dts@LIBAVFORMAT_63
#   Upstream removed that accessor; Fedora's ffmpeg-free carries a downstream
#   re-export. Our master (n9.2-dev) build provides 43 of 44, so it cannot shadow
#   /usr/lib64. This build targets tag n9.0.2 (libavformat 63.1.10x, matching the
#   distro soname shape) and re-adds the one missing symbol via
#   chromium-abi-shim.patch.
#
# Toolchain rules per David (crash avoidance, NOT style):
#   clang/clang++ absolute paths, wild linker (lld fallback), -O2 max,
#   no LTO, no PGO, no -march/-mcpu/target-cpu.
#   Build tree on tmpfs; INSTALL prefix on persistent NVMe.
set -uo pipefail

BASE=/home/fedora/ffmpeg-build
SRC_PERSIST=$BASE/src/ffmpeg-9.0.2          # authoritative, patch lives here
SRC=/mnt/ffmpeg-ram/ffmpeg-9.0.2            # throwaway build tree
DEPS=$BASE/prefix                           # where x264/x265/dav1d/... were installed
INSTALL=$BASE/prefix-9.0.2                  # persistent Chromium-usable artifacts
JOBS=${JOBS:-8}
OPT="${OPT:--O2}"
LDK="${LDK:-wild}"
SHIM_COMMIT=${SHIM_COMMIT:-HEAD}   # commit in SRC_PERSIST holding the ABI shim

export PATH="$HOME/.cargo/bin:$PATH"
export PKG_CONFIG_PATH="$DEPS/lib/pkgconfig:$DEPS/lib64/pkgconfig:/usr/lib64/pkgconfig"
export TMPDIR="$BASE/logs/tmp"; mkdir -p "$TMPDIR"

echo "== stage 1: sync persistent source -> RAM build tree =="
mkdir -p "$SRC"
rsync -a --delete --exclude '.git' "$SRC_PERSIST"/ "$SRC"/ || exit 1
# Export the authoritative patch from the committed fix, not from `git diff`
# (git diff is empty once the fix is committed, which would clobber the file).
git -C "$SRC_PERSIST" format-patch -1 "$SHIM_COMMIT" --stdout > "$BASE/chromium-abi-shim.patch" || exit 1
bytes=$(wc -c < "$BASE/chromium-abi-shim.patch")
echo "patch bytes: $bytes"
[ "$bytes" -gt 500 ] || { echo "FATAL: patch export suspiciously small"; exit 1; }
grep -q av_stream_get_first_dts "$SRC/libavformat/utils.c" || {
  echo "FATAL: shim missing from build tree"; exit 1; }
head -3 "$SRC/libavformat/utils.c" >/dev/null

cd "$SRC" || exit 1
echo "== toolchain =="
command -v wild && wild --version | head -1
clang --version | head -1

echo "== configure (opt=$OPT linker=$LDK prefix=$INSTALL) =="
# RUNPATH order matters. The master $DEPS/lib also contains libavformat.so.63 /
# libavcodec.so.63 / libavutil.so.61 (same sonames, different micro versions).
# glibc searches DT_RUNPATH after LD_LIBRARY_PATH but before the cache, and it
# searches entries left-to-right, so $INSTALL/lib MUST come first or this build
# silently links against the master-prefix FFmpeg and mixes versions.
./configure \
  --prefix="$INSTALL" \
  --cc=/usr/bin/clang \
  --cxx=/usr/bin/clang++ \
  --optflags="$OPT" \
  --enable-gpl \
  --enable-version3 \
  --enable-shared \
  --enable-pic \
  --disable-doc \
  --enable-libx264 \
  --enable-libx265 \
  --enable-libdav1d \
  --enable-libvpx \
  --enable-libopus \
  --enable-libvorbis \
  --enable-libmp3lame \
  --enable-libsoxr \
  --enable-libass \
  --enable-openssl \
  --extra-cflags="-I$DEPS/include" \
  --extra-ldflags="-L$INSTALL/lib -L$DEPS/lib -L$DEPS/lib64 -Wl,-rpath,$INSTALL/lib -Wl,-rpath,$DEPS/lib -Wl,-rpath,$DEPS/lib64 -fuse-ld=$LDK" \
  2>&1 | tee "$BASE/logs/ffmpeg-902-configure.log"
rc=${PIPESTATUS[0]}; echo "configure_rc=$rc"; [ "$rc" -ne 0 ] && exit "$rc"

echo "== make -j$JOBS =="
make -j"$JOBS" 2>&1 | tee "$BASE/logs/ffmpeg-902-make.log"
rc=${PIPESTATUS[0]}; echo "make_rc=$rc"
if [ "$rc" -ne 0 ]; then
  # Crash rule: a Killed/crashed compile is a toolchain limit, not a verdict.
  # Step down -O2 -> -O1 -> -O0, but never retry the level that just failed.
  # Use export+exec: a plain `VAR=x exec cmd` is a special-builtin form whose
  # assignment would stick in this shell rather than being passed cleanly.
  if [ "$OPT" = "-O2" ]; then
    echo "build failed at -O2; retrying at -O1"; export OPT=-O1; exec bash "$0"
  elif [ "$OPT" = "-O1" ]; then
    echo "build failed at -O1; retrying at -O0"; export OPT=-O0; exec bash "$0"
  else
    echo "build failed even at -O0; giving up"; exit "$rc"
  fi
fi

echo "== make install -> $INSTALL (persistent) =="
make install 2>&1 | tee "$BASE/logs/ffmpeg-902-install.log"
rc=${PIPESTATUS[0]}; echo "install_rc=$rc"
[ "$rc" -ne 0 ] && exit "$rc"

echo "== stage: verify internal resolution (guards against cross-prefix mixing) =="
# Each installed lib must resolve libav*/libsw* to $INSTALL/lib, NOT to the
# master $DEPS/lib which carries the same sonames at different micro versions.
bad=0
for l in "$INSTALL"/lib/lib*.so.*.*; do
  case "$l" in *.so.*.*.*) ;; *) continue;; esac
  out=$(LD_DEBUG=libs ldd "$l" 2>&1 | grep -E 'calling init: .*/(libav|libsw)' || true)
  while IFS= read -r line; do
    p=${line##*calling init: }
    case "$p" in "$INSTALL"/*) ;; *) echo "  MIXED: $(basename "$l") -> $p"; bad=1;; esac
  done <<< "$out"
done
if [ "$bad" -ne 0 ]; then
  echo "FAIL: installed 9.0.2 libraries load FFmpeg libs from outside $INSTALL"
  exit 1
fi
echo "  ok: all internal libav*/libsw* resolve inside $INSTALL"
