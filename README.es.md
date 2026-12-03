<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Instalación con un comando

Cierre la aplicación. Sin herramientas adicionales. Descarga Stable, verifica, instala, crea un acceso directo y abre la aplicación. Confirme los permisos de macOS.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Copia en Mac. Pega en Windows. Y al revés.**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Guarda y reutiliza texto, imágenes, referencias a archivos y contenido enriquecido. Swift/AppKit/SwiftUI en Mac y C++/Win32 en Windows, sin Electron ni .NET.


## Un portapapeles para macOS y Windows

¿Quieres pegar en tu PC un enlace que acabas de copiar en el Mac? ¿O utilizar en el Mac una captura de pantalla de Windows? Open Clipboard Pro guarda el historial del portapapeles y sincroniza el contenido nuevo por la red local. Puedes compartir texto, imágenes y archivos pequeños sin subirlos a la nube ni enviarte mensajes.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> **[v0.2.7 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)** — v0.2.7 estable disponible. Ocho idiomas principales; algunos mensajes siguen en inglés. CI de ambas plataformas superada; faltan pruebas de Word/Craft y LAN en dispositivos reales.

## Sincronización multiplataforma

Empareja dos equipos una vez con un código de seis dígitos en una red Wi-Fi/LAN de confianza. Reconexión automática al reiniciar la aplicación y transferencia bidireccional de nuevo contenido.

| Contenido | Transferencia |
|---|---|
| Texto, enlaces, código | Texto simple hasta 1 MiB codificado |
| Imágenes | PNG, conversión de mapas de bits compatibles |
| Archivos pequeños | Archivos reales guardados localmente al recibir |
| Archivos grandes | No se envían por encima del límite; envío bajo demanda previsto |
| Historial anterior | No se replica todo; favoritos de texto en el emparejamiento inicial |

**Límite automático:** 5 MiB por defecto; entrada manual sin el antiguo máximo de 20 MB. `0` elimina el umbral del usuario. Límite técnico negociado según RAM y equipo remoto: hasta 1.024 MiB por paquete (64 bits), 64 MiB (Windows x86). Actualice ambos equipos; transferencia bajo demanda aún no disponible.

### Conexión en cuatro pasos

1. Conecta ambos equipos a la misma LAN privada y abre la aplicación.
2. Mac: Ajustes → Datos → Permitir emparejar; Windows: menú → Wi-Fi / LAN.
3. Busca el dispositivo o introduce su IP privada, introduce el código y confirma en el anfitrión.
4. Con Sync conectado, copia y pega. Pausar la captura pausa la transferencia; olvida el dispositivo en ambos extremos para revocar.

**Privacidad:** conexión directa sin cuenta ni intermediario, código válido dos minutos, intentos limitados, secreto de confianza de 256 bits y sesiones AES-GCM. Protocolo experimental sin auditoría independiente; no expongas los puertos a Internet.

**Alcance actual:** una pareja, LAN IPv4 privada, cola RAM limitada. Sin Internet, múltiples dispositivos ni envío de archivos grandes bajo demanda. Latencia real aún no medida.

### Historial y personalización

Búsqueda aproximada, selección múltiple y pegado de texto/imágenes, fijados, favoritos, cola, notas flotantes, atajos, borrado múltiple, 50 temas sonoros (250 efectos), fondo, colores, icono y almacenamiento. Ocho idiomas de interfaz principal, con algunos mensajes en inglés.

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## Descargas

`6c4a8aa` · [macOS CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975731) · [Windows CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975746) · [Stable v0.2.7](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)

| Sistema | Descarga |
|---|---|
| macOS 13+ Universal | [DMG](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg) · [SHA-256](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA256SUMS.txt](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/SHA256SUMS.txt) |

## Instalación y actualización

macOS 13+: abre el DMG, arrastra la app a Applications y ejecútala. Compatible con Intel y Apple Silicon. Firma ad-hoc sin notarización; verifica el origen antes de usar Abrir de todos modos en Privacidad y seguridad. La accesibilidad solo es necesaria para pegar directamente. No ejecutes como root.

Windows: descarga el EXE adecuado desde Releases o usa el comando de instalación de abajo. No requiere Electron ni .NET. Windows 7 SP1 es un objetivo de API, no una compatibilidad comprobada. Los EXE de la versión estable no tienen firma Authenticode.

Instala la versión estable oficial con un comando, sin permisos de administrador. No instala versiones preliminares; se detiene si no hay una versión estable.

**macOS — Terminal**

El instalador de Terminal conserva la ubicación anterior, verifica SHA-256 y la firma. Si hay dos copias, cierra la aplicación y elimina la obsoleta antes de volver a instalar. El historial se guarda por separado.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## Funciones y uso

- Historial, búsqueda, favoritos y captura de texto, imágenes, archivos y formatos enriquecidos.
- Un clic copia; doble clic pega directamente si los permisos y el foco lo permiten.
- Pasa el cursor por una fila para ver la chincheta; fija arriba o desfija con un clic. La limpieza automática conserva los fijados.
- Menú contextual para editar texto o abrir una nota flotante independiente. Editar texto enriquecido lo convierte en texto plano; no se editan imágenes ni archivos.
- Notas flotantes: título, texto, colores, siempre visible, ocultar, reabrir y almacenamiento local. Windows sigue en pruebas.
- 23 atajos configurables por selección o teclado; evita combinaciones reservadas por el sistema. Windows sigue en pruebas.
- Cola, temas, copia/restauración y sincronización de carpetas: Mac tiene más funciones; consulta la matriz de paridad.



[macOS / Windows — Feature parity](docs/PARITY.md)

## Capturas y pruebas

Stable v0.2.7 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

[Test checklist](docs/TESTING.md)

## Datos y privacidad

Mac: historial y notas sin cifrar en ~/Library/Application Support/Open Clipboard Pro/. Windows: history.dat y notes.dat en %LOCALAPPDATA%\OpenClipboardPro\ cifrados con DPAPI del usuario. Los filtros sensibles no son infalibles; evita almacenar contraseñas. La sincronización de carpetas de Mac es opcional y no tiene cifrado de extremo a extremo.

## Compilar desde el código fuente

Mac: instala Xcode Command Line Tools y ejecuta `bash clipboard-lab/build.sh`. Windows: usa MinGW-w64 con los comandos del flujo de trabajo. La publicación requiere paridad y verificación de ambos sistemas.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Desarrollo y soporte

Los cambios deben considerar ambas plataformas y conservar datos, etiquetas e historial. Informa de fallos con SO, arquitectura, versión y compilación.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).


Novedades: Ctrl/Cmd+A selecciona todo, Ctrl/Cmd+D deselecciona; pegado de hasta 1.000 elementos y 1 GiB de entrada en 64 bits (64 MiB en x86); sonidos independientes para copiar, pegar, pegar directamente, seleccionar y cortar. macOS abre en el escritorio activo; idioma predeterminado: vietnamita.
