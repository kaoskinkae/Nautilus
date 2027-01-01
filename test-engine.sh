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
browse() {
 curl --noproxy '*' -fsS --max-time 5 "$base/ContentDirectory" -d "<s:Envelope xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:Browse xmlns:u='urn:schemas-upnp-org:service:ContentDirectory:1'><ObjectID>$1</ObjectID></u:Browse></s:Body></s:Envelope>"
}
get device.xml |grep -q Nautilus
get ContentDirectory.xml |grep -q Browse
browse 0 |grep -q Películas
browse 1 |grep -q TV
browse 2 |grep -q 'A &amp;amp; B'
get video/3 |cmp - "$file"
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
