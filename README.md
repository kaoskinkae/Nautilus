![Nautilus by kaoskinkae](Screenshots/Header.png)

**🇬🇧 English** · [🇪🇸 Español](README.es.md) · [🇫🇷 Français](README.fr.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇹 Português](README.pt.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 简体中文](README.zh-Hans.md)

# Nautilus 0.4.8

Stream movies and TV shows from your Mac to your TV or phone over DLNA.

**Stable release** · Mac Intel · macOS 13+

[![Nautilus 0.4.8 · Mac Intel · Stable release](Screenshots/Download-en.svg)](https://github.com/kaoskinkae/Nautilus/releases/download/v0.4.8/Nautilus-0.4.8-Swift-Intel.zip)

[Xcode](https://github.com/kaoskinkae/Nautilus/archive/refs/tags/v0.4.8.zip) · [Changelog](CHANGELOG.md) · [Report a bug](https://github.com/kaoskinkae/Nautilus/issues/new) · [InsanelyMac](https://www.insanelymac.com/forum/)

**Source code** · macOS 13+ · Swift 5.9+ · FFmpeg

`FFMPEG_PATH=/path/to/standalone/ffmpeg bash build.sh` · `bash test-engine.sh`

Share folders only on trusted networks. Direct playback depends on your device.

Build with Swift 5.9+ on macOS 13+ using `bash build.sh`. The Swift DLNA engine runs natively. FFmpeg is bundled for MP4 conversion. Run `bash test-engine.sh` for the local integration test.

Direct playback or transcoding. Files are shared without passwords on the local subnet, including supported audio files in selected folders. Start the server in Opciones → Servidor. Closing the window keeps the server running. Devices appear through discovery or recent requests. Network discovery tested with 8player and LG webOS. Codec support depends on the client.

### Posters
Enable online posters under server options to look up titles inferred from filenames on Cinemeta. Video files and full paths stay on your Mac. MetaHub posters are cached locally. For ambiguous titles, include the year or add a matching JPG or PNG next to the video. Local artwork takes priority. Display depends on the DLNA player.

### Updating and optional system service
Upgrading from 0.4.1 or earlier requires replacing the app manually and restarting the Mac once if using the system service. Starting with 0.4.2, the running app checks daily for signed updates. Automatic updates can be disabled in Options.

Under Devices → ⓘ, choose the playback profile per IP. Original supports byte seeking. Compatible can preserve H.264 video. The 720p profile limits resolution. Silent forward and reverse previews at 2×, 4× and 8× require a player that sends DLNA speed and time requests. The buffer gauge measures data queued on the Mac.

For pre-login operation, configure folders first and quit the app. Download the optional install-service.sh release asset, then run `bash install-service.sh` from its directory. Administrator approval is required. The service runs as the installing user and needs unlocked volumes and readable folders. Use only on trusted networks. Shared media remains accessible without authentication to local subnet clients after logout. Stop Server pauses access until restarted. Quit the app and run `bash install-service.sh remove` to uninstall the service.
