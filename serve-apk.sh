#!/usr/bin/env bash
# Serves dist/glyphdelve-android.apk over a temporary public HTTPS tunnel
# (via localhost.run) and local HTTP, printing direct URLs and a QR code.
#
#   ./serve-apk.sh          -> serves existing dist/glyphdelve-android.apk (builds if missing)
#   ./serve-apk.sh --build  -> rebuilds the APK first, then serves it
set -euo pipefail
cd "$(dirname "$0")"

if [ "${1:-}" = "--build" ] || [ "${1:-}" = "-b" ] || [ ! -f dist/glyphdelve-android.apk ]; then
  ./android/build-apk.sh
fi

PORT=${PORT:-$(python3 -c 'import socket; s=socket.socket(); s.bind(("",0)); print(s.getsockname()[1]); s.close()')}
APK="glyphdelve-android.apk"

cleanup() {
  [ -n "${HTTP_PID:-}" ] && kill "$HTTP_PID" 2>/dev/null || true
  [ -n "${SSH_PID:-}" ] && kill "$SSH_PID" 2>/dev/null || true
  [ -n "${LOG:-}" ] && rm -f "$LOG" || true
}
trap cleanup EXIT INT TERM

python3 -m http.server "$PORT" --directory dist >/dev/null 2>&1 &
HTTP_PID=$!

LAN_IP=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1 || true)
if [ -n "$LAN_IP" ]; then
  echo "Local Wi-Fi URL:  http://$LAN_IP:$PORT/$APK"
fi

echo "Starting public HTTPS tunnel via localhost.run..."
LOG=$(mktemp)
ssh -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 -T \
  -R "80:localhost:$PORT" nokey@localhost.run -- --output json >"$LOG" 2>&1 &
SSH_PID=$!

HOST=""
for _ in $(seq 1 30); do
  if ! kill -0 "$SSH_PID" 2>/dev/null; then
    cat "$LOG" >&2
    exit 1
  fi
  HOST=$(sed -n 's/.*"address":"\([^"]*\)".*/\1/p' "$LOG" | head -1)
  if [ -n "$HOST" ]; then break; fi
  sleep 0.5
done

if [ -z "$HOST" ]; then
  echo "Timed out waiting for localhost.run tunnel:" >&2
  cat "$LOG" >&2
  exit 1
fi

URL="https://$HOST/$APK"
echo ""
echo "Public HTTPS URL: $URL"
echo ""
if command -v qrencode >/dev/null 2>&1; then
  qrencode -t ANSIUTF8 "$URL"
  echo ""
fi
echo "Press Ctrl+C to stop serving."
wait "$SSH_PID"
