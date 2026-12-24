#!/usr/bin/env bash
set -euo pipefail

KEEP_CHROME_PROFILE=0
KEEP_SUNSHINE_STATE=0

for arg in "$@"; do
  case "$arg" in
    --keep-chrome-profile)
      KEEP_CHROME_PROFILE=1
      ;;
    --keep-sunshine-state)
      KEEP_SUNSHINE_STATE=1
      ;;
    --keep-state)
      KEEP_CHROME_PROFILE=1
      KEEP_SUNSHINE_STATE=1
      ;;
    *)
      echo "Неизвестный параметр: $arg" >&2
      echo "Использование: $0 [--keep-chrome-profile] [--keep-sunshine-state] [--keep-state]" >&2
      exit 1
      ;;
  esac
done

BIN_DIR="$HOME/.local/bin"
SYSTEMD_DIR="$HOME/.config/systemd/user"
SUNSHINE_CONF_DIR="$HOME/.config/sunshine-dashboard"
CHROME_PROFILE_DIR="$HOME/.config/chrome-dashboard"
ENV_FILE="$SUNSHINE_CONF_DIR/dashboard.env"

DISPLAY_NUM=1
LOCK_FILE="/tmp/sunshine-dashboard-display-1.lock"
if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi

systemctl --user disable --now sunshine-dashboard.service dashboard-display.service 2>/dev/null || true
systemctl --user reset-failed sunshine-dashboard.service dashboard-display.service 2>/dev/null || true

rm -f "$SYSTEMD_DIR/sunshine-dashboard.service" "$SYSTEMD_DIR/dashboard-display.service"
systemctl --user daemon-reload 2>/dev/null || true

pkill -f "sunshine-dashboard/sunshine.conf" 2>/dev/null || true
pkill -f "user-data-dir=$CHROME_PROFILE_DIR" 2>/dev/null || true
pkill -f "Xvfb :${DISPLAY_NUM}([[:space:]]|$)" 2>/dev/null || true

rm -f "$BIN_DIR/start-dashboard-display.sh"
rm -f "/tmp/.X${DISPLAY_NUM}-lock" "/tmp/.X11-unix/X${DISPLAY_NUM}" "$LOCK_FILE"

if [ "$KEEP_SUNSHINE_STATE" -eq 1 ] && [ -d "$SUNSHINE_CONF_DIR" ]; then
  find "$SUNSHINE_CONF_DIR" -mindepth 1 -maxdepth 1 \
    ! -name 'sunshine_state.json' \
    ! -name 'apps.json' \
    -exec rm -rf {} +
else
  rm -rf "$SUNSHINE_CONF_DIR"
fi

if [ "$KEEP_CHROME_PROFILE" -eq 0 ]; then
  rm -rf "$CHROME_PROFILE_DIR"
fi

echo "Удаление завершено."
