#!/usr/bin/env bash
# Serves dist/glyphdelve-android.apk over a high-speed public HTTPS tunnel
# (Cloudflare Quick Tunnel via QUIC, falling back to localhost.run) and local
# Wi-Fi HTTP, printing direct URLs and QR codes.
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
  [ -n "${HTTP_PID:-}" ] && kill "$HTTP_PID" 2>/dev/null || true
  [ -n "${TUNNEL_PID:-}" ] && kill "$TUNNEL_PID" 2>/dev/null || true
  [ -n "${LOG:-}" ] && rm -f "$LOG" || true
}
trap cleanup EXIT INT TERM

python3 -m http.server "$PORT" --directory dist >/dev/null 2>&1 &
HTTP_PID=$!

LAN_IP=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1 || true)
if [ -n "$LAN_IP" ]; then
  echo "Local Wi-Fi URL (instant on same network): http://$LAN_IP:$PORT/$APK"
fi

if ! command -v cloudflared >/dev/null 2>&1; then
  echo "Installing cloudflared to ~/.local/bin/cloudflared for unthrottled HTTPS speeds..."
  mkdir -p "$HOME/.local/bin"
  curl -fsSL https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 \
    -o "$HOME/.local/bin/cloudflared"
  chmod +x "$HOME/.local/bin/cloudflared"
fi

LOG=$(mktemp)
if command -v cloudflared >/dev/null 2>&1; then
  echo "Starting high-speed Cloudflare Quick Tunnel..."
  cloudflared tunnel --url "http://localhost:$PORT" --no-autoupdate >"$LOG" 2>&1 &
  TUNNEL_PID=$!
  BASE_URL=""
  for _ in $(seq 1 30); do
    if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
      cat "$LOG" >&2
      exit 1
    fi
    BASE_URL=$(grep -oE 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$LOG" | head -1 || true)
    if [ -n "$BASE_URL" ]; then break; fi
    sleep 0.5
  done
else
  echo "Starting public HTTPS tunnel via localhost.run..."
  ssh -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 -T \
    -R "80:localhost:$PORT" nokey@localhost.run -- --output json >"$LOG" 2>&1 &
  TUNNEL_PID=$!
  BASE_URL=""
  for _ in $(seq 1 30); do
    if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
      cat "$LOG" >&2
      exit 1
    fi
    HOST=$(sed -n 's/.*"address":"\([^"]*\)".*/\1/p' "$LOG" | head -1)
    if [ -n "$HOST" ]; then BASE_URL="https://$HOST"; break; fi
    sleep 0.5
  done
fi

if [ -z "$BASE_URL" ]; then
  echo "Timed out waiting for tunnel:" >&2
  cat "$LOG" >&2
  exit 1
fi

URL="$BASE_URL/$APK"
echo ""
echo "Public HTTPS URL: $URL"
echo ""
if command -v qrencode >/dev/null 2>&1; then
  qrencode -t ANSIUTF8 "$URL"
  echo ""
fi
echo "Press Ctrl+C to stop serving."
wait "$TUNNEL_PID"
