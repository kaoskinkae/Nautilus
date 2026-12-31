<p align="center"><img src="Nautilus.jpg" width="220" alt="Nautilus"></p>
<h1 align="center">Nautilus</h1>
<p align="center">Created by <strong>kaoskinkae</strong> · Coding assistance by Codex</p>

[English](README.md) · [Español](README.es.md)

A small macOS app for sharing movies and TV series over a trusted home network. Choose folders, start the server and browse from a UPnP AV player.

### Developer preview 0.1

Build with Swift 5.9+ on macOS 13+ using `bash build.sh`. Install Python 3.9+ for the server. Run `python3 test_server.py` for the local integration test.

Direct playback only. Files are shared without passwords on the local subnet, including supported audio files in selected folders. Device activity is based on requests. Discovery and playback on physical TVs and phones still need verification.
