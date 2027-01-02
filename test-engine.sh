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
echo "{\"language\":\"es\",\"name\":\"Nautilus\",\"roots\":{\"$tmp\":\"Películas\"},\"files\":{\"Películas\":[\"$file\"]}}" >&3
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
browse 0 |grep -q Carpetas
browse 1 |grep -q "$(basename "$tmp")"
browse 1000000000 |grep -q TV
browse 2 |grep -q 'A &amp;amp; B'
get video/3 |cmp - "$file"
for block in 13 3; do
  curl -fsS -r "$((block*1048576))-$(((block+1)*1048576-1))" "$base/video/3.mp4" >"$tmp/jump"
  dd if="$file" bs=1048576 skip="$block" count=1 2>/dev/null |cmp - "$tmp/jump"
done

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
  browse 1000000000 |grep -q 'albumArtURI.*cover/4.jpg'
  get cover/4.jpg >"$tmp/frame.jpg"
  "$ff" -v error -xerror -i "$tmp/frame.jpg" -f null -
  "$ff" -v error -f lavfi -i color=red:size=160x240 -frames:v 1 "$tmp/poster.jpg"
  get cover/4.jpg >"$tmp/art.jpg"
  "$ff" -hide_banner -i "$tmp/art.jpg" 2>&1 |grep -q '320x480'
  for userAgent in "LG webOS TV" "Mozilla/5.0 (Web0S; Linux/SmartTV)"; do
    listing=$(AGENT="$userAgent" browse 1000000000)
    [[ "$listing" == *wide/4.ts* && "$listing" == *wide/6.ts* && "$listing" != *video/4.avi* ]]
  done
  AGENT="iPhone" browse 1000000000 | grep -q 'video/6.mp4'
  get wide/6.ts > "$tmp/wide.ts"
  "$ff" -hide_banner -i "$tmp/wide.ts" 2>&1 |grep -q '480x270'
  "$ff" -v error -f lavfi -i testsrc2=size=1080x720:rate=24 -t 2 -vf setsar=1618/1617 -c:v libx264 -preset ultrafast "$tmp/aspect.mkv"
  echo "{\"playback\":\"direct\",\"roots\":{\"$tmp\":\"Películas\"},\"files\":{\"Películas\":[\"$tmp/aspect.mkv\"]}}" >&3
  sleep .3
  AGENT="LG webOS" browse 1000000000 | grep -q 'wide/7.ts'
  get wide/7.ts >"$tmp/fitted.ts"
  "$ff" -hide_banner -i "$tmp/fitted.ts" 2>&1 | grep -q '1280x720.*DAR 16:9'
  get video/7.mkv |cmp - "$tmp/aspect.mkv"
  configure auto
  echo 'OK: LG Web0S, 16:9 crop, original mobile file, native 16:9 passthrough'
  browse 1000000000 | grep -q 'video/4.*live/4.ts'
  echo 'OK: LG ordering, local poster and video frame'

  browse 1000000000 |grep -q 'live/4.ts'
  browse 1000000000 |grep -q 'live/5.ts'
  if browse 1000000000 |grep -q 'live/6.ts'; then exit 1; fi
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
  profile() {
    echo "{\"durations\":{\"$tmp/demo.mp4\":\"00:00:04.00\"},\"profiles\":{\"127.0.0.1\":\"$1\"},\"playback\":\"auto\",\"roots\":{\"$tmp\":\"Películas\"},\"files\":{\"Películas\":[\"$tmp/demo.avi\",\"$tmp/demo.webm\",\"$tmp/demo.mp4\"]}}" >&3
    sleep .25
  }
  profile original
  for i in {1..30}; do if browse 1000000000 |grep -q "duration="; then break; fi; sleep .1; done
  browse 1000000000 |grep -q "duration="
  if browse 1000000000 |grep -q 'live/'; then exit 1; fi
  profile compatible
  for i in {1..30}; do if browse 1000000000 |grep -q "live/6.ts"; then break; fi; sleep .1; done
  browse 1000000000 |grep -q 'live/6.ts.*video/6.mp4'
  validate 6
  frames() { "$ff" -v error -i "$1" -map 0:v:0 -f hash -; }
  test "$(frames "$tmp/demo.mp4")" = "$(frames "$tmp/live.ts")"
  profile 720
  for jump in 2.5 00:00:01.000; do
    curl -fsS --max-time 15 -D "$tmp/headers" -H "TimeSeekRange.dlna.org: npt=$jump-" "$base/live/6.ts" -o "$tmp/seek.ts"
    grep -q 'DLNA.ORG_OP=10' "$tmp/headers"
    "$ff" -v error -i "$tmp/seek.ts" -map 0:v -f framehash - |grep -vc '^#' >"$tmp/count"
    if [ "$jump" = 2.5 ]; then
      grep -q 'npt=2.500-' "$tmp/headers"
      test "$(cat "$tmp/count")" -lt 42
      test "$(cat "$tmp/count")" -gt 32
    else
      grep -q 'npt=1.000-' "$tmp/headers"
      test "$(cat "$tmp/count")" -gt 70
    fi
  done
  test "$(curl -s -o /dev/null -w '%{http_code}' -H 'TimeSeekRange.dlna.org: npt=999-' "$base/live/6.ts")" = 416
  test "$(curl -s -o /dev/null -w '%{http_code}' -H 'TimeSeekRange.dlna.org: npt=bad-' "$base/live/6.ts")" = 400
  echo 'OK: LG profiles, lossless frame comparison, forward/backward DLNA time seeks'

  # Increasing brightness verifies actual frame order across scan windows.
  "$ff" -v error -f lavfi -i "nullsrc=s=320x180:r=12:d=10,geq=lum='30+1.5*N':cb=128:cr=128" -c:v libx264 -pix_fmt yuv420p -g 12 "$tmp/ramp.mp4"
  mv "$tmp/ramp.mp4" "$tmp/demo.mp4"
  for speed in 2 -2 4 -4 8 -8; do
    pos=0
    if [ "$speed" -lt 0 ]; then pos=10; fi
    curl -fsS --max-time 25 -D "$tmp/headers" -H "PlaySpeed.dlna.org: speed=$speed" -H "TimeSeekRange.dlna.org: npt=$pos-" "$base/live/6.ts" -o "$tmp/scan.ts"
    grep -q "PlaySpeed.dlna.org: speed=$speed" "$tmp/headers"
    "$ff" -v error -xerror -i "$tmp/scan.ts" -vf "signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null - > "$tmp/levels"
    awk -F= -v speed="$speed" '/YAVG=/{if(n && ($2-prev)*speed<0)exit 1;prev=$2;n++}END{if(n<12)exit 1}' "$tmp/levels"
  done
  echo 'OK: VHS scan frame order at ±2, ±4, ±8'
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
  "$ff" -v error -i "$tmp/demo.mp4" -f lavfi -i anullsrc=r=32000 -f lavfi -i anullsrc=r=48000 -t 2 -map 0:v -map 1:a -map 2:a -metadata:s:a:0 language=eng -metadata:s:a:1 language=spa -c:v copy -c:a aac "$tmp/dual.mkv"
  echo "{\"playback\":\"compatible\",\"roots\":{\"$tmp\":\"Películas\"},\"files\":{\"Películas\":[\"$tmp/dual.mkv\"]}}" >&3
  sleep .3
  route=$(AGENT="LG webOS" browse 1000000000 | grep -Eo 'wide/[0-9]+.ts' | head -1)
  get "$route" >"$tmp/spanish.ts"
  "$ff" -hide_banner -i "$tmp/spanish.ts" 2>&1 | grep -q '(spa).*Audio:.*48000 Hz'
  echo 'OK: LG Spanish second track selected over default English'
