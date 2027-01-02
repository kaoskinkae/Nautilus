# Nautilus 0.4.8 — Intel

- **Búfer por televisor**. Nautilus recuerda localmente si se vacía la cola de envío durante reproducciones largas y ajusta la reserva inicial de cada televisor reconocido. El perfil depende de la dirección IP y del reproductor.
- **Audio en español**. En los vídeos procesados por el servidor, incluido el perfil LG, se prioriza el audio etiquetado en español. En reproducción directa el dispositivo sigue eligiendo la pista.
- **Carpetas**. El catálogo se actualiza al añadir, renombrar o retirar archivos, también en subcarpetas y con el servicio sin sesión. Se mantiene la revisión periódica. Algunos televisores necesitan volver a abrir la carpeta para ver los cambios.

Mac Intel · macOS 13 o posterior · Actualización firmada con Sparkle · Aplicación con firma local sin notarización.

# Nautilus 0.4.7 — Intel

- **Búfer adaptativo**. Nautilus usa el tamaño y la duración de cada película para ajustar la reserva de lectura entre 16 y 32 MiB por reproducción. Si falta la duración, se guía por la velocidad observada. Al convertir vídeo tiene en cuenta el límite del codificador.
- **Recuperación de red**. El servidor espera durante los cortes y vuelve a anunciarse al recuperar la red. Si cambia la dirección IP de forma estable, el supervisor reinicia el motor.

Si el reproductor pierde la conexión, puede ser necesario volver a abrir la película.

Mac Intel · macOS 13 o posterior · Actualización firmada con Sparkle · Aplicación con firma local sin notarización.

# Nautilus 0.4.6 — Intel

- **Equipos → Datos** muestra un dispositivo por pantalla cuando hay varios reproduciendo. Las flechas permiten cambiar de equipo y el botón de cuadrícula recupera la vista conjunta. Con un solo equipo se ocultan las flechas.
- El servidor reconoce las variantes webOS y Web0S del reproductor LG. Para estos televisores, el catálogo ofrece vídeo 16:9 incluso con el perfil Original. Si la proporción difiere, Nautilus convierte el vídeo y recorta los bordes de forma centrada sin deformarlo. La conversión puede aumentar el uso de CPU.
- El ajuste se aplica también al avance y retroceso compatibles. El móvil conserva su configuración y el archivo en disco permanece intacto.

Vuelve a abrir el catálogo del LG tras actualizar. El servidor no elimina franjas negras que ya formen parte de una imagen 16:9.

Mac Intel · macOS 13 o posterior · Actualización firmada con Sparkle · Aplicación con firma local sin notarización.

# Nautilus 0.4.5 — Intel

## Carpetas y actividad por dispositivo

- En **Equipos → Datos**, cada dispositivo tiene sus propios indicadores animados de velocidad y búfer del Mac. Si hay varias transferencias, puedes ampliar los detalles de cada equipo.
- La ventana mide 740 × 472 puntos. Se conservan las cinco pestañas principales.
- En el televisor y el móvil, **Carpetas** reúne las ubicaciones compartidas aunque estén vacías. El nombre de la entrada se adapta a los ocho idiomas de Nautilus.
- «Peliculas» y «aMule Downloads» aparecen como «Películas» y «eMule» en DLNA. Los nombres en disco se mantienen.

Los indicadores muestran la reserva del servidor y el tiempo de transferencia. El reproductor controla la posición de la película y su propio búfer.

Mac Intel · macOS 13 o posterior · Actualización firmada con Sparkle · Aplicación con firma local sin notarización.

# Nautilus 0.4.4 — Intel

## Vigilante DLNA y búfer predictivo

- Si fallan los anuncios SSDP, Nautilus intenta recuperar el descubrimiento sin cerrar el servidor de vídeo. Los reintentos se espacian hasta 32 segundos.
- La pérdida de eco local solo activa la recuperación en redes donde se había recibido antes.
- El búfer prevé cuándo se agotará la reserva según la velocidad de consumo y las demoras de lectura. Mantiene entre 16 y 32 MiB por transferencia con lectura anticipada.
- Se mantienen las cinco pestañas y el control de reanudación del televisor.

Si usas el servicio previo al inicio de sesión con un motor anterior a 0.4.2, reinicia el Mac una vez después de actualizar para cargar el motor nuevo.

Mac Intel · macOS 13 o posterior · Actualización firmada con Sparkle · Firma local sin notarización.

# Nautilus 0.4.3 — Intel

- El búfer del servidor adapta su reserva a las fluctuaciones de velocidad y las esperas de lectura, entre 16 y 32 MiB.
- Carpetas distingue errores de lectura de posibles incompatibilidades de vídeo, contenedor o audio en LG.
- El motor comprueba HTTP cada 30 segundos. Tras tres fallos consecutivos, solicita el reinicio cuando no hay peticiones activas y respeta la pausa manual.
- Equipos identifica más familias de televisores y muestra el número de modelo cuando lo comunica el dispositivo.

La reanudación sigue a cargo del televisor. Las pruebas locales no sustituyen una prueba de reproducción en cada modelo.

Si usas la primera compilación de 0.4.2 (13), sustituye la aplicación manualmente una vez. La compilación corregida (14) puede detectar esta actualización desde Presentación. Si el servicio de sistema sigue ejecutando un motor anterior a 0.4.2, reinicia el Mac al terminar la reproducción.

