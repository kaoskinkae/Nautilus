#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [ ! -x .build/runtime/NautilusEngine/NautilusEngine ] || [ server.py -nt .build/runtime/NautilusEngine/NautilusEngine ] || [ streaming.py -nt .build/runtime/NautilusEngine/NautilusEngine ]; then
 bash package-engine.sh
fi
swift build -c release
app="${APP_PATH:-Nautilus.app}/Contents"
mkdir -p "$app"/{MacOS,Resources} .build/Nautilus.iconset
cp .build/release/Nautilus "$app/MacOS/"
ditto .build/runtime "$app/Resources/Runtime"
cp Nautilus.jpg Codex.png DLNA.png Intel.png GitHub.png "$app/Resources/"
sips -c 868 868 -s format png Nautilus.jpg --out .build/mac-icon.png >/dev/null
for n in 48 120 256 512; do
 sips -s format png -Z "$n" Shell.png --out "$app/Resources/shell-$n.png" >/dev/null
done
for n in 16 32 128 256 512; do
 for scale in 1 2; do
 suffix=""
 if [ "$scale" = 2 ]; then suffix=@2x; fi
 sips -s format png -Z $((n*scale)) .build/mac-icon.png --out ".build/Nautilus.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
 done
done
iconutil -c icns .build/Nautilus.iconset -o "$app/Resources/Nautilus.icns"
cp Info.plist "$app/"
plutil -insert BuildDate -string "$(date +%d/%m/%Y)" "$app/Info.plist"
codesign --force --sign - "${APP_PATH:-Nautilus.app}"
