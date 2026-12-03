<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

## 🌐 Languages / Ngôn ngữ

[**🇻🇳 Tiếng Việt**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.md) · [**🇬🇧 English**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.en.md) · [**🇨🇳 简体中文**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.zh-CN.md) · [**🇯🇵 日本語**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ja.md) · [**🇰🇷 한국어**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ko.md) · [**🇷🇺 Русский**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.ru.md) · [**🇪🇸 Español**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.es.md) · [**🇫🇷 Français**](https://github.com/trisanghy/open-clipboard-pro/blob/main/README.fr.md)

## Установка одной командой

Закройте приложение. Без дополнительных инструментов: проверка Stable, установка, ярлык и запуск. Разрешения macOS подтверждаются вручную.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows — CMD / PowerShell**

```bat
powershell.exe -NoProfile -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)


**Копируйте на Mac, вставляйте в Windows. И наоборот.**


[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Сохраняйте и повторно используйте текст, изображения, ссылки на файлы и форматированные данные. Swift/AppKit/SwiftUI на Mac, C++/Win32 на Windows; без Electron и .NET.


## Один буфер обмена для macOS и Windows

Хотите вставить на ПК ссылку, которую только что скопировали на Mac? Или открыть на Mac снимок экрана с Windows? Open Clipboard Pro сохраняет историю буфера обмена и синхронизирует новые данные по локальной сети. Не нужно отправлять себе сообщения или загружать текст, изображения и небольшие файлы в облако.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> **[v0.2.7 Stable](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)** — Выпущена стабильная версия v0.2.7. Восемь основных языков, некоторые сообщения остаются на английском. CI обеих платформ пройдены; нужны проверки Word/Craft и LAN на реальных устройствах.

## Кроссплатформенная синхронизация

Однократное сопряжение двух компьютеров в доверенной Wi-Fi/LAN по шестизначному коду. После перезапуска приложения автоматически переподключаются и передают новые данные в обе стороны.

| Содержимое | Передача |
|---|---|
| Текст, ссылки, код | Простой текст до 1 МиБ после кодирования |
| Изображения | PNG, преобразование совместимых растровых форматов |
| Небольшие файлы | Реальные файлы с локальным сохранением у получателя |
| Большие файлы | Выше порога не отправляются автоматически; передача по запросу планируется |
| Старая история | Не зеркалируется целиком; при сопряжении возможен обмен избранным текстом |

**Порог автопередачи:** 5 МиБ по умолчанию; свободный ввод без старого предела 20 МБ. `0` отключает пользовательский порог. Технический предел согласуется по ОЗУ и возможностям второго устройства: до 1 024 МиБ за пакет (64 бит), 64 МиБ (Windows x86). Обновите оба устройства; передача по запросу не реализована.

### Как подключиться

1. Подключите оба компьютера к одной доверенной LAN, запустите приложение.
2. Mac: Настройки → Данные → Разрешить сопряжение; Windows: меню → Wi-Fi / LAN.
3. На другом компьютере найдите устройство или введите частный IP, введите код и подтвердите на хосте.
4. После подключения Sync копируйте и вставляйте. Пауза записи останавливает передачу, забудьте устройство на обоих компьютерах для отмены.

**Конфиденциальность:** прямое соединение без аккаунта и посредника, срок сопряжения 2 минуты, ограничение попыток, 256-битный ключ доверия, AES-GCM. Экспериментальный протокол не прошёл независимый аудит; не открывайте порты в Интернет.

**Текущие ограничения:** одна пара, частная IPv4 LAN, ограниченная очередь в памяти. Интернет, несколько устройств и большие файлы по запросу не реализованы; задержка на реальных устройствах не измерена.

### История и персонализация

Нечёткий поиск, пакетная вставка текста и изображений, закрепление, избранное, очередь, плавающие заметки, горячие клавиши, массовое удаление, 50 звуковых тем (250 эффектов), обои, цвета, значок и объём данных. Восемь языков основного UI, отдельные сообщения на английском.

[LAN setup / troubleshooting](docs/LAN-PAIRING.md) · [Feature parity](docs/PARITY.md)

## Загрузки

`6c4a8aa` · [macOS CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975731) · [Windows CI PASS](https://github.com/trisanghy/open-clipboard-pro/actions/runs/46831975746) · [Stable v0.2.7](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7)

| Система | Загрузка |
|---|---|
| macOS 13+ Universal | [DMG](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg) · [SHA-256](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [EXE](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686.exe) · [ZIP](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [SHA256SUMS.txt](https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/SHA256SUMS.txt) |

## Установка и обновление

macOS 13+: откройте DMG, перенесите приложение в Applications и запустите. Один файл для Intel и Apple Silicon. Подпись ad-hoc, нотарификация отсутствует. После проверки источника при необходимости разрешите запуск в настройках конфиденциальности и безопасности. Для прямой вставки требуется доступ Accessibility. Не запускайте от root.

Windows: скачайте EXE нужной архитектуры из Releases или используйте команду установки ниже. Electron и .NET не нужны. Windows 7 SP1 — целевой API, реальная совместимость не проверена. EXE стабильной версии без подписи Authenticode.

Установка официальной стабильной версии одной командой без прав администратора. Предварительные сборки исключены; при отсутствии стабильной версии установка прекращается.

**macOS — Terminal**

Установщик Terminal сохраняет прежнее расположение приложения, проверяет SHA-256 и подпись. При наличии двух копий завершите приложение, удалите устаревшую копию и повторите установку. История хранится отдельно.

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; chmod u+x "$p"; /bin/bash "$p"'
```

**Windows — PowerShell**

```powershell
$ErrorActionPreference="Stop"; $p=Join-Path $env:TEMP ([Guid]::NewGuid().ToString()+".ps1"); try { Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1 -OutFile $p; powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p } finally { Remove-Item $p -ErrorAction SilentlyContinue }
```

## Возможности и использование

- История, поиск, избранное, текст, изображения, файлы и форматированное содержимое.
- Один щелчок — копирование, двойной — вставка при наличии разрешений и фокуса цели.
- Наведите указатель для появления значка закрепления; щелчок закрепляет вверху, повторный снимает закрепление. Автоочистка сохраняет закреплённое.
- Контекстное меню позволяет редактировать текст или открыть отдельную плавающую заметку. Форматированный текст сохраняется как обычный; редактирование изображений и файлов не поддерживается.
- Заметки: заголовок, текст, цвета, поверх окон, скрытие, повторное открытие, локальное хранение. Windows ещё тестируется.
- 23 настраиваемых сочетания клавиш через выбор или ввод. Зарезервированные ОС комбинации могут не работать. Windows ещё тестируется.
- Очередь, темы, резервирование/восстановление и синхронизация папок: Mac опережает Windows; см. таблицу соответствия.



[macOS / Windows — Feature parity](docs/PARITY.md)

## Снимки экрана и тесты

Stable v0.2.7 — CI screenshots: macOS and Windows x64, source `6c4a8aa`. [Release](https://github.com/trisanghy/open-clipboard-pro/releases/tag/v0.2.7).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/macos-screenshot.png" width="320" alt="macOS CI 6c4a8aa"> | <img src="https://github.com/trisanghy/open-clipboard-pro/releases/download/v0.2.7/windows-x86_64.png" width="320" alt="Windows x64 CI 6c4a8aa"> |

[Test checklist](docs/TESTING.md)

## Данные и конфиденциальность

Mac хранит незашифрованные историю и заметки в ~/Library/Application Support/Open Clipboard Pro/. Windows использует DPAPI текущего пользователя для history.dat и notes.dat в %LOCALAPPDATA%\OpenClipboardPro\. Фильтры конфиденциальных данных не гарантируют исключение всех секретов. Не сохраняйте пароли. Синхронизация папок Mac необязательна и без сквозного шифрования.

## Сборка из исходников

Mac: установите Xcode Command Line Tools и выполните `bash clipboard-lab/build.sh`. Windows: используйте MinGW-w64 и команды рабочего процесса. Для релиза нужны проверка обеих платформ и соответствие функций.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Разработка и поддержка

Изменения должны учитывать обе платформы; сохраняйте данные, теги и историю. При сообщении об ошибке укажите ОС, архитектуру, версию и номер сборки.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).


Новое: Ctrl/Cmd+A — выделить всё, Ctrl/Cmd+D — снять выделение. Пакетная вставка до 1 000 элементов и 1 ГиБ (64 бит; x86 64 МиБ), пять независимых звуков, включая выделение и вырезание. macOS открывает окно на текущем рабочем столе. Язык по умолчанию — вьетнамский.