Mac Intel · macOS 13 o posterior · Actualización firmada con Sparkle · Aplicación con firma local sin notarización.

# Nautilus 0.4.2 — Intel

- Revisión de la misma versión. Se corrige el inicio de Sparkle, se verifica el ZIP antes de extraerlo y se muestra el resultado de la comprobación manual. Quienes instalaron la primera 0.4.2 deben sustituirla manualmente una vez.

## Actualizaciones automáticas con Sparkle

- Búsqueda diaria de versiones estables con Nautilus abierto, también con la ventana oculta.
- Verificación de las firmas del catálogo y del ZIP. Control de actualización automática en Opciones y búsqueda manual en Presentación.
- El reinicio automático se aplaza si la aplicación detecta transferencias. El servicio nuevo recarga futuras versiones cuando se liberan las conexiones HTTP.

**Primera instalación desde 0.4.1 o anterior**. Descarga el ZIP, sal de Nautilus y sustituye la aplicación en Aplicaciones. Si tienes el servicio previo al inicio de sesión, reinicia el Mac una vez al terminar de reproducir. El servicio por sí solo no busca actualizaciones.

Mac Intel · macOS 13 o posterior · Aplicación con firma local sin notarización.

# Nautilus 0.4.1 — Intel

## Historial DLNA en Equipos

- Consulta los últimos 30 días de transferencias locales, incluso cuando la ventana estaba cerrada y el motor seguía activo.
- Revisa el archivo, la IP, el reproductor, el modo de envío, los rangos, las esperas y los errores registrados.
- Compara la velocidad y el búfer del servidor con los eventos de pantalla y reposo disponibles en macOS.
- Exporta las transferencias en JSON. El archivo incluye títulos e IP locales.

Cada fila representa una petición. Una pausa o un cierre de conexión no demuestra un corte en pantalla. El historial comienza con el motor 0.4.1. La vista de historial está en español.

Mac Intel · macOS 13 o posterior · Firma local sin notarización. Descarga el ZIP de Nautilus. El instalador del servicio previo al inicio de sesión es opcional.

# Nautilus 0.4.0 — Intel

- Optional macOS system service with startup before login, background library refresh and recovery after network changes.
- LG profiles by IP, live throughput and last observed transfer stall.
- Stream copy for compatible H.264 and AAC tracks, plus 720p conversion.
- Byte and time seeking, duration metadata and silent forward/reverse previews for supported players.

Tested local seeking, frame order, service recovery, HTTP, SSDP and LG discovery. Remote-control playback and startup on a cold boot still need confirmation.

# Nautilus 0.3.4 — Intel

- Add optional online movie and series posters from Cinemeta and MetaHub. Prefer local artwork and fall back to a video frame.
- Include 0.3.2 and 0.3.3 changes: LG resource ordering, file extensions, 16–32 MiB buffering and video checks with reversible hiding.
- Live conversion still does not support seeking. LG playback and artwork display require device testing.

# Nautilus 0.3.1 — Intel

- Adapt read-ahead between 4 and 32 MiB per buffered stream.
- Offer live H.264/AAC conversion for AVI and WebM, with direct and forced modes. Try VideoToolbox first and fall back to software encoding at startup.
- Enlarge the Dock icon and remove the double border.

Live conversion does not support seeking. Use direct playback or create an MP4 copy to seek. Playback on LG and 8player still needs confirmation.

# Nautilus 0.3.0 — Intel

- Replaced the Python server with a native Swift DLNA engine. The app no longer includes or requires Python.
- Retained buffered video streaming, seeking, external subtitles, device discovery and FFmpeg for manual MP4 conversion.
- Verified local streaming, byte ranges, library refresh and isolated HTTP/SSDP diagnostics. Playback on LG TVs and 8player still needs confirmation.

# Nautilus 0.2.0 — Intel

- Run the DLNA server without installing Python separately.
- Buffer up to 16 MiB per buffered stream and show buffer activity.
- Diagnose DLNA connectivity and optionally prevent sleep during playback.
- Create compatible MP4 copies with bundled FFmpeg while keeping the original.
- Refresh the server artwork and shared folder controls.

Playback on LG and 8player is still being verified. Incomplete downloads may appear in the library before they are playable.

# Nautilus 0.1.3 — Stable · Intel

- Serve a 512 × 512 PNG from the original artwork for 8player.
- Offer 512, 256, 120 and 48 pixel icons to other UPnP clients.

# Nautilus 0.1.2 — Intel preview

- Single Películas library, configurable refresh interval and new video counts.
- Four folder rows and six device rows with connection details and editable aliases.
- Improved SSDP announcements, preferred HTTP port 8896 and three sizes of server icon.
- GitHub release history, optional update checks at launch and manual ZIP downloads.
- Run python3 test_discovery.py on a trusted LAN for a temporary synthetic streaming test.

# Nautilus 0.1.1 — Intel preview

- Keep serving files with the window closed. Reopen Nautilus from Finder to manage or quit it.
- Refresh shared folders every 5, 10 or 15 minutes without restarting the server.
- Discover UPnP AV devices and assign local names.
- Choose automatic, light, dark or Glass appearance.
- Serve matching SRT, VTT, ASS and SSA sidecar files. Playback depends on the receiver.

# Nautilus 0.1 — Developer preview

- Five-tab macOS interface with folder selection and device activity.
- UPnP discovery, folder browsing and direct HTTP streaming with range requests.
- Playback on LG TVs and phones still requires device testing.
