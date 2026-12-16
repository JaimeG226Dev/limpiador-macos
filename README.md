<p align="center">
  <img src="docs/icono.png" width="110" alt="Icono de Limpiador">
</p>

<h1 align="center">Limpiador</h1>

<p align="center">
  Libera espacio en tu Mac sin estropear nada.<br>
  Limpia cachés, registros, datos de desarrollo, descargas sin usar y restos de apps desinstaladas, encuentra archivos grandes y duplicados, y desinstala apps con todos sus restos.
</p>

<p align="center">
  <img src="docs/resumen.png" width="640" alt="Resumen">
</p>
<p align="center">
  <img src="docs/limpieza.png" width="420" alt="Limpieza">
  <img src="docs/desinstalador.png" width="420" alt="Desinstalador">
</p>

## Características

- **Resumen**: espacio del disco y un análisis de un clic. Analizar no borra nada.
- **Limpieza**:
  - **Cachés de apps**: archivos temporales que las apps vuelven a crear.
  - **Registros e informes de fallos**.
  - **Desarrollo**: datos derivados de Xcode, soporte de dispositivos, cachés del simulador, npm y Gradle.
  - **Restos de apps desinstaladas**: cachés, preferencias, contenedores y otros datos que dejaron apps que ya no están en tu Mac.
  - **Instaladores** (`.dmg`, `.pkg`) olvidados en Descargas.
  - **Descargas sin usar**: lo que no abres desde hace más de 3 meses (puedes cambiarlo a 1, 6 o 12 meses en Ajustes) y las descargas incompletas que se quedaron a medias.
  - **Papelera**: tamaño y botón para vaciarla.
- **Archivos grandes**: busca en tu carpeta personal los archivos de más de 500 MB (o del tamaño que elijas) y filtra por tipo y tiempo sin usar. Nada se marca por defecto.
- **Duplicados**: encuentra archivos idénticos aunque tengan otro nombre y muestra la ruta de cada copia. Solo cuenta como duplicado lo que tiene exactamente el mismo contenido (mismo tamaño y misma huella SHA-256 de todo el archivo). Filtra por tamaño y tipo, y con *Marcar copias* marca todas menos la más antigua.
- **Desinstalador**: elimina una app junto con sus preferencias, cachés, contenedores, registros y otros restos.

<p align="center">
  <img src="docs/grandes.png" width="640" alt="Archivos grandes">
</p>
<p align="center">
  <img src="docs/duplicados.png" width="640" alt="Duplicados">
</p>

## Seguridad: cómo evita estropear nada

Limpiador está diseñado para ser conservador:

- **Todo va a la Papelera** por defecto. Si te arrepientes, puedes recuperarlo con *Volver a colocar*. En Ajustes puedes elegir borrar las cachés y los registros de forma definitiva.
- **Nunca toca el sistema.** Solo trabaja en tu carpeta personal y nunca en `/System`, `/Library`, `/usr` ni similares. Tampoco toca ninguna caché ni ninguna app de Apple (`com.apple.*`).
- **Lista cerrada de carpetas.** Cada tipo de limpieza solo puede actuar en sus propias carpetas. Un filtro de seguridad vuelve a comprobar cada ruta justo antes de eliminarla.
- **Respeta las apps abiertas.** Omite sus cachés y lo vuelve a comprobar justo antes de limpiar. Xcode y el simulador deben estar cerrados para limpiar sus datos.
- **Vacía las carpetas, no las borra.** En cachés y registros elimina el contenido pero conserva la carpeta, como esperan las apps.
- **No sigue enlaces simbólicos**: si encuentra uno, elimina el enlace y nunca su destino.
- **Descargas sin usar**: solo mira lo que está suelto en Descargas y nunca se marca por defecto. En las carpetas tiene en cuenta todo lo que hay dentro: si has usado algo de su interior, no se propone.
- **Restos de apps desinstaladas**: solo propone elementos cuyo nombre es el identificador de una app (como `com.empresa.app`) que no está instalada en ningún sitio ni abierta. Si tienes otra app del mismo fabricante, no toca sus datos. Las cachés y el estado de ventanas se marcan; las preferencias, los contenedores y el soporte de apps, que pueden guardar tus datos, se muestran sin marcar. Justo antes de limpiar vuelve a comprobar que la app no se ha reinstalado.
- **Archivos grandes**: no entra en la Biblioteca, ni en carpetas ocultas, ni dentro de paquetes como la fototeca de Fotos o las apps.
- **Duplicados**: siempre se conserva al menos una copia de cada archivo; no se puede marcar la última. Justo antes de eliminar, comprueba que la copia no ha cambiado desde el análisis y que queda otra intacta. No cuenta los enlaces duros como copias (borrarlos no libera espacio) ni lee archivos de iCloud sin descargar, para no descargarlos.
- **Desinstalador**: los restos encontrados solo por el nombre de la app se muestran sin marcar para que los revises. Las carpetas compartidas por varias apps de un mismo fabricante nunca se proponen.
- **Nada se borra sin confirmación.**

## Instalación

Requisitos: **macOS 15 Sequoia o posterior**.

1. Descarga **`Limpiador.dmg`** desde la página de [**Releases**](../../releases/latest).
2. Abre el `.dmg` y arrastra **Limpiador** a **Aplicaciones**.
3. Abre la app.

### «No se puede abrir porque Apple no puede comprobarla»

La app es gratuita y no está firmada con un certificado de pago de Apple. Para abrirla:

- **Opción 1:** intenta abrirla una vez. Luego ve a **Ajustes del Sistema → Privacidad y seguridad** y pulsa **«Abrir igualmente»**.
- **Opción 2 (Terminal):**
  ```bash
  xattr -dr com.apple.quarantine /Applications/Limpiador.app
  ```

### Permisos

- Al buscar archivos grandes o duplicados, macOS te pedirá permiso para ver **Escritorio, Documentos y Descargas**.
- Para **vaciar la Papelera** y para eliminar apps instaladas por el sistema, Limpiador usa el **Finder**. macOS pedirá permiso la primera vez y el Finder te pedirá la contraseña si hace falta.
- Para ver el **tamaño de la Papelera**, da a Limpiador **Acceso total al disco** en *Ajustes del Sistema → Privacidad y seguridad*. Es opcional.

## Compilar desde el código

Abre `Limpiador.xcodeproj` con **Xcode 16 o posterior** y pulsa **▶︎ Run**.

```
Limpiador/Core/Safety.swift        Filtro de seguridad, eliminación y utilidades
Limpiador/Core/Junk.swift          Análisis de cachés, registros, desarrollo, restos de apps y descargas
Limpiador/Core/LargeFiles.swift    Búsqueda de archivos grandes
Limpiador/Core/Duplicates.swift    Búsqueda de duplicados exactos
Limpiador/Core/Uninstaller.swift   Lista de apps y búsqueda de restos
Limpiador/Views/                   Interfaz SwiftUI
```

En la configuración *Debug*, `Limpiador -selftest` comprueba las reglas de seguridad y muestra lo que se limpiaría sin borrar nada.

## Licencia

[MIT](LICENSE). Se ofrece «tal cual», sin garantía de ningún tipo.
