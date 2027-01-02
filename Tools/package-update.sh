#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Nautilus.app/Contents/Info.plist)
bin=.build/artifacts/sparkle/Sparkle/bin
account=com.kaoskinkae.Nautilus
out=$(mktemp -d .build/channel.XXXXXXXX)
zip="Nautilus-$version-Swift-Intel.zip"
codesign --verify --deep --strict Nautilus.app
test "$("$bin/generate_keys" --account "$account" -p)" = "$(plutil -extract SUPublicEDKey raw Nautilus.app/Contents/Info.plist)"
ditto -c -k --keepParent Nautilus.app "$out/$zip"
unzip -tq "$out/$zip"
if [[ -n "${1:-}" ]]; then cp "$1" "$out/${zip%.zip}.html"; fi
"$bin/generate_appcast" --account "$account" --embed-release-notes --download-url-prefix "https://github.com/kaoskinkae/Nautilus/releases/download/v$version/" "$out"
xmllint --noout "$out/appcast.xml"
sig=$(xmllint --xpath 'string(//enclosure/@*[local-name()="edSignature"])' "$out/appcast.xml")
test -n "$sig"
"$bin/sign_update" --account "$account" --verify "$out/$zip" "$sig"
echo "$out"
