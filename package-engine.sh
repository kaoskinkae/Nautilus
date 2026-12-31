#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [ ! -x .build/tools/bin/pyinstaller ]; then
    python3 -m venv .build/tools
    .build/tools/bin/python -m pip install pyinstaller==6.22.3 imageio-ffmpeg==0.8.2
fi
.build/tools/bin/pyinstaller -y --name NautilusEngine --onedir --specpath .build --distpath .build/runtime --workpath .build/freeze --exclude-module tkinter "$PWD/server.py"
cp .build/tools/lib/python*/site-packages/imageio_ffmpeg/binaries/ffmpeg-macos-* .build/runtime/ffmpeg
codesign --force --sign - .build/runtime/ffmpeg
