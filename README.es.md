<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Gestor nativo y ligero del portapapeles para macOS y Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Guarda y reutiliza texto, imágenes, referencias a archivos y contenido enriquecido. Swift/AppKit/SwiftUI en Mac y C++/Win32 en Windows, sin Electron ni .NET.

> Vista previa de desarrollo; aún no hay versión estable. La paridad de Windows y las pruebas de interacción están incompletas. Las traducciones del README no implican idiomas adicionales de la interfaz (actualmente vietnamita e inglés).

## Descargas

Las vistas previas de macOS y Windows x86/x64 han superado la compilación y las pruebas básicas de portapapeles y almacenamiento en el commit 784244d. No son una versión estable ni demuestran la paridad completa.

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

Capturas reales de CI de la compilación probada (784244d). La validación interactiva completa sigue pendiente.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/2ef140f9a6e6d5413f20b7a4b03dc17434edd7df/macos/screenshot.png" width="320" alt="macOS tested build 12"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/107e6a3981fb1e09639b90687ff2fe1e39a5abf4/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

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
