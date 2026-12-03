<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Installation en une commande

Fermez l’application. Aucun outil supplémentaire. Télécharge et vérifie Stable, installe, crée un raccourci Bureau et lance. Confirmez les autorisations macOS.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Copiez sur Mac. Collez sur Windows. Et inversement.**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Conservez et réutilisez textes, images, références de fichiers et contenus enrichis. Swift/AppKit/SwiftUI sur Mac, C++/Win32 sur Windows, sans Electron ni .NET.


## Un presse-papiers pour macOS et Windows

Vous souhaitez coller sur votre PC un lien que vous venez de copier sur votre Mac ? Ou récupérer sur votre Mac une capture d'écran prise sous Windows ? Open Clipboard Pro conserve votre historique et synchronise les nouveaux contenus via le réseau local. Vous pouvez ainsi transférer du texte, des images et de petits fichiers sans passer par le cloud ni vous envoyer de message.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> **[v0.2.7 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)** — v0.2.7 stable disponible. Huit langues principales ; certains messages restent en anglais. CI des deux plateformes réussie ; Word/Craft et la synchronisation LAN restent à vérifier sur de vrais appareils.

## Synchronisation multiplateforme

Associez deux ordinateurs une seule fois par code à six chiffres sur un Wi-Fi/LAN de confiance. Reconnexion automatique au redémarrage et transfert bidirectionnel du nouveau contenu.

| Contenu | Transfert |
|---|---|
| Texte, liens, code | Texte brut, jusqu’à 1 Mio encodé |
| Images | PNG, conversion des bitmaps compatibles |
| Petits fichiers | Fichiers réels enregistrés localement à la réception |
| Gros fichiers | Pas d’envoi automatique au-delà du seuil ; transfert à la demande prévu |
| Ancien historique | Pas de réplication intégrale ; texte favori échangeable à l’association |

**Seuil automatique :** 5 Mio par défaut ; saisie libre sans l'ancien plafond de 20 Mo. `0` désactive le seuil utilisateur. Limite technique négociée selon la RAM et le pair : jusqu'à 1 024 Mio par paquet en 64 bits, 64 Mio sous Windows x86. Mettre à jour les deux appareils ; transfert à la demande non disponible.

### Connexion en quatre étapes

1. Connectez les deux ordinateurs au même LAN privé de confiance et ouvrez l’application.
2. Mac : Paramètres → Données → Autoriser l’association ; Windows : menu → Wi-Fi / LAN.
3. Recherchez l’appareil ou saisissez son IP privée, entrez le code et confirmez sur l’hôte.
4. Lorsque Sync est connecté, copiez et collez. La pause de capture suspend le transfert ; oubliez l’appareil aux deux extrémités pour révoquer.

**Confidentialité :** liaison directe sans compte ni relais, association limitée à deux minutes et essais limités, secret de confiance 256 bits et sessions AES-GCM. Protocole expérimental non audité indépendamment ; n’exposez pas les ports sur Internet.

**Périmètre actuel :** une paire, LAN IPv4 privé, file RAM limitée. Internet, plusieurs appareils et gros fichiers à la demande non implémentés. Latence réelle non mesurée.

### Historique et personnalisation

Recherche approximative, sélection et collage groupé texte/images, épingles, favoris, file, notes flottantes, raccourcis, suppression groupée, 50 thèmes sonores (250 effets), fond, couleurs, icône et stockage. Huit langues principales, quelques messages restent en anglais.

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## Téléchargements

`6c4a8aa` · [macOS CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975731) · [Windows CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975746) · [Stable v0.2.7](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)

| Système | Téléchargement |
|---|---|
| macOS 13+ Universal | [DMG](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg) · [SHA-256](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA256SUMS.txt](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/SHA256SUMS.txt) |

## Installation et mise à jour

macOS 13+ : ouvrez le DMG, glissez l'application dans Applications et lancez-la. Compatible Intel et Apple Silicon. Signature ad-hoc sans notarisation ; vérifiez la provenance avant d'utiliser Ouvrir quand même dans Confidentialité et sécurité. Autorisez l'accessibilité uniquement pour le collage direct. N'exécutez pas en root.

Windows : téléchargez l'EXE adapté depuis la page officielle Releases, décompressez si nécessaire, puis exécutez en utilisateur normal. Aucun installateur, Electron ou .NET requis. Windows 7 SP1 est une cible API, pas une compatibilité validée. EXE non signé Authenticode.

Installez la version stable officielle avec une seule commande, sans droits administrateur. Les préversions sont exclues ; sans version stable, l'installation s'arrête.

**macOS — Terminal**

Le programme Terminal conserve l’emplacement existant, vérifie SHA-256 et la signature. En cas de doublon, quittez l’application et retirez l’ancienne copie avant de réessayer. L’historique est stocké séparément.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p"'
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



[macOS / Windows — Feature parity](docs/PARITY.md)

## Captures d'écran et tests

Stable v0.2.7 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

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


Nouveautés : Ctrl/Cmd+A sélectionne tout, Ctrl/Cmd+D désélectionne ; collage de 1 000 éléments et 1 Gio en 64 bits (64 Mio en x86) ; cinq sons indépendants, dont sélectionner et couper. macOS suit le bureau actif ; vietnamien par défaut.
