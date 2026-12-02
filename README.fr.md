<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Gestionnaire de presse-papiers natif et léger pour macOS et Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Conservez et réutilisez textes, images, références de fichiers et contenus enrichis. Swift/AppKit/SwiftUI sur Mac, C++/Win32 sur Windows, sans Electron ni .NET.

> Version candidate v0.2.7 en développement. Interface principale en huit langues ; certains dialogues et messages dynamiques restent en anglais. La version stable exige la validation des deux systèmes.

## Téléchargements

Dernier commit commun vérifié : ffcb877. Les paquets et SHA-256 seront disponibles dans Releases après réussite des deux CI.

Les téléchargements officiels seront disponibles dans Releases. Le README public ne contient pas de liens de test ni de commandes de lancement temporaire.

| Système | Téléchargement |
|---|---|
| macOS 13+ / Windows x64 / x86 | [Versions officielles](https://github.com/trisanghy/open-clipboard-pro/releases) |

## Installation et mise à jour

macOS 13+ : ouvrez le DMG, glissez l'application dans Applications et lancez-la. Compatible Intel et Apple Silicon. Signature ad-hoc sans notarisation ; vérifiez la provenance avant d'utiliser Ouvrir quand même dans Confidentialité et sécurité. Autorisez l'accessibilité uniquement pour le collage direct. N'exécutez pas en root.

Windows : téléchargez l'EXE adapté depuis un artefact CI réussi, décompressez si nécessaire, puis exécutez en utilisateur normal. Aucun installateur, Electron ou .NET requis. Windows 7 SP1 est une cible API, pas une compatibilité validée. EXE non signé Authenticode.

Installez la version stable officielle avec une seule commande, sans droits administrateur. Les préversions sont exclues ; sans version stable, l'installation s'arrête.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## Fonctionnalités et utilisation

- Historique, recherche, favoris, capture du texte, des images, fichiers et formats enrichis.
- Un clic copie ; un double-clic colle directement si les permissions et le focus le permettent.
- Survolez une ligne pour afficher l'épingle ; cliquez pour fixer en tête ou détacher. Le nettoyage automatique conserve les éléments épinglés.
- Clic droit pour modifier le texte ou ouvrir une note flottante indépendante. Le texte enrichi modifié devient du texte brut ; pas de modification d'images ou de fichiers.
- Notes flottantes : titre, texte, couleurs, premier plan, masquer, rouvrir et stockage local. Windows est encore en test.
- 23 raccourcis personnalisables par sélection ou saisie directe ; évitez les combinaisons réservées au système. Windows est encore en test.
- File d'attente, thèmes, sauvegarde/restauration et synchronisation de dossiers : Mac est plus avancé ; consultez la matrice de parité.

- Nouveau : sélection multiple Ctrl/Cmd et Maj, collage groupé texte/images, suppression multiple, recherche approximative, 20 thèmes sonores (60 effets), couleur et fond personnalisés, stockage, LAN chiffré entre deux appareils avec reconnexion et synchronisation des petites images/fichiers (5 Mo par défaut, 1–20 Mo). Plusieurs appareils et transfert à la demande des gros fichiers restent à développer.

[macOS / Windows — Feature parity](docs/PARITY.md)

## Captures d'écran et tests

Captures réelles des fenêtres CI de la compilation testée (ffcb877). La validation interactive complète reste à faire.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/677826cc3765e432fcd349f8d731e0592f05e3b1/macos/screenshot.png" width="320" alt="macOS tested baseline ffcb877"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/854f201bbbd0dfa7bb40e087e726f48e62fd1f2f/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

[Test checklist](docs/TESTING.md)

## Données et confidentialité

Mac : historique et notes non chiffrés dans ~/Library/Application Support/Open Clipboard Pro/. Windows : history.dat et notes.dat dans %LOCALAPPDATA%\OpenClipboardPro\ chiffrés par DPAPI de l'utilisateur. Les filtres sensibles ne sont pas infaillibles ; évitez les mots de passe. La synchronisation Mac est facultative et sans chiffrement de bout en bout.

## Compiler depuis les sources

Mac : installez Xcode Command Line Tools puis exécutez `bash clipboard-lab/build.sh`. Windows : utilisez MinGW-w64 selon les commandes du workflow. La publication exige la parité et la validation des deux plateformes.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Développement et assistance

Chaque modification doit considérer les deux plateformes et préserver les données, tags et historique. Signalez les erreurs avec OS, architecture, version et compilation.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
