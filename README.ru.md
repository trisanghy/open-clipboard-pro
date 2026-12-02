<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Копируйте на Mac, вставляйте в Windows. И наоборот.**

[Tiếng Việt](README.md) · [English](README.en.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Сохраняйте и повторно используйте текст, изображения, ссылки на файлы и форматированные данные. Swift/AppKit/SwiftUI на Mac, C++/Win32 на Windows; без Electron и .NET.


## Один буфер обмена для macOS и Windows

Нативный менеджер истории и локальной синхронизации. Копируйте ссылку на Mac и используйте на ПК, получайте снимки экрана и небольшие файлы с Windows на Mac без облачного сервиса или отправки сообщений самому себе.

<p align="center"><img src="docs/assets/clipboard-sync.svg" width="850" alt="Two-way clipboard sync over Wi-Fi / LAN"></p>

> Разрабатывается кандидат v0.2.7. Основной интерфейс доступен на восьми языках; отдельные диалоги и динамические сообщения остаются на английском. Стабильный выпуск требует проверки обеих ОС.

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

Latest matching verified CI: `e9f3047`. New source pending verification; [CI](https://github.com/trisanghy/open-clipboard-pro/actions).

Официальные загрузки появятся на странице релизов. Ссылки на тестовые сборки и временный запуск не публикуются в README.

| Система | Загрузка |
|---|---|
| macOS 13+ / Windows x64 / x86 | [Официальные релизы](https://github.com/trisanghy/open-clipboard-pro/releases) |

## Установка и обновление

macOS 13+: откройте DMG, перенесите приложение в Applications и запустите. Один файл для Intel и Apple Silicon. Подпись ad-hoc, нотарификация отсутствует. После проверки источника при необходимости разрешите запуск в настройках конфиденциальности и безопасности. Для прямой вставки требуется доступ Accessibility. Не запускайте от root.

Windows: после публикации скачайте EXE нужной архитектуры из Releases или используйте команду установки ниже. Electron и .NET не нужны. Windows 7 SP1 — целевой API, реальная совместимость не проверена. Предварительные EXE без подписи Authenticode.

Установка официальной стабильной версии одной командой без прав администратора. Предварительные сборки исключены; при отсутствии стабильной версии установка прекращается.

**macOS — Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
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

Verified CI screenshots: macOS `e9f3047`, Windows x64 `e77c7e1` (different builds; latest source not yet verified).

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/bc258337dbb8429d9642d931756fd9689a90787b/macos/screenshot.png" width="320" alt="macOS CI e9f3047"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/cf4f6f7da74965bbada671e915e8f5a86d2e87f6/windows/windows-x86_64.png" width="320" alt="Windows x64 CI e77c7e1"> |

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
