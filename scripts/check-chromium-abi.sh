#!/usr/bin/env bash
# Verify a candidate libav* set satisfies every versioned symbol Chromium needs.
# Read-only. Usage: check-chromium-abi.sh <dir-containing-libavcodec.so.63>
#
# NB: symbol tables are indexed to files first, never piped straight into
# `grep -q`. Under `set -o pipefail`, `grep -q` exits on first match, SIGPIPEs
# the producer, and the pipeline reports failure even though the symbol matched.
set -uo pipefail
LIBDIR="${1:?usage: $0 <dir with libavcodec.so.63 etc>}"
NEED=${NEED:-/home/fedora/ffmpeg-build/logs/chromium-ffmpeg-needed.txt}
IDX=$(mktemp -d); trap 'rm -rf "$IDX"' EXIT

index() { # <soname-or-path> -> $IDX/<basename>.syms
  local f="$LIBDIR/$1"
  [ -e "$f" ] || f="$1"          # allow absolute path (system libs)
  [ -e "$f" ] || return 1
  nm -D --defined-only "$f" 2>/dev/null | awk '{print $NF}' > "$IDX/$(basename "$1").syms"
}

node2idx() { case "$1" in
  LIBAVCODEC_*) echo libavcodec.so.63;;
  LIBAVFORMAT_*) echo libavformat.so.63;;
  LIBAVUTIL_*)  echo libavutil.so.61;;
  LIBJPEG_*)    echo /usr/lib64/libjpeg.so.62;;
  *) echo "";; esac; }

for s in libavcodec.so.63 libavformat.so.63 libavutil.so.61 /usr/lib64/libjpeg.so.62; do
  index "$s" || true
done

miss=0; ok=0; nope=0
: > "$IDX/missing.txt"
while IFS= read -r ref; do
  [ -n "$ref" ] || continue
  sym=${ref%@*}; node=${ref##*@}
  key=$(node2idx "$node")
  [ -n "$key" ] || { echo "UNKNOWN-NODE $ref"; nope=$((nope+1)); continue; }
  sf="$IDX/$(basename "$key").syms"
  [ -f "$sf" ] || { echo "NOLIB  $ref ($key absent from $LIBDIR)"; nope=$((nope+1)); continue; }
  # Accept both the default version (sym@@NODE) and an explicit one (sym@NODE).
  if grep -qxF -e "${sym}@@${node}" -e "${sym}@${node}" "$sf"; then
    ok=$((ok+1))
  else
    echo "MISS   $ref"; miss=$((miss+1)); echo "$ref" >> "$IDX/missing.txt"
  fi
done < <(grep -v '^[[:space:]]*$' "$NEED")

echo "----"
echo "libdir   : $LIBDIR"
echo "satisfied: $ok"
echo "missing  : $miss"
echo "uncheckable: $nope"
[ -s "$IDX/missing.txt" ] && { echo "missing list:"; sed 's/^/  /' "$IDX/missing.txt"; }
[ "$miss" -eq 0 ]
