#!/usr/bin/env bash
# Check the headset after installing: services, the LED page, the camera, the
# IMU, and the network announcement. Changes nothing. Run on the Pi:
#     ./check.sh
# Exit status: 0 when every installed part works, 1 otherwise.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAUSE=0
[ "${1:-}" = "--pause" ] && PAUSE=1
FAILED=0

ok()   { printf '  [ ok ] %s\n' "$*"; }
bad()  { printf '  [FAIL] %s\n' "$*"; FAILED=1; }
note() { printf '  [ -- ] %s\n' "$*"; }

installed() { [ -f "/etc/systemd/system/$1" ] || [ -f "/lib/systemd/system/$1" ] || [ -f "/usr/lib/systemd/system/$1" ]; }

echo "Services:"
for unit in rpi-wifi-led.service mediamtx.service camera-stream.service imu-bridge.service \
            avahi-daemon.service pi-autohotspot.timer wifi-portal.service; do
  if installed "$unit"; then
    state="$(systemctl is-active "$unit" 2>/dev/null)"
    if [ "$state" = "active" ]; then ok "$unit"; else bad "$unit is $state  (logs: journalctl -u ${unit%.service} -n 30)"; fi
  else
    note "$unit not installed"
  fi
done

echo "LED control page:"
if installed rpi-wifi-led.service; then
  if curl -fsS -o /dev/null --max-time 3 http://127.0.0.1:5000/; then ok "http://127.0.0.1:5000 answers"
  else bad "http://127.0.0.1:5000 does not answer"; fi
else
  note "not installed"
fi

echo "Camera:"
if installed camera-stream.service; then
  if ls /dev/video* >/dev/null 2>&1; then ok "video device present: $(ls /dev/video* | head -3 | tr '\n' ' ')"
  else bad "no /dev/video* device: plug in the camera"; fi
  if ss -ltn 2>/dev/null | grep -q ':8554 '; then ok "RTSP server listening on 8554"
  else bad "nothing listens on 8554 (MediaMTX)"; fi
else
  note "not installed"
fi

echo "IMU:"
if installed imu-bridge.service; then
  if python3 "$REPO_DIR/imu/imu-status.py" 127.0.0.1 4002 3 | sed 's/^/  /'; then :; else FAILED=1; fi
else
  note "not installed"
fi

echo "Network announcement (_nsn-cam._tcp):"
if [ -f /etc/avahi/services/nsn-cam.service ]; then
  ok "$(grep -o '<txt-record>[^<]*' /etc/avahi/services/nsn-cam.service | sed 's/<txt-record>//' | tr '\n' ' ')"
else
  note "not installed"
fi

echo "This Pi: $(hostname).local  $(hostname -I 2>/dev/null | awk '{print $1}')"
if [ "$FAILED" = 0 ]; then echo "Result: everything installed works."; else echo "Result: see [FAIL] above."; fi

if [ "$PAUSE" = 1 ]; then read -r -p "Press Enter to close this window. " _ || true; fi
exit "$FAILED"
