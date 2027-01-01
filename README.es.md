![Nautilus by kaoskinkae](Screenshots/Header.png)

[🇬🇧 English](README.md) · **🇪🇸 Español** · [🇫🇷 Français](README.fr.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇹 Português](README.pt.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 简体中文](README.zh-Hans.md)

# Nautilus 0.3.4

Comparte películas y series desde tu Mac con el televisor o el móvil por DLNA.

**Versión estable** · Mac Intel · macOS 13+

[![Nautilus 0.3.4 · Mac Intel · Versión estable](Screenshots/Download-es.svg)](https://github.com/kaoskinkae/Nautilus/releases/download/v0.3.4/Nautilus-0.3.4-Swift-Intel.zip)

[Xcode](https://github.com/kaoskinkae/Nautilus/archive/refs/tags/v0.3.4.zip) · [Cambios](CHANGELOG.md) · [Informar de un error](https://github.com/kaoskinkae/Nautilus/issues/new) · [InsanelyMac](https://www.insanelymac.com/forum/)

**Código fuente** · macOS 13+ · Swift 5.9+ · FFmpeg

`FFMPEG_PATH=/path/to/standalone/ffmpeg bash build.sh` · `bash test-engine.sh`

Comparte carpetas solo en redes de confianza. La reproducción directa depende del dispositivo.

Servidor doméstico de películas y series para macOS 13 o posterior. Compila con Swift 5.9 o posterior mediante `bash build.sh`. El motor DLNA está escrito en Swift. Para crear copias MP4 se incluye FFmpeg. Ejecuta las pruebas con `bash test-engine.sh`.

1. **Presentación** muestra la versión, el idioma y los créditos.
2. **Carpetas** permite añadir varias carpetas bajo Películas y elegir el intervalo de revisión en minutos. Se conserva la estructura de subcarpetas y se incluyen los archivos de audio compatibles.
3. **Equipos** muestra los accesos recientes y las transferencias por dirección IP.
4. **Opciones → Servidor** permite iniciar y detener el servidor. Cerrar la ventana mantiene Nautilus en segundo plano. Para cerrarlo por completo, selecciona **Salir de Nautilus**.
5. **Formatos** muestra las extensiones de audio, vídeo y subtítulos. Guarda los subtítulos junto al vídeo con el mismo nombre, por ejemplo, `Serie.mkv` y `Serie.srt`.

Usa solo una red de confianza. Los equipos de tu subred pueden acceder a los archivos compartidos sin contraseña. La reproducción es directa y depende de los códecs del receptor. Pruebas de red con 8player y LG webOS. La compatibilidad depende del dispositivo.

### Carátulas
Activa **Opciones → Servidor → Carátulas de películas y series en Internet** para buscar títulos en Cinemeta. El nombre del archivo se usa para deducir el título. Los vídeos y sus rutas no se suben. Las portadas de MetaHub se guardan en la caché del Mac. Si hay varias coincidencias, añade el año al nombre o coloca una imagen con el mismo nombre que el vídeo y extensión JPG o PNG. Las imágenes locales tienen prioridad. El reproductor DLNA decide si muestra la carátula.
