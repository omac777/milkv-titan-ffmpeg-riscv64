#!/usr/bin/env bash
# ffmpeg full-codec build for Milk-V Titan (riscv64, Fedora 45)
# Build tree lives on a tmpfs RAM disk (David's recipe) to keep NVMe I/O off the hot path.
# The INSTALL prefix is always on persistent storage; nothing important is left in RAM.
#
# Toolchain choices follow David's rules, which exist because the riscv64
# compilers/linkers CRASH when they optimise too hard. A working binary beats
# a fast one. See logs notes and BUILD-REPORT.md.
#   compiler: clang/clang++ (absolute paths; /usr/lib64/ccache has shims)
#   linker:   wild first, ld.lld fallback, never ld.bfd
#   opt:      -O2 (ffmpeg defaults to -O3), no LTO, no -march/-mcpu/-target-cpu
set -uo pipefail

PREFIX=/home/fedora/ffmpeg-build
SRC=/mnt/ffmpeg-ram/ffmpeg
JOBS=${JOBS:-8}
OPT="${OPT:--O2}"
LDK="${LDK:-wild}"

export PATH="$HOME/.cargo/bin:$PATH"
export PKG_CONFIG_PATH="$PREFIX/prefix/lib/pkgconfig:$PREFIX/prefix/lib64/pkgconfig:/usr/lib64/pkgconfig"
export TMPDIR="$PREFIX/logs/tmp"
mkdir -p "$TMPDIR"

cd "$SRC" || { echo "missing build tree $SRC"; exit 1; }

echo "== toolchain =="
command -v wild && wild --version | head -1
clang --version | head -1
clang++ --version | head -1

echo "== configure (opt=$OPT linker=$LDK) =="
./configure \
  --prefix="$PREFIX/prefix" \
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
  --extra-cflags="-I$PREFIX/prefix/include" \
  --extra-ldflags="-L$PREFIX/prefix/lib -L$PREFIX/prefix/lib64 -Wl,-rpath,$PREFIX/prefix/lib -Wl,-rpath,$PREFIX/prefix/lib64 -fuse-ld=$LDK" \
  2>&1 | tee "$PREFIX/logs/ffmpeg-configure.log"
rc=${PIPESTATUS[0]}
echo "configure_rc=$rc"
[ "$rc" -ne 0 ] && exit "$rc"

echo "== make -j$JOBS =="
make -j"$JOBS" 2>&1 | tee "$PREFIX/logs/ffmpeg-make.log"
rc=${PIPESTATUS[0]}
echo "make_rc=$rc"
[ "$rc" -ne 0 ] && exit "$rc"

echo "== make install (to persistent prefix) =="
make install 2>&1 | tee "$PREFIX/logs/ffmpeg-install.log"
rc=${PIPESTATUS[0]}
echo "install_rc=$rc"
exit "$rc"
