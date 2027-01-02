![Nautilus by kaoskinkae](Screenshots/Header.png)

[🇬🇧 English](README.md) · **🇪🇸 Español** · [🇫🇷 Français](README.fr.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇹 Português](README.pt.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 简体中文](README.zh-Hans.md)

# Nautilus 0.4.8

Comparte películas y series desde tu Mac con el televisor o el móvil por DLNA.

**Versión estable** · Mac Intel · macOS 13+

[![Nautilus 0.4.8 · Mac Intel · Versión estable](Screenshots/Download-es.svg)](https://github.com/kaoskinkae/Nautilus/releases/download/v0.4.8/Nautilus-0.4.8-Swift-Intel.zip)

[Xcode](https://github.com/kaoskinkae/Nautilus/archive/refs/tags/v0.4.8.zip) · [Cambios](CHANGELOG.md) · [Informar de un error](https://github.com/kaoskinkae/Nautilus/issues/new) · [InsanelyMac](https://www.insanelymac.com/forum/)

**Código fuente** · macOS 13+ · Swift 5.9+ · FFmpeg

`FFMPEG_PATH=/path/to/standalone/ffmpeg bash build.sh` · `bash test-engine.sh`

Comparte carpetas solo en redes de confianza. La reproducción directa depende del dispositivo.

Servidor doméstico de películas y series para macOS 13 o posterior. Compila con Swift 5.9 o posterior mediante `bash build.sh`. El motor DLNA está escrito en Swift. Para crear copias MP4 se incluye FFmpeg. Ejecuta las pruebas con `bash test-engine.sh`.

1. **Presentación** muestra la versión, el idioma y los créditos.
2. **Carpetas** permite añadir varias carpetas bajo Películas y elegir el intervalo de revisión en minutos. Se conserva la estructura de subcarpetas y se incluyen los archivos de audio compatibles.
3. **Equipos** muestra los accesos recientes y las transferencias por dirección IP.
4. **Opciones → Servidor** permite iniciar y detener el servidor. Cerrar la ventana mantiene Nautilus en segundo plano. Para cerrarlo por completo, selecciona **Salir de Nautilus**.
5. **Formatos** muestra las extensiones de audio, vídeo y subtítulos. Guarda los subtítulos junto al vídeo con el mismo nombre, por ejemplo, `Serie.mkv` y `Serie.srt`.

Usa solo una red de confianza. Los equipos de tu subred pueden acceder a los archivos compartidos sin contraseña. La reproducción puede ser directa o con conversión. Pruebas de red con 8player y LG webOS. La compatibilidad depende del dispositivo.

### Carátulas
Activa **Opciones → Servidor → Carátulas de películas y series en Internet** para buscar títulos en Cinemeta. El nombre del archivo se usa para deducir el título. Los vídeos y sus rutas no se suben. Las portadas de MetaHub se guardan en la caché del Mac. Si hay varias coincidencias, añade el año al nombre o coloca una imagen con el mismo nombre que el vídeo y extensión JPG o PNG. Las imágenes locales tienen prioridad. El reproductor DLNA decide si muestra la carátula.

### Actualización y servicio opcional
Desde la 0.4.1 o anterior, sustituye la aplicación en Aplicaciones y reinicia el Mac una vez si usas el servicio. A partir de la 0.4.2, Nautilus busca e instala actualizaciones firmadas cada día mientras la aplicación está abierta. Puedes desactivarlo en Opciones.

En **Equipos → ⓘ** puedes elegir el perfil de cada IP. Original permite saltos por bytes salvo en televisores LG reconocidos, que reciben vídeo 16:9 con recorte centrado si es necesario. Compatible conserva vídeo H.264 compatible cuando es posible. El perfil 720p limita la resolución. La reproducción rápida con imagen y sin sonido a 2×, 4× y 8× requiere que el reproductor envíe las órdenes DLNA de velocidad y tiempo. Algunos mandos solo permiten saltos. El indicador de búfer mide la reserva del Mac.

Para compartir antes de iniciar sesión, configura las carpetas, sal de Nautilus y ejecuta `bash install-service.sh` desde la carpeta del instalador descargado. Requiere autorización de administrador. El servicio se ejecuta con el usuario que lo instala. El disco debe estar desbloqueado y las carpetas accesibles. Utiliza una red de confianza porque los equipos de la subred pueden acceder a los vídeos compartidos sin contraseña incluso con la sesión cerrada.

Con el servicio instalado, salir de la aplicación deja DLNA activo. Detener servidor pausa el acceso hasta el próximo inicio del servidor o del Mac. Para retirar el servicio, sal de Nautilus y ejecuta `bash install-service.sh remove`.
