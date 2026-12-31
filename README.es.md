![Nautilus by kaoskinkae](Screenshots/Header.png)

[🇬🇧 English](README.md) · **🇪🇸 Español** · [🇫🇷 Français](README.fr.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇹 Português](README.pt.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 简体中文](README.zh-Hans.md)

# Nautilus 0.1.1

Comparte películas y series desde tu Mac con el televisor o el móvil por DLNA.

**En preparación** · Mac Intel · macOS 13+ · Python 3.9+

[![Nautilus 0.1.1 · Mac Intel · En preparación](Screenshots/Download-es.svg)](https://github.com/kaoskinkae/Nautilus/releases/download/v0.1.1/Nautilus-0.1.1-Intel.zip)

[Xcode](https://github.com/kaoskinkae/Nautilus/archive/refs/tags/v0.1.1.zip) · [Cambios](CHANGELOG.md) · [Informar de un error](https://github.com/kaoskinkae/Nautilus/issues/new) · [InsanelyMac](https://www.insanelymac.com/forum/)

**Código fuente** · macOS 13+ · Swift 5.9+ · Python 3.9+

`bash build.sh` · `python3 test_server.py`

Comparte carpetas solo en redes de confianza. La reproducción directa depende del dispositivo.

Servidor doméstico de películas y series para macOS 13 o posterior. Compila con Swift 5.9 o posterior mediante `bash build.sh`. El servidor necesita Python 3.9 o posterior. Ejecuta las pruebas con `python3 test_server.py`.

1. **Presentación** muestra la versión, el idioma y los créditos.
2. **Carpetas** permite añadir directorios de películas y series. Se conserva la estructura de subcarpetas y se incluyen los archivos de audio compatibles.
3. **Equipos** muestra los accesos recientes y las transferencias por dirección IP.
4. **Opciones → Servidor** permite iniciar y detener el servidor. Cerrar la ventana mantiene Nautilus en segundo plano. Para cerrarlo por completo, selecciona **Salir de Nautilus**.
5. **Formatos** muestra las extensiones de audio, vídeo y subtítulos. Guarda los subtítulos junto al vídeo con el mismo nombre, por ejemplo, `Serie.mkv` y `Serie.srt`.

Usa solo una red de confianza. Los equipos de tu subred pueden acceder a los archivos compartidos sin contraseña. La reproducción es directa y depende de los códecs del receptor. Falta verificar el descubrimiento y la reproducción en el televisor LG y el móvil.