fi

mkdir -p "$tmp/Peliculas" "$tmp/aMule Downloads"
for pair in es:Carpetas en:Folders fr:Dossiers de:Ordner it:Cartelle pt:Pastas ru:Папки zh:文件夹; do
  echo "{\"language\":\"${pair%:*}\",\"roots\":{\"$tmp/Peliculas\":\"Películas\",\"$tmp/aMule Downloads\":\"Películas\"},\"files\":{}}" >&3
  sleep .2
  browse 0 |grep -q "${pair#*:}"
  list=$(browse 1)
  [[ "$list" == *Películas*eMule* && "$list" == *'<TotalMatches>2</TotalMatches>'* ]]
  for id in 1000000001 1000000002; do
    browse "$id" |grep -q '<TotalMatches>0</TotalMatches>'
  done
done
echo 'OK: both empty shares in all eight languages'
touch "$tmp/Peliculas/Uno.mp4" "$tmp/aMule Downloads/Dos.mp4"
echo "{\"language\":\"es\",\"roots\":{\"$tmp/Peliculas\":\"Películas\",\"$tmp/aMule Downloads\":\"Películas\"},\"files\":{\"Películas\":[\"$tmp/Peliculas/Uno.mp4\",\"$tmp/aMule Downloads/Dos.mp4\"]}}" >&3
sleep .2
browse 1 |grep -q 'Películas.*eMule'
[[ "$(browse 1000000001)" == *Uno*'<TotalMatches>1</TotalMatches>'* ]]
[[ "$(browse 1000000002)" == *Dos*'<TotalMatches>1</TotalMatches>'* ]]
echo 'OK: each share has its own video'
