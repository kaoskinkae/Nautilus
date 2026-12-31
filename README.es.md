<p align="center"><img src="Nautilus.jpg" width="220" alt="Nautilus"></p>
<h1 align="center">Nautilus</h1>
<p align="center">Creado por <strong>kaoskinkae</strong> · Asistencia de programación de Codex</p>

[English](README.md) · [Español](README.es.md)

### Versión de desarrollo 0.1

Servidor doméstico de películas y series para macOS 13 o posterior. Compila con Swift 5.9 o posterior mediante `bash build.sh`. El servidor necesita Python 3.9 o posterior. Ejecuta las pruebas con `python3 test_server.py`.

1. **Presentación** permite iniciar y detener el servidor.
2. **Carpetas** permite añadir directorios de películas y series. Se conserva la estructura de subcarpetas y se incluyen los archivos de audio compatibles.
3. **Equipos** muestra los accesos recientes y las transferencias por dirección IP.
4. **Opciones** permite cambiar el nombre y abrir la aplicación al iniciar sesión.
5. **Formatos** muestra las extensiones de audio y vídeo reconocidas.

Usa solo una red de confianza. Los equipos de tu subred pueden acceder a los archivos compartidos sin contraseña. La reproducción es directa y depende de los códecs del receptor. Falta verificar el descubrimiento y la reproducción en el televisor LG y el móvil.
