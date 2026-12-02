<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Gestor nativo y ligero del portapapeles para macOS y Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Guarda y reutiliza texto, imágenes, referencias a archivos y contenido enriquecido. Swift/AppKit/SwiftUI en Mac y C++/Win32 en Windows, sin Electron ni .NET.

> Vista previa de desarrollo; aún no hay versión estable. La paridad de Windows y las pruebas de interacción están incompletas. Las traducciones del README no implican idiomas adicionales de la interfaz (actualmente vietnamita e inglés).

## Descargas

Las vistas previas de macOS y Windows x86/x64 han superado la compilación y las pruebas básicas de portapapeles y almacenamiento en el commit 22b7fc4. No son una versión estable ni demuestran la paridad completa.

| Platform | Download |
|---|---|
| macOS 13+ | [DMG universal macOS](https://github.com/trisanghy/open-clipboard-pro/raw/41a5a2b463696015d618e3ebf2b0133a7096300b/macos/OpenClipboardPro-universal.dmg) · [Sumas SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/41a5a2b463696015d618e3ebf2b0133a7096300b/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows EXE 64 bits](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-x86_64.exe) · [ZIP portátil](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows EXE 32 bits](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-i686.exe) · [ZIP portátil](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [Sumas SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/SHA256SUMS.txt) |
| Source | [ZIP (22b7fc4)](https://github.com/trisanghy/open-clipboard-pro/archive/22b7fc42a364c1b2e07bf643d85339ca741fb277.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[Estado de CI y vistas previas — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## Instalación y actualización

macOS 13+: abre el DMG, arrastra la app a Applications y ejecútala. Compatible con Intel y Apple Silicon. Firma ad-hoc sin notarización; verifica el origen antes de usar Abrir de todos modos en Privacidad y seguridad. La accesibilidad solo es necesaria para pegar directamente. No ejecutes como root.

Windows: descarga el EXE de tu arquitectura desde un artefacto de CI correcto, extrae si hace falta y ejecuta como usuario normal. Sin instalador, Electron ni .NET. Windows 7 SP1 es un objetivo de API, no una compatibilidad comprobada. EXE sin firma Authenticode.

Ejecuta temporalmente la última vista previa correcta de Mac sin instalar Git, Xcode ni usar permisos de administrador:

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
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

Capturas reales de CI de la compilación probada (22b7fc4). La validación interactiva completa sigue pendiente.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/41a5a2b463696015d618e3ebf2b0133a7096300b/macos/screenshot.png" width="320" alt="macOS tested build 8"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/windows-i686.png)

## Datos y privacidad

Mac: historial y notas sin cifrar en ~/Library/Application Support/Open Clipboard Pro/. Windows: history.dat y notes.dat en %LOCALAPPDATA%\OpenClipboardPro\ cifrados con DPAPI del usuario. Los filtros sensibles no son infalibles; evita almacenar contraseñas. La sincronización de carpetas de Mac es opcional y no tiene cifrado de extremo a extremo.

## Compilar desde el código fuente

Mac: instala Xcode Command Line Tools y ejecuta `bash clipboard-lab/build.sh`. Windows: usa MinGW-w64 con los comandos del flujo de trabajo. La publicación requiere paridad y verificación de ambos sistemas.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Desarrollo y soporte

Los cambios deben considerar ambas plataformas y conservar datos, etiquetas e historial. Informa de fallos con SO, arquitectura, versión y compilación.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
