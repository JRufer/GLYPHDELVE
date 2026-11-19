#!/usr/bin/env bash
# Serves dist/glyphdelve-android.apk over Tailscale (HTTPS + Tailnet IP),
# a public Cloudflare Quick Tunnel, and local HTTP, printing URLs and QR codes.
#
#   ./serve-apk.sh          -> serves existing dist/glyphdelve-android.apk (builds if missing)
#   ./serve-apk.sh --build  -> rebuilds the APK first, then serves it
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:$PATH"

if [ "${1:-}" = "--build" ] || [ "${1:-}" = "-b" ] || [ ! -f dist/glyphdelve-android.apk ]; then
  ./android/build-apk.sh
fi

PORT=${PORT:-$(python3 -c 'import socket; s=socket.socket(); s.bind(("",0)); print(s.getsockname()[1]); s.close()')}
APK="glyphdelve-android.apk"

cleanup() {
  [ -n "${TS_SERVE:-}" ] && tailscale serve --https=443 off >/dev/null 2>&1 || true
  [ -n "${HTTP_PID:-}" ] && kill "$HTTP_PID" 2>/dev/null || true
  [ -n "${TUNNEL_PID:-}" ] && kill "$TUNNEL_PID" 2>/dev/null || true
  [ -n "${LOG:-}" ] && rm -f "$LOG" || true
}
trap cleanup EXIT INT TERM

python3 -m http.server "$PORT" --directory dist >/dev/null 2>&1 &
HTTP_PID=$!

PRIMARY_URL=""

if command -v tailscale >/dev/null 2>&1; then
  TS_IP=$(tailscale ip -4 2>/dev/null | head -1 || true)
  if [ -n "$TS_IP" ]; then
    echo "Tailscale Direct HTTP:  http://$TS_IP:$PORT/$APK"
    PRIMARY_URL="http://$TS_IP:$PORT/$APK"
  fi
  TS_OUT=$(tailscale serve --bg "$PORT" 2>/dev/null || true)
  TS_HTTPS=$(echo "$TS_OUT" | grep -oE 'https://[a-zA-Z0-9.-]+\.ts\.net' | head -1 || true)
  if [ -n "$TS_HTTPS" ]; then
    TS_SERVE=1
    echo "Tailscale Direct HTTPS: $TS_HTTPS/$APK"
    PRIMARY_URL="$TS_HTTPS/$APK"
  fi
fi

if ! command -v cloudflared >/dev/null 2>&1; then
  echo "Installing cloudflared to ~/.local/bin/cloudflared..."
  mkdir -p "$HOME/.local/bin"
  curl -fsSL https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 \
    -o "$HOME/.local/bin/cloudflared"
  chmod +x "$HOME/.local/bin/cloudflared"
fi

LOG=$(mktemp)
if command -v cloudflared >/dev/null 2>&1; then
  cloudflared tunnel --url "http://localhost:$PORT" --no-autoupdate >"$LOG" 2>&1 &
  TUNNEL_PID=$!
  CF_BASE=""
  for _ in $(seq 1 30); do
    if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then break; fi
    CF_BASE=$(grep -oE 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$LOG" | head -1 || true)
    if [ -n "$CF_BASE" ]; then
      echo "Public Cloudflare URL:  $CF_BASE/$APK"
      [ -z "$PRIMARY_URL" ] && PRIMARY_URL="$CF_BASE/$APK"
      break
    fi
    sleep 0.5
  done
fi

if [ -n "$PRIMARY_URL" ] && command -v qrencode >/dev/null 2>&1; then
  echo ""
  echo "QR Code ($PRIMARY_URL):"
  qrencode -t ANSIUTF8 "$PRIMARY_URL"
  echo ""
fi

echo "Press Ctrl+C to stop serving."
wait "$HTTP_PID"
