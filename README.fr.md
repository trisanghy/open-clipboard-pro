<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Gestionnaire de presse-papiers natif et léger pour macOS et Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Conservez et réutilisez textes, images, références de fichiers et contenus enrichis. Swift/AppKit/SwiftUI sur Mac, C++/Win32 sur Windows, sans Electron ni .NET.

> Version de développement : aucune version stable pour le moment. La parité Windows et les tests interactifs restent incomplets. Les traductions du README ne signifient pas que l'interface prend en charge ces langues (vietnamien et anglais actuellement).

## Téléchargements

Les préversions macOS et Windows x86/x64 ont réussi la compilation et les tests de base du presse-papiers et du stockage au commit 22b7fc4. Elles ne constituent ni une version stable ni une preuve de parité complète.

| Platform | Download |
|---|---|
| macOS 13+ | [DMG universel macOS](https://github.com/trisanghy/open-clipboard-pro/raw/41a5a2b463696015d618e3ebf2b0133a7096300b/macos/OpenClipboardPro-universal.dmg) · [Sommes SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/41a5a2b463696015d618e3ebf2b0133a7096300b/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows EXE 64 bits](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-x86_64.exe) · [ZIP portable](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows EXE 32 bits](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-i686.exe) · [ZIP portable](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [Sommes SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/SHA256SUMS.txt) |
| Source | [ZIP (22b7fc4)](https://github.com/trisanghy/open-clipboard-pro/archive/22b7fc42a364c1b2e07bf643d85339ca741fb277.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[État du CI et des préversions — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## Installation et mise à jour

macOS 13+ : ouvrez le DMG, glissez l'application dans Applications et lancez-la. Compatible Intel et Apple Silicon. Signature ad-hoc sans notarisation ; vérifiez la provenance avant d'utiliser Ouvrir quand même dans Confidentialité et sécurité. Autorisez l'accessibilité uniquement pour le collage direct. N'exécutez pas en root.

Windows : téléchargez l'EXE adapté depuis un artefact CI réussi, décompressez si nécessaire, puis exécutez en utilisateur normal. Aucun installateur, Electron ou .NET requis. Windows 7 SP1 est une cible API, pas une compatibilité validée. EXE non signé Authenticode.

Lancer temporairement la dernière préversion Mac réussie, sans Git, Xcode ni droits administrateur :

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
```

## Fonctionnalités et utilisation

- Historique, recherche, favoris, capture du texte, des images, fichiers et formats enrichis.
- Un clic copie ; un double-clic colle directement si les permissions et le focus le permettent.
- Survolez une ligne pour afficher l'épingle ; cliquez pour fixer en tête ou détacher. Le nettoyage automatique conserve les éléments épinglés.
- Clic droit pour modifier le texte ou ouvrir une note flottante indépendante. Le texte enrichi modifié devient du texte brut ; pas de modification d'images ou de fichiers.
- Notes flottantes : titre, texte, couleurs, premier plan, masquer, rouvrir et stockage local. Windows est encore en test.
- 23 raccourcis personnalisables par sélection ou saisie directe ; évitez les combinaisons réservées au système. Windows est encore en test.
- File d'attente, thèmes, sauvegarde/restauration et synchronisation de dossiers : Mac est plus avancé ; consultez la matrice de parité.

[macOS / Windows — Feature parity](docs/PARITY.md)

## Captures d'écran et tests

Captures réelles des fenêtres CI de la compilation testée (22b7fc4). La validation interactive complète reste à faire.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/41a5a2b463696015d618e3ebf2b0133a7096300b/macos/screenshot.png" width="320" alt="macOS tested build 8"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/89605213828900f7db3762f7fd4bad1e3a3c7e13/windows/windows-i686.png)

## Données et confidentialité

Mac : historique et notes non chiffrés dans ~/Library/Application Support/Open Clipboard Pro/. Windows : history.dat et notes.dat dans %LOCALAPPDATA%\OpenClipboardPro\ chiffrés par DPAPI de l'utilisateur. Les filtres sensibles ne sont pas infaillibles ; évitez les mots de passe. La synchronisation Mac est facultative et sans chiffrement de bout en bout.

## Compiler depuis les sources

Mac : installez Xcode Command Line Tools puis exécutez `bash clipboard-lab/build.sh`. Windows : utilisez MinGW-w64 selon les commandes du workflow. La publication exige la parité et la validation des deux plateformes.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Développement et assistance

Chaque modification doit considérer les deux plateformes et préserver les données, tags et historique. Signalez les erreurs avec OS, architecture, version et compilation.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
