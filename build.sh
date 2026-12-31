#!/bin/bash
set -eu
cd "$(dirname "$0")"
swift build -c release
app=Nautilus.app/Contents
mkdir -p "$app"/{MacOS,Resources} .build/Nautilus.iconset
cp .build/release/Nautilus "$app/MacOS/"
cp Nautilus.jpg Codex.png server.py "$app/Resources/"
for n in 16 32 128 256 512; do
 for scale in 1 2; do
 suffix=""
 if [ "$scale" = 2 ]; then suffix=@2x; fi
 sips -s format png -Z $((n*scale)) Nautilus.jpg --out ".build/Nautilus.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns .build/Nautilus.iconset -o "$app/Resources/Nautilus.icns"
cp Info.plist "$app/"
codesign --force --sign - Nautilus.app
