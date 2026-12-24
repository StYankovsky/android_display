# Виртуальный дисплей с Grafana-дашбордом для Sunshine

Связка поднимает изолированный X11-дисплей `Xvfb :1` (`1200x720`), разворачивает в нём полноэкранный Chrome с дашбордом Grafana и запускает отдельный экземпляр Sunshine на порту `48010` для старого клиента Moonlight (в том числе на Android 6).

Основные мониторы на `:0` и основной экземпляр Sunshine не затрагиваются.

## Как работают тапы и клики внутри `:1`

По умолчанию Sunshine создаёт виртуальные устройства ввода через `/dev/uinput` (`libvirtualhid`), которые автоматически перехватывает основной X-сервер `:0`. В юните `sunshine-dashboard.service` задано `InaccessiblePaths=/dev/uinput`, поэтому второй Sunshine автоматически переключается на XTest и отправляет события мыши/тапов и клавиатуры строго внутрь `DISPLAY=:1`.

## Установка и запуск

### Быстрая установка одной командой (без `git`)

```bash
pkgs=""; for pair in Xvfb:xvfb openbox:openbox curl:curl flock:util-linux xdpyinfo:x11-utils; do command -v "\({pair\%\%:*}" >/dev/null 2>&1 ert{}ert{} pkgs="\)pkgs \({pair#*:}"; done; [ -n "\)pkgs" ] && sudo apt-get update && sudo apt-get install -y \$pkgs; mkdir -p ~/android_display && curl -fsSL https://github.com/StYankovsky/android_display.git | tar -xz --strip-components=1 -C ~/android_display && cd ~/android_display && chmod +x setup.sh uninstall.sh && ./setup.sh
```

Команда сама доустановит недостающие системные пакеты (`xvfb`, `openbox`, `curl`, `util-linux`, `x11-utils`), скачает архив ветки `main` в `~/android_display` и запустит `./setup.sh`. Пакеты `google-chrome` и `sunshine` должны быть установлены заранее.

```bash
./setup.sh
```

Переопределить параметры можно через переменные окружения перед запуском:

```bash
WIDTH=1280 HEIGHT=720 SUNSHINE_PORT=48010 ./setup.sh
```

Основные переменные:

- `WIDTH`, `HEIGHT`, `DEPTH` — геометрия и глубина цвета `Xvfb` (по умолчанию `1200`, `720`, `24`).
- `DISPLAY_NUM` — номер виртуального X-дисплея (по умолчанию `1`).
- `SUNSHINE_PORT` — базовый порт второго Sunshine (по умолчанию `48010`, веб-интерфейс на `SUNSHINE_PORT + 1`, то есть `48011`).
- `ENCODER` — кодировщик Sunshine (`vaapi` по умолчанию; при чёрном экране замените на `software`).
- `DASHBOARD_URL` — открываемый адрес дашборда.

Для совместимости со старыми клиентами Moonlight в конфиге принудительно включён профиль H.264 (`hevc_mode = 1`, `av1_mode = 1`).

## Смена разрешения после установки

1. Отредактируйте `WIDTH` и `HEIGHT` в `~/.config/sunshine-dashboard/dashboard.env`.
2. Перезапустите сервис дисплея:

   ```bash
   systemctl --user restart dashboard-display.service
   ```

   Юнит `sunshine-dashboard.service` связан через `BindsTo=dashboard-display.service` и `WantedBy=default.target dashboard-display.service`, поэтому он автоматически остановится перед гашением старого `Xvfb` и поднимется обратно уже после появления нового сокета `X<N>`.

## Защита от повторного запуска

Скрипт `~/.local/bin/start-dashboard-display.sh` использует эксклюзивную блокировку `flock` (`/tmp/sunshine-dashboard-display-<N>.lock`) и проверяет живой процесс `Xvfb` перед удалением устаревшего `/tmp/.X<N>-lock`.

## Проверка состояния и логов

```bash
systemctl --user status dashboard-display.service sunshine-dashboard.service
DISPLAY=:1 xdpyinfo | grep dimensions
journalctl --user -u dashboard-display.service -u sunshine-dashboard.service -n 50
```

## Полное удаление и переустановка без потери сессий

Полностью удалить сервисы, скрипты, конфиги и профили:

```bash
./uninstall.sh
```

Доступные флаги сохранения состояния:

- `--keep-chrome-profile` — сохранить `~/.config/chrome-dashboard` (авторизация в Grafana).
- `--keep-sunshine-state` — сохранить `sunshine_state.json` и `apps.json` в `~/.config/sunshine-dashboard` (спаривание Moonlight и пароль веб-интерфейса).
- `--keep-state` — включить оба флага сразу.

Переустановка без повторного входа в Grafana и повторного спаривания планшета:

```bash
./uninstall.sh --keep-state && ./setup.sh
```
