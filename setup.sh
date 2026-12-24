#!/usr/bin/env bash
set -euo pipefail

# Настраиваемые параметры (можно переопределить через переменные окружения)
WIDTH="${WIDTH:-1200}"
HEIGHT="${HEIGHT:-720}"
DEPTH="${DEPTH:-24}"
DISPLAY_NUM="${DISPLAY_NUM:-1}"
SUNSHINE_PORT="${SUNSHINE_PORT:-48010}"
ENCODER="${ENCODER:-vaapi}"
LOGIN_DISPLAY="${LOGIN_DISPLAY:-:0}"
SKIP_LOGIN="${SKIP_LOGIN:-0}"
DASHBOARD_URL="${DASHBOARD_URL:-https://dashboards.petcorp.ru/d/kyEvtmLMk/spb-shop-vlans?orgId=1&refresh=10s&from=now-1m&to=now}"

BIN_DIR="$HOME/.local/bin"
SYSTEMD_DIR="$HOME/.config/systemd/user"
SUNSHINE_CONF_DIR="$HOME/.config/sunshine-dashboard"
CHROME_PROFILE_DIR="$HOME/.config/chrome-dashboard"
LOGIN_MARKER="$CHROME_PROFILE_DIR/.grafana-login-done"
ENV_FILE="$SUNSHINE_CONF_DIR/dashboard.env"
RUNNER_SCRIPT="$BIN_DIR/start-dashboard-display.sh"
LOCK_FILE="/tmp/sunshine-dashboard-display-${DISPLAY_NUM}.lock"

for cmd in Xvfb openbox google-chrome sunshine systemctl flock; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Ошибка: не найдена команда '$cmd'. Установите недостающий пакет (например: sudo apt install -y xvfb openbox)." >&2
    exit 1
  fi
done

mkdir -p "$BIN_DIR" "$SYSTEMD_DIR" "$SUNSHINE_CONF_DIR" "$CHROME_PROFILE_DIR"

# Сохраняем параметры с экранированием, чтобы символы '&' и '?' в URL не ломали source
cat > "$ENV_FILE" << ENVEOF
WIDTH=$(printf '%q' "$WIDTH")
HEIGHT=$(printf '%q' "$HEIGHT")
DEPTH=$(printf '%q' "$DEPTH")
DISPLAY_NUM=$(printf '%q' "$DISPLAY_NUM")
SUNSHINE_PORT=$(printf '%q' "$SUNSHINE_PORT")
DASHBOARD_URL=$(printf '%q' "$DASHBOARD_URL")
LOCK_FILE=$(printf '%q' "$LOCK_FILE")
ENVEOF

# Скрипт запуска Xvfb + openbox + Chrome с защитой от повторного запуска
cat > "$RUNNER_SCRIPT" << 'RUNEOF'
#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC1091
source "$HOME/.config/sunshine-dashboard/dashboard.env"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  echo "Дисплей :${DISPLAY_NUM} уже запущен (активен lock-файл $LOCK_FILE)." >&2
  exit 0
fi

X_LOCK="/tmp/.X${DISPLAY_NUM}-lock"
X_SOCK="/tmp/.X11-unix/X${DISPLAY_NUM}"

if [ -e "$X_LOCK" ] || [ -e "$X_SOCK" ]; then
  if pgrep -f "Xvfb :${DISPLAY_NUM}([[:space:]]|$)" >/dev/null 2>&1; then
    echo "Xvfb :${DISPLAY_NUM} уже работает." >&2
    exit 0
  fi
  rm -f "$X_LOCK" "$X_SOCK"
fi

XVFB_PID=""
OPENBOX_PID=""
CHROME_PID=""

cleanup() {
  for pid in "$CHROME_PID" "$OPENBOX_PID" "$XVFB_PID"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  rm -f "$X_LOCK" "$X_SOCK"
}
trap cleanup EXIT INT TERM

Xvfb ":${DISPLAY_NUM}" -screen 0 "${WIDTH}x${HEIGHT}x${DEPTH}" +extension RANDR -nolisten tcp 9>&- 2>/dev/null &
XVFB_PID=$!

for _ in $(seq 1 50); do
  if [ -S "$X_SOCK" ]; then
    break
  fi
  if ! kill -0 "$XVFB_PID" 2>/dev/null; then
    echo "Не удалось запустить Xvfb :${DISPLAY_NUM}." >&2
    exit 1
  fi
  sleep 0.2
done

