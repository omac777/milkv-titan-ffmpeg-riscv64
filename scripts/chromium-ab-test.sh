#!/usr/bin/env bash
# Headless Chromium A/B: does the browser decode H.264/VP9/HEVC with our
# prefix-9.0.2 libav* versus the (patent-disabled) distro libav*?
# Non-intrusive: uses --headless + throwaway profiles, never touches /usr.
set -u
FFBUILD=/home/fedora/ffmpeg-build
OURS=$FFBUILD/prefix-9.0.2/lib
CLIPDIR=${CLIPDIR:-$FFBUILD/logs/abclips}
PORT=${PORT:-8099}
cd "$CLIPDIR" || { echo "make test clips in $CLIPDIR first"; exit 2; }

cat > play.html <<'HTML'
<!doctype html><meta charset=utf-8><body style="margin:0">
<video id=v autoplay muted playsinline></video><div id=s>init</div>
<script>
const q=new URLSearchParams(location.search),v=document.getElementById('v'),s=document.getElementById('s');
v.src=q.get('src');v.load();
const d=()=>s.textContent=(q.get('c')||'v')+' | t='+v.currentTime.toFixed(2)+' rs='+v.readyState+' err='+(v.error?('CODEC_ERR'+v.error.code):'-')+' '+v.videoWidth+'x'+v.videoHeight;
v.ontimeupdate=d;v.onloadeddata=d;v.onerror=d;v.onended=d;
</script>
HTML

python3 -m http.server "$PORT" >/dev/null 2>&1 & SRV=$!
sleep 1
probe() { # $1=label  (env LD_LIBRARY_PATH=$LIB set by caller)
  local label="$1"; shift
  local slug p; slug=$(echo "$label" | tr -cd "A-Za-z0-9._-"); p=$(mktemp -d "/tmp/chab-${slug}-XXXXXX")
  echo "=== $label ==="
  for pair in "$@"; do
    local c="${pair%%=*}" src="${pair#*=}"
    local dom
    dom=$(timeout 30 env LD_LIBRARY_PATH="${LIB:-}" /usr/bin/chromium-browser \
      --headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage \
      --user-data-dir="$p" --virtual-time-budget=9000 \
      --autoplay-policy=no-user-gesture-required --dump-dom \
      "http://127.0.0.1:$PORT/play.html?c=$c&src=$src" 2>/dev/null)
    echo "  $(echo "$dom" | grep -oE '[a-z0-9]+ \| t=[^<]*' | sed 's/<.*//' | head -1)"
  done
}
LIB="";            probe "distro libav*"    h264=vid.mp4 vp9=vp9.webm hevc=hevc-hvc1.mp4
LIB="$OURS";       probe "ours prefix-9.0.2" h264=vid.mp4 vp9=vp9.webm hevc=hevc-hvc1.mp4
kill $SRV 2>/dev/null
