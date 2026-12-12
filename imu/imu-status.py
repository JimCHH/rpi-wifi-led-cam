#!/usr/bin/env python3
"""Say whether the IMU relay is sending samples, and if not, why.

Reads the synchronized output (imu-bridge.py, port 4002) for a few seconds and
prints the relay's status line and the sample rate. Runs on the Pi or on any
computer with Python 3:
    python3 imu/imu-status.py                 # this Pi
    python3 imu/imu-status.py 192.168.0.32    # another Pi
    python3 imu/imu-status.py raspberrypi.local 4002 5
Exit status: 0 when samples arrive, 1 otherwise.
"""
import socket
import sys
import time

HEADER = b"# nsn-imu-sync 1 "


def main():
    host = sys.argv[1] if len(sys.argv) > 1 else "127.0.0.1"
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 4002
    secs = float(sys.argv[3]) if len(sys.argv) > 3 else 3.0
    try:
        conn = socket.create_connection((host, port), timeout=3)
    except OSError as e:
        print(f"IMU relay: no answer on {host}:{port} ({e}).")
        print("  On the Pi: systemctl status imu-bridge   (install: ./setup-imu.sh)")
        return 1
    conn.settimeout(0.2)
    buf = b""
    t0 = time.monotonic()
    while time.monotonic() - t0 < secs:
        try:
            data = conn.recv(65536)
        except socket.timeout:
            continue
        except OSError:
            break
        if not data:
            break
        buf += data
    conn.close()

    lines = buf.split(b"\n")
    if not lines or not lines[0].startswith(HEADER):
        print(f"IMU relay: {host}:{port} answered, but not as the IMU relay.")
        return 1
    status = [l.strip().decode("ascii", "replace")[len("# status "):]
              for l in lines[1:] if l.startswith(b"# status ")]
    samples = sum(1 for l in lines[1:-1] if l[:1].isdigit())
    rate = samples / secs
    if status:
        print(f"IMU relay status: {status[-1]}")
    if samples:
        print(f"IMU samples: {rate:.0f} per second. The IMU is streaming.")
        return 0
    print(f"IMU samples: none in {secs:g} s.")
    if not status:
        print("  This relay is older and does not report why; see: journalctl -u imu-bridge -n 30")
    elif "no USB serial device" in status[-1]:
        print("  Plug the IMU into the Pi (through a USB hub if the camera is also connected).")
    elif "sent nothing" in status[-1]:
        print("  Unplug the IMU and plug it in again; check that it is the NeuroSwift IMU.")
    elif "cannot open" in status[-1]:
        print("  The relay cannot open the device; run ./setup-imu.sh again, then reboot.")
    elif "not IMU lines" in status[-1]:
        print("  That device is not the NeuroSwift IMU, or it sends at another baud rate (IMU_BAUD).")
    return 1


if __name__ == "__main__":
    sys.exit(main())
