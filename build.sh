#!/bin/bash
set -eu
cd "$(dirname "$0")"
swift build -c release
dest="${APP_PATH:-Nautilus.app}"
[[ "$dest" == *.app ]] || exit 1
stage=$(mktemp -d .build/package.XXXXXXXX)
app="$stage/Nautilus.app/Contents"
mkdir -p "$app"/{MacOS,Resources} .build/Nautilus.iconset
cp .build/release/Nautilus "$app/MacOS/"
mkdir -p "$app/Frameworks"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$app/Frameworks/Sparkle.framework"
ffmpeg="${FFMPEG_PATH:-.build/media/ffmpeg}"
if [ ! -x "$ffmpeg" ]; then echo "Set FFMPEG_PATH to a standalone FFmpeg executable" >&2; exit 1; fi
mkdir -p "$app/Resources/Runtime"
cp .build/release/NautilusEngine "$app/Resources/Runtime/"
cp "$ffmpeg" "$app/Resources/Runtime/ffmpeg"
cp Nautilus.jpg Codex.png DLNA.png Intel.png GitHub.png "$app/Resources/"
swift Tools/Icon.swift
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
codesign --force --sign - "$stage/Nautilus.app"
codesign --verify --deep --strict "$stage/Nautilus.app"
mkdir -p "$(dirname "$dest")"
if [ -e "$dest" ]; then mv "$dest" "$stage/previous.app"; fi
mv "$stage/Nautilus.app" "$dest" || { if [ -e "$stage/previous.app" ]; then mv "$stage/previous.app" "$dest"; fi; exit 1; }
