#!/bin/bash
set -eu
engine="${1:-.build/release/NautilusEngine}"
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
mkfifo "$tmp/in"
"$engine" --loopback <"$tmp/in" >"$tmp/out" &
pid=$!
trap 'exec 3>&-; wait "$pid" || true; rm -rf "$tmp"' EXIT
exec 3>"$tmp/in"
mkdir "$tmp/TV"
file="$tmp/TV/A & B.mp4"
dd if=/dev/urandom of="$file" bs=1048576 count=18 2>/dev/null
echo hello >"$tmp/TV/A & B.srt"
echo "{\"name\":\"Nautilus\",\"roots\":{\"$tmp\":\"Películas\"},\"files\":{\"Películas\":[\"$file\"]}}" >&3
for i in {1..100}; do test -s "$tmp/out" && break; sleep .05; done
base=$(head -1 "$tmp/out")
[[ "$base" == http://127.0.0.1:* ]]
get() { curl --noproxy '*' -fsS --max-time 10 "$base/$1"; }
AGENT=NautilusTest
browse() {
 curl -A "$AGENT" --noproxy '*' -fsS --max-time 5 "$base/ContentDirectory" -d "<s:Envelope xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:Browse xmlns:u='urn:schemas-upnp-org:service:ContentDirectory:1'><ObjectID>$1</ObjectID></u:Browse></s:Body></s:Envelope>"
}
get device.xml |grep -q Nautilus
get ContentDirectory.xml |grep -q Browse
browse 0 |grep -q Películas
browse 1 |grep -q TV
browse 2 |grep -q 'A &amp;amp; B'
get video/3 |cmp - "$file"
browse 2 |grep -q "video/3.mp4"
curl -fsS -H "Range: Bytes= 0-127" "$base/video/3.mp4?dlna=1" >"$tmp/start"
head -c128 "$file" |cmp - "$tmp/start"
test "$(curl -s -o /dev/null -w "%{http_code}" "$base/video/3.avi")" = 404
get subtitles/3.srt |grep -q hello
curl -fsS -r 120-450 "$base/video/3" >"$tmp/r"
dd if="$file" bs=1 skip=120 count=331 2>/dev/null |cmp - "$tmp/r"
curl -fsS -r -128 "$base/video/3" >"$tmp/r"
tail -c128 "$file" |cmp - "$tmp/r"
test "$(curl -s -o /dev/null -w '%{http_code}' -r 99999999- "$base/video/3")" = 416
echo '{"roots":{},"files":{}}' >&3
sleep .2
test "$(curl -s -o /dev/null -w '%{http_code}' "$base/video/3")" = 404
echo 'OK: XML, Browse, streaming, subtitles, ranges, refresh'
ff="$(dirname "$engine")/ffmpeg"
if [ -x "$ff" ]; then
  configure() {
    echo "{\"playback\":\"$1\",\"roots\":{\"$tmp\":\"Películas\"},\"files\":{\"Películas\":[\"$tmp/demo.avi\",\"$tmp/demo.webm\",\"$tmp/demo.mp4\"]}}" >&3
    sleep .25
  }
  "$ff" -v error -f lavfi -i testsrc2=size=480x270:rate=25 -f lavfi -i anullsrc -t 4 -c:v mpeg4 -c:a mp3 "$tmp/demo.avi"
  "$ff" -v error -i "$tmp/demo.avi" -c:v libvpx -deadline realtime -an "$tmp/demo.webm"
  "$ff" -v error -i "$tmp/demo.avi" -c:v libx264 -an "$tmp/demo.mp4"
  configure auto
  browse 1 |grep -q 'albumArtURI.*cover/4.jpg'
  get cover/4.jpg >"$tmp/frame.jpg"
  "$ff" -v error -xerror -i "$tmp/frame.jpg" -f null -
  "$ff" -v error -f lavfi -i color=red:size=160x240 -frames:v 1 "$tmp/poster.jpg"
  get cover/4.jpg >"$tmp/art.jpg"
  "$ff" -hide_banner -i "$tmp/art.jpg" 2>&1 |grep -q '320x480'
  AGENT="LG webOS TV" browse 1 | grep -q 'live/4.ts.*video/4'
  browse 1 | grep -q 'video/4.*live/4.ts'
  echo 'OK: LG ordering, local poster and video frame'

  browse 1 |grep -q 'live/4.ts'
  browse 1 |grep -q 'live/5.ts'
  if browse 1 |grep -q 'live/6.ts'; then exit 1; fi
  get video/4 |cmp - "$tmp/demo.avi"
  validate() {
    get "live/$1.ts" >"$tmp/live.ts"
    "$ff" -v error -xerror -i "$tmp/live.ts" -f null -
    "$ff" -hide_banner -i "$tmp/live.ts" 2>&1 |grep -q 'Video: h264'
  }
  validate 4
  "$ff" -hide_banner -i "$tmp/live.ts" 2>&1 |grep -q 'Audio: aac'
  validate 5
  configure direct
  test "$(curl -s -o /dev/null -w '%{http_code}' "$base/live/4.ts")" = 404
  configure force
  validate 6
  "$ff" -v error -stream_loop 30 -i "$tmp/demo.avi" -c copy "$tmp/long.avi"
  mv "$tmp/long.avi" "$tmp/demo.avi"
  curl -fsS --max-time 10 "$base/live/4.ts" 2>/dev/null |head -c 188 >"$tmp/start"
  test "$(wc -c <"$tmp/start")" -eq 188
  for i in {1..60}; do
    if ! pgrep -P "$pid" -x ffmpeg >/dev/null; then break; fi
    sleep .1
  done
  if pgrep -P "$pid" -x ffmpeg >/dev/null; then exit 1; fi
  echo 'OK: encoder released after disconnect'

  echo 'OK: Auto AVI/WebM, H.264/AAC, direct and forced MP4'
fi
