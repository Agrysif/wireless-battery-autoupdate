# Wireless Battery — сборка с автообновлением

Неофициальная сборка [Wireless Battery](https://github.com/krisgfx9/Wireless-Device-Battery-Monitor) — программы
**krisgfx9**, которая показывает заряд беспроводных мышей, наушников, клавиатур и геймпадов на панели задач Windows.
Отличие от оригинала одно: программа **сама и без вопросов обновляется** до новых версий автора.

Скачать: **[mytoolkit.ru/programmy/wireless-battery](https://mytoolkit.ru/programmy/wireless-battery)**
или установщик из [последнего релиза](../../releases/latest).

## Как это устроено

1. GitHub Actions собирает зафиксированную версию исходников автора с патчем ([`patch/`](patch)).
   Для выпуска требуется явный запуск на `main`, а перед публикацией проверяются тесты, чистая
   установка и переход с 1.0.8.1. Версия сборки записывается как `X.Y.Z.R` (R — номер доработки Тулкита).
2. Сервер mytoolkit.ru раз в час забирает релиз, сверяет SHA-256 с тем, что публикует GitHub, и подписывает
   `latest.json` ключом ECDSA P-256. Закрытый ключ есть только на сервере.
3. Программа раз в 6 часов скачивает `latest.json`, проверяет подпись, скачивает установщик, сверяет его SHA-256
   и запускает его тихо. Установщик закрывает программу, обновляет её и запускает снова. Выбор «Запускать вместе
   с Windows» сохраняется. Во время полноэкранной игры или презентации обновление ждёт.

Программа ничего не отправляет о вас или ваших устройствах: только скачивает `latest.json` и установщик.
Обновляются только копии, установленные для одного пользователя (вариант установщика по умолчанию).
Выключить: меню значка → **Обновлять автоматически**.

Если автор изменит код так, что доработка не встанет, сборка остановится с ошибкой `PATCH FAILED`:
версия без автообновления не выйдет, у всех останется прошлая.

## Сборка вручную

```
python patch/apply.py <папка с исходниками автора> 1.1.2.1
cd <папка> && make VERSION=1.1.2 CHANNEL=dev
powershell -File installer/build-installer.ps1 -Version 1.1.2
```

---

# Wireless Battery — auto-updating build

An unofficial build of [Wireless Battery](https://github.com/krisgfx9/Wireless-Device-Battery-Monitor) by
**krisgfx9** (battery levels of wireless mice, headsets, keyboards and controllers on the Windows taskbar).
The only difference: it **updates itself silently** to new upstream versions.

- GitHub Actions builds pinned upstream source with [`patch/`](patch). Explicit publication from
  `main` requires the Windows tests, including a clean install and migration from 1.0.8.1.
- mytoolkit.ru mirrors the release hourly, checks its SHA-256 against GitHub and signs `latest.json`
  with an ECDSA P-256 key that never leaves the server.
- The app checks `latest.json` every 6 hours, verifies the signature and the installer's SHA-256, and runs the
  installer silently; the installer restarts the app and keeps the "Start with Windows" choice.
- Nothing about you or your devices is sent. Only per-user installs update. Turn it off in the tray menu:
  **Update automatically**.

## License

GPL-3.0-or-later, like Wireless Battery itself ([LICENSE](LICENSE)). All credit for the app goes to krisgfx9 and
the Wireless Battery contributors; this repository only adds the updater. Every release includes the complete
patched source (`wireless-battery-<version>-source.tar.gz`) and the HeadsetControl source it bundles.
