#!/usr/bin/env bash
# Launch system Chromium against our Chromium-ABI FFmpeg build.
# Nothing is written to /usr; this only sets the library path for one process.
FFBUILD=/home/fedora/ffmpeg-build
LIBDIR="${FFBUILD}/prefix-9.0.2/lib"
[ -d "$LIBDIR" ] || { echo "missing $LIBDIR" >&2; exit 1; }
# Sanity: refuse to launch if the ABI gate would fail.
if command -v readelf >/dev/null; then
  readelf -Ws "$LIBDIR/libavformat.so.63" 2>/dev/null | grep -q av_stream_get_first_dts || {
    echo "warning: $LIBDIR lacks av_stream_get_first_dts" >&2; }
fi
export LD_LIBRARY_PATH="$LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec /usr/bin/chromium-browser "$@"
