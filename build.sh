#!/bin/bash
set -eu
cd "$(dirname "$0")"
swift build -c release
app="${APP_PATH:-Nautilus.app}/Contents"
mkdir -p "$app"/{MacOS,Resources} .build/Nautilus.iconset
cp .build/release/Nautilus "$app/MacOS/"
cp Nautilus.jpg Codex.png DLNA.png Intel.png GitHub.png server.py "$app/Resources/"
sips -c 728 728 -s format png Nautilus.jpg --out .build/dlna-icon.png >/dev/null
for n in 48 120 256 512; do
 sips -s format png -Z "$n" .build/dlna-icon.png --out "$app/Resources/nautilus-$n.png" >/dev/null
done
for n in 16 32 128 256 512; do
 for scale in 1 2; do
 suffix=""
 if [ "$scale" = 2 ]; then suffix=@2x; fi
 sips -s format png -Z $((n*scale)) Nautilus.jpg --out ".build/Nautilus.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns .build/Nautilus.iconset -o "$app/Resources/Nautilus.icns"
cp Info.plist "$app/"
plutil -insert BuildDate -string "$(date +%d/%m/%Y)" "$app/Info.plist"
codesign --force --sign - "${APP_PATH:-Nautilus.app}"
