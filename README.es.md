<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Copia en Mac. Pega en Windows. Y al revés.**

[Tiếng Việt](README.md) · [English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Guarda y reutiliza texto, imágenes, referencias a archivos y contenido enriquecido. Swift/AppKit/SwiftUI en Mac y C++/Win32 en Windows, sin Electron ni .NET.


## Un portapapeles para macOS y Windows

Historial nativo y sincronización local en una sola aplicación. Copia enlaces en Mac y úsalos en el PC; recibe capturas o archivos pequeños de Windows en Mac, sin subirlos a la nube ni enviarte mensajes.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> Candidato v0.2.7 en desarrollo. Interfaz principal en ocho idiomas; algunos diálogos y mensajes dinámicos siguen en inglés. La versión estable requiere validar ambos sistemas.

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

Latest matching verified CI: `e9f3047`. New source pending verification; [CI](https://github.com/trisanghy/open-clipboard-pro/actions).

Las descargas oficiales aparecerán en Releases. El README público no incluye enlaces de prueba ni comandos temporales.

| Sistema | Descarga |
|---|---|
| macOS 13+ / Windows x64 / x86 | [Versiones oficiales](https://github.com/trisanghy/open-clipboard-pro/releases) |

## Instalación y actualización

macOS 13+: abre el DMG, arrastra la app a Applications y ejecútala. Compatible con Intel y Apple Silicon. Firma ad-hoc sin notarización; verifica el origen antes de usar Abrir de todos modos en Privacidad y seguridad. La accesibilidad solo es necesaria para pegar directamente. No ejecutes como root.

Windows: cuando se publique la versión oficial, descarga el EXE adecuado desde Releases o usa el comando de instalación de abajo. No requiere Electron ni .NET. Windows 7 SP1 es un objetivo de API, no una compatibilidad comprobada. Las vistas previas no tienen firma Authenticode.

Instala la versión estable oficial con un comando, sin permisos de administrador. No instala versiones preliminares; se detiene si no hay una versión estable.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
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

Verified CI screenshots: macOS `e9f3047`, Windows x64 `e77c7e1` (different builds; latest source not yet verified).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/bc258337dbb8429d9642d931756fd9689a90787b/macos/screenshot.png" width="320" alt="macOS CI e9f3047"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/cf4f6f7da74965bbada671e915e8f5a86d2e87f6/windows/windows-x86_64.png" width="320" alt="Windows x64 CI e77c7e1"> |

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
