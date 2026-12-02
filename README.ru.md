<p align="center"><img src="clipboard-lab/AppIcon.png" width="108" alt="Open Clipboard Pro icon"></p>

# Open Clipboard Pro

**Лёгкий нативный менеджер буфера обмена для macOS и Windows.**

[English](README.md) · [Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md)

[![macOS CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) [![Windows CI](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml/badge.svg)](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) [![License MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)

Сохраняйте и повторно используйте текст, изображения, ссылки на файлы и форматированные данные. Swift/AppKit/SwiftUI на Mac, C++/Win32 на Windows; без Electron и .NET.

> Предварительная версия для разработки; стабильного релиза пока нет. Функциональное соответствие Windows и интерактивные тесты не завершены. Переводы README не означают поддержку этих языков в интерфейсе (сейчас вьетнамский и английский).

## Загрузки

Приведённые ниже сборки macOS и Windows x86/x64 прошли компиляцию и smoke-тесты буфера и хранения на коммите b1600b2. Это проверенные предварительные сборки, а не стабильный релиз или подтверждение полного соответствия функций.

| Platform | Download |
|---|---|
| macOS 13+ | [Универсальный DMG macOS](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg) · [Контрольные суммы SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/OpenClipboardPro-universal.dmg.sha256) |
| Windows x64 | [Windows 64-бит EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64.exe) · [Портативный ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-x86_64-portable.zip) |
| Windows x86 | [Windows 32-бит EXE](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686.exe) · [Портативный ZIP](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/OpenClipboardPro-i686-portable.zip) |
| Windows SHA-256 | [Контрольные суммы SHA-256](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/SHA256SUMS.txt) |
| Source | [ZIP (b1600b2)](https://github.com/trisanghy/open-clipboard-pro/archive/b1600b2b3a18c976a152aee891432ef47068c490.zip) |
| Release | [Releases](https://github.com/trisanghy/open-clipboard-pro/releases) |

[Последний CI и состояние сборок — macOS](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Build metadata](https://github.com/trisanghy/open-clipboard-pro/tree/preview-builds/macos)

## Установка и обновление

macOS 13+: откройте DMG, перенесите приложение в Applications и запустите. Один файл для Intel и Apple Silicon. Подпись ad-hoc, нотарификация отсутствует. После проверки источника при необходимости разрешите запуск в настройках конфиденциальности и безопасности. Для прямой вставки требуется доступ Accessibility. Не запускайте от root.

Windows: скачайте EXE для нужной архитектуры из успешного CI, при необходимости распакуйте и запустите обычным пользователем. Установщик, Electron и .NET не нужны. Windows 7 SP1 — целевой API, реальная совместимость не проверена. EXE без подписи Authenticode.

Временный запуск последней успешной сборки Mac без установки, Git, Xcode и прав администратора:

```bash
curl -fL 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/launchers/Mo_Open_Clipboard_Pro.command' -o "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && chmod +x "$HOME/Desktop/Mo_Open_Clipboard_Pro.command" && /bin/bash "$HOME/Desktop/Mo_Open_Clipboard_Pro.command"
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

Реальные снимки окон CI проверенной сборки (b1600b2). Полная интерактивная проверка ещё не завершена.

| macOS | Windows x64 |
|---|---|
| <img src="https://github.com/trisanghy/open-clipboard-pro/raw/92ba1b7ab05df0c62fc7b07d28b1c3e6a0eac190/macos/screenshot.png" width="320" alt="macOS tested build 10"> | <img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-x86_64.png" width="320" alt="Windows x64 tested build"> |

<img src="https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-note-x86_64.png" width="300" alt="Windows floating note"> 

[macOS CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-lab.yml) · [Windows CI artifacts](https://github.com/trisanghy/open-clipboard-pro/actions/workflows/clipboard-windows.yml) · [Test checklist](docs/TESTING.md) · [Windows x86 screenshot](https://github.com/trisanghy/open-clipboard-pro/raw/8124a5cad673b1ba59f802902c8d7fa96efc4a8e/windows/windows-i686.png)

## Данные и конфиденциальность

Mac хранит незашифрованные историю и заметки в ~/Library/Application Support/Open Clipboard Pro/. Windows использует DPAPI текущего пользователя для history.dat и notes.dat в %LOCALAPPDATA%\OpenClipboardPro\. Фильтры конфиденциальных данных не гарантируют исключение всех секретов. Не сохраняйте пароли. Синхронизация папок Mac необязательна и без сквозного шифрования.

## Сборка из исходников

Mac: установите Xcode Command Line Tools и выполните `bash clipboard-lab/build.sh`. Windows: используйте MinGW-w64 и команды рабочего процесса. Для релиза нужны проверка обеих платформ и соответствие функций.

[macOS workflow](.github/workflows/clipboard-lab.yml) · [Windows workflow](.github/workflows/clipboard-windows.yml)

## Разработка и поддержка

Изменения должны учитывать обе платформы; сохраняйте данные, теги и историю. При сообщении об ошибке укажите ОС, архитектуру, версию и номер сборки.

[Changelog](clipboard-lab/CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) · [Issues](https://github.com/trisanghy/open-clipboard-pro/issues)

Source migration: [8fb2b0a](https://github.com/trisanghy/keep-screen-on-apps-schedule/commit/8fb2b0a35d09a076b83b6709812b5d6fc7364eb6).