if [ ! -S "$X_SOCK" ]; then
  echo "Таймаут ожидания сокета $X_SOCK." >&2
  exit 1
fi

DISPLAY=":${DISPLAY_NUM}" openbox 9>&- >/dev/null 2>&1 &
OPENBOX_PID=$!

DISPLAY=":${DISPLAY_NUM}" google-chrome \
  --app="$DASHBOARD_URL" \
  --user-data-dir="$HOME/.config/chrome-dashboard" \
  --window-position=0,0 \
  --window-size="${WIDTH},${HEIGHT}" \
  --start-fullscreen \
  --password-store=basic \
  --no-first-run \
  --no-default-browser-check \
  --disable-session-crashed-bubble 9>&- >/dev/null 2>&1 &
CHROME_PID=$!

wait "$XVFB_PID"
RUNEOF
chmod +x "$RUNNER_SCRIPT"

# Конфиг отдельного Sunshine (принудительный H.264 для старого Moonlight)
cat > "$SUNSHINE_CONF_DIR/sunshine.conf" << CONFEOF
port = $SUNSHINE_PORT
capture = x11
encoder = $ENCODER
hevc_mode = 1
av1_mode = 1
CONFEOF

# Юнит виртуального дисплея и Chrome
cat > "$SYSTEMD_DIR/dashboard-display.service" << UNITEOF
[Unit]
Description=Virtual Xvfb display :${DISPLAY_NUM} with Grafana dashboard
After=graphical-session.target

[Service]
Type=simple
ExecStart=%h/.local/bin/start-dashboard-display.sh
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target dashboard-display.service
UNITEOF

# Юнит второго Sunshine: ждёт сокет X${DISPLAY_NUM} и изолирует /dev/uinput (ввод через XTest строго в :${DISPLAY_NUM})
cat > "$SYSTEMD_DIR/sunshine-dashboard.service" << UNITEOF
[Unit]
Description=Sunshine instance for virtual dashboard display :${DISPLAY_NUM}
BindsTo=dashboard-display.service
After=dashboard-display.service

[Service]
Type=simple
Environment=DISPLAY=:${DISPLAY_NUM}
UnsetEnvironment=XAUTHORITY
InaccessiblePaths=/dev/uinput
ExecStartPre=/bin/sh -c 'for i in \$(seq 1 50); do [ -S /tmp/.X11-unix/X${DISPLAY_NUM} ] && exit 0; sleep 0.2; done; exit 1'
ExecStart=/usr/bin/sunshine %h/.config/sunshine-dashboard/sunshine.conf
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target dashboard-display.service
UNITEOF

# Останавливаем прежние копии, если они запущены


systemctl --user stop sunshine-dashboard.service dashboard-display.service 2>/dev/null || true
pkill -f "sunshine-dashboard/sunshine.conf" 2>/dev/null || true
pkill -f "user-data-dir=$CHROME_PROFILE_DIR" 2>/dev/null || true
pkill -f "Xvfb :${DISPLAY_NUM}([[:space:]]|$)" 2>/dev/null || true
rm -f "/tmp/.X${DISPLAY_NUM}-lock" "/tmp/.X11-unix/X${DISPLAY_NUM}" "$LOCK_FILE"

# При первом запуске открываем профиль на локальном дисплее для входа в Grafana
if [ "$SKIP_LOGIN" -eq 0 ] && [ ! -f "$LOGIN_MARKER" ]; then
  if DISPLAY="$LOGIN_DISPLAY" xdpyinfo >/dev/null 2>&1; then
    echo "Первый запуск: войдите в Grafana в открывшемся окне Chrome на $LOGIN_DISPLAY и полностью закройте его."
    DISPLAY="$LOGIN_DISPLAY" google-chrome \
      --user-data-dir="$CHROME_PROFILE_DIR" \
      --password-store=basic \
      --no-first-run \
      --no-default-browser-check \
      "$DASHBOARD_URL" >/dev/null 2>&1 || true
    touch "$LOGIN_MARKER"
  else
    echo "Предупреждение: дисплей $LOGIN_DISPLAY недоступен, локальный логин в Grafana пропущен." >&2
  fi
fi

systemctl --user daemon-reload
systemctl --user enable --now dashboard-display.service sunshine-dashboard.service

echo "Готово: дисплей :${DISPLAY_NUM} (${WIDTH}x${HEIGHT}), порт Sunshine ${SUNSHINE_PORT} (веб-интерфейс https://localhost:$((SUNSHINE_PORT + 1)))."
