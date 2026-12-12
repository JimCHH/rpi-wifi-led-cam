#!/usr/bin/env bash
# Install the NeuroSwift wireless headset on a freshly flashed Raspberry Pi, in one line.
# On the Pi (in a terminal or over SSH), as the normal user, not with sudo:
#
#     curl -fsSL https://raw.githubusercontent.com/JimCHH/rpi-wifi-led-cam/main/install.sh | bash
#
# It installs git, puts this repository in ~/rpi-wifi-led-cam (or updates it),
# then runs the setup scripts for the parts you choose:
#     led       LED control server, autostart, WiFi power-save off, DNS-SD
#               announcement (setup.sh + install-service.sh)        default
#     camera    camera stream through MediaMTX (setup-camera.sh)     default
#     imu       USB IMU relay for NS01-2 (setup-imu.sh)              default
#     hotspot   own WiFi hotspot when no known WiFi is in range (setup-autohotspot.sh)
#               needs HOTSPOT_PASS (8+ characters); HOTSPOT_SSID is optional
#     portal    WiFi setup page on port 8080 (install-portal.sh), needs PORTAL_PASSWORD
# With a terminal it asks which parts to install. Run it again any time to
# update: it pulls the latest version and reinstalls the parts you choose.
#
# Choose without questions:
#     curl -fsSL .../install.sh | bash -s -- --yes led camera imu
#     curl -fsSL .../install.sh | HOTSPOT_PASS=secret123 bash -s -- --yes led camera imu hotspot
# Other options:
#     NSN_DIR=~/somewhere   where the repository goes (default ~/rpi-wifi-led-cam). On a Pi
#                           set up earlier from another folder (such as ~/rpi-wifi-led),
#                           point NSN_DIR there, or the services move to the new copy.
#     NSN_REF=branch        which branch to install (default main)
#     --pause               wait for Enter before closing (used by the desktop installer)
#     check                 only run ./check.sh
#
# Every step is logged to ~/nsn-install.log.

REPO_URL="${NSN_REPO_URL:-https://github.com/JimCHH/rpi-wifi-led-cam.git}"
DEFAULT_PARTS="led camera imu"

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf '!!  %s\n' "$*" >&2; }

pause_if_asked() {
  if [ "${PAUSE:-0}" = 1 ]; then read -r -p "Press Enter to close this window. " _ </dev/tty || true; fi
}

die() { warn "$*"; pause_if_asked; exit 1; }

# --- 1. Get or update the repository, then run the copy inside it -------------

bootstrap() {
  local dir="${NSN_DIR:-$HOME/rpi-wifi-led-cam}" ref="${NSN_REF:-main}"
  command -v apt-get >/dev/null 2>&1 || die "This installer needs Raspberry Pi OS (apt-get was not found)."
  if ! command -v git >/dev/null 2>&1; then
    say "Installing git…"
    sudo DEBIAN_FRONTEND=noninteractive apt-get update -q </dev/null || die "apt-get update failed. Is the Pi online?"
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q git </dev/null || die "Installing git failed."
  fi
  if [ -d "$dir/.git" ]; then
    say "Updating $dir ($ref)…"
    if ! git -C "$dir" fetch -q origin "$ref"; then
      warn "Could not download the latest version; installing the copy already in $dir."
    elif [ -n "$(git -C "$dir" status --porcelain --untracked-files=no)" ]; then
      warn "$dir has local changes; they are kept, and the latest version is not applied."
    elif git -C "$dir" merge-base --is-ancestor HEAD FETCH_HEAD; then
      git -C "$dir" checkout -q -B "$ref" FETCH_HEAD
    else
      warn "$dir has commits that are not on $ref; they are kept, and the latest version is not applied."
    fi
  elif [ -e "$dir" ]; then
    die "$dir exists but is not this repository. Move it away, or set NSN_DIR to another folder."
  else
    say "Downloading the headset software to $dir…"
    git clone -q --branch "$ref" "$REPO_URL" "$dir" </dev/null || die "Download failed. Is the Pi online?"
  fi
  [ -f "$dir/install.sh" ] || die "$dir/install.sh is missing."
  # Read answers from the keyboard, not from the downloaded script.
  if (exec </dev/tty) 2>/dev/null; then
    exec bash "$dir/install.sh" "$@" </dev/tty
  fi
  exec bash "$dir/install.sh" "$@" </dev/null
}

# --- 2. Choose the parts --------------------------------------------------------

ask_parts() {
  local chosen
  chosen="$(whiptail --title "NeuroSwift headset installer" --separate-output --checklist \
    "Choose what to install (space selects, Enter continues):" 16 74 5 \
    led     "LED control, autostart, network announcement" ON \
    camera  "Camera stream" ON \
    imu     "USB IMU relay for NS01-2" ON \
    hotspot "Own WiFi hotspot when no known WiFi is near" OFF \
    portal  "WiFi setup page (port 8080)" OFF \
    3>&1 1>&2 2>&3)" || return 1
  PARTS="$(echo "$chosen" | tr '\n' ' ')"
  if [[ " $PARTS " == *" hotspot "* ]] && [ -z "${HOTSPOT_PASS:-}" ]; then
    HOTSPOT_PASS="$(whiptail --title "Hotspot" --passwordbox \
      "Password for the Pi's own WiFi hotspot (8 or more characters):" 9 70 3>&1 1>&2 2>&3)" || return 1
    export HOTSPOT_PASS
  fi
  if [[ " $PARTS " == *" portal "* ]] && [ -z "${PORTAL_PASSWORD:-}" ]; then
    PORTAL_PASSWORD="$(whiptail --title "WiFi setup page" --passwordbox \
      "Passphrase that protects the WiFi setup page:" 9 70 3>&1 1>&2 2>&3)" || return 1
    export PORTAL_PASSWORD
  fi
}

# --- 3. Run the setup scripts ---------------------------------------------------

RESULTS=()
run_step() {   # run_step <label> <script>
  local label="$1" script="$2" rc
  say "$label ($script)"
  ( cd "$REPO_DIR" && DEBIAN_FRONTEND=noninteractive bash "./$script" ) </dev/null
  rc=$?
  if [ "$rc" = 0 ]; then RESULTS+=("  [ ok ] $label"); else RESULTS+=("  [FAIL] $label ($script exited with $rc)"); FAILED=1; fi
  return "$rc"
}

desktop_shortcuts() {
  local desk
  desk="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
  [ -d "$desk" ] || return 0
  say "Adding shortcuts to the desktop…"
  cat > "$desk/nsn-headset.desktop" <<EOF
[Desktop Entry]
Type=Link
Name=NeuroSwift headset page
Comment=LED, camera and status page of this headset
Icon=applications-internet
URL=http://localhost:5000/
EOF
  cat > "$desk/nsn-headset-check.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Check NeuroSwift headset
Comment=Shows whether the services, the camera and the IMU work
Icon=utilities-system-monitor
Exec=x-terminal-emulator -e bash $REPO_DIR/check.sh --pause
Terminal=false
EOF
  cat > "$desk/nsn-headset-update.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Update NeuroSwift headset
Comment=Downloads the latest version and reinstalls it
Icon=system-software-update
Exec=x-terminal-emulator -e bash $REPO_DIR/install.sh --pause
Terminal=false
EOF
}

main() {
  if [ "$(id -u)" = 0 ]; then
    die "Run this as the normal user, without sudo. It asks for sudo itself when needed."
  fi

  PAUSE=0; YES=0; PARTS=""; CHECK_ONLY=0
  for arg in "$@"; do
    case "$arg" in
      --pause) PAUSE=1 ;;
      --yes|-y) YES=1 ;;
      check) CHECK_ONLY=1 ;;
      led|camera|imu|hotspot|portal) PARTS="$PARTS $arg" ;;
      *) die "Unknown option: $arg  (parts: led camera imu hotspot portal; options: --yes --pause check)" ;;
    esac
  done

  # Piped from curl, or run from a copy outside the repository: fetch the repository first.
  local self="${BASH_SOURCE[0]:-}"
  if [ -z "$self" ] || [ ! -f "$self" ] || [ ! -f "$(dirname "$self")/setup-imu.sh" ]; then
    bootstrap "$@"
  fi
  REPO_DIR="$(cd "$(dirname "$self")" && pwd)"

  if [ "$CHECK_ONLY" = 1 ]; then
    if [ "$PAUSE" = 1 ]; then bash "$REPO_DIR/check.sh" --pause; else bash "$REPO_DIR/check.sh"; fi
    exit $?
  fi

  # Questions first: the dialogs draw on the terminal, so they come before the log copy.
  if [ -z "$PARTS" ]; then
    if [ "$YES" = 0 ] && [ -t 0 ] && command -v whiptail >/dev/null 2>&1; then
      ask_parts || die "Cancelled. Nothing was installed."
    else
      PARTS="$DEFAULT_PARTS"
    fi
  fi
  PARTS=" $(echo $PARTS) "

  local log="$HOME/nsn-install.log"
  ( umask 077; touch "$log" ) && chmod 600 "$log"   # the hotspot step prints its password
  exec > >(tee -a "$log") 2>&1
  echo "---- $(date '+%Y-%m-%d %H:%M:%S') install from $REPO_DIR ($(git -C "$REPO_DIR" log -1 --format='%h %s' 2>/dev/null))"
  echo "Parts:$PARTS"

  if [[ "$PARTS" == *" hotspot "* ]] && [ "${#HOTSPOT_PASS}" -lt 8 ]; then
    die "The hotspot needs HOTSPOT_PASS with 8 or more characters. Nothing was installed."
  fi
  if [[ "$PARTS" == *" portal "* ]] && [ -z "${PORTAL_PASSWORD:-}" ]; then
    die "The WiFi setup page needs PORTAL_PASSWORD. Nothing was installed."
  fi

  say "Checking sudo (enter your password if asked)…"
  sudo -v || die "sudo is needed to install services."

  FAILED=0
  if [[ "$PARTS" == *" led "* ]]; then
    if run_step "LED control: packages" setup.sh; then
      run_step "LED control: service and network" install-service.sh
    else
      RESULTS+=("  [skip] LED control: service and network (needs the packages)")
    fi
  fi
  [[ "$PARTS" == *" camera "* ]]  && run_step "Camera stream" setup-camera.sh
  [[ "$PARTS" == *" imu "* ]]     && run_step "IMU relay" setup-imu.sh
  [[ "$PARTS" == *" hotspot "* ]] && run_step "Hotspot fallback" setup-autohotspot.sh
  [[ "$PARTS" == *" portal "* ]]  && run_step "WiFi setup page" install-portal.sh

  desktop_shortcuts || true

  say "Summary"
  printf '%s\n' "${RESULTS[@]}"
  echo
  bash "$REPO_DIR/check.sh" || true
  echo
  echo "Open from a computer on the same network:  http://$(hostname).local:5000"
  echo "Log of this install: $log"
  if [ "$FAILED" = 0 ]; then
    echo "Restart the Pi once to finish (WiFi power-save, I2C):  sudo reboot"
  else
    echo "Some steps failed; see [FAIL] above and the log. Running this installer again is safe."
  fi

  if [ "$FAILED" = 0 ] && [ -t 0 ] && [ "$YES" = 0 ] && command -v whiptail >/dev/null 2>&1; then
    if whiptail --title "NeuroSwift headset installer" --yesno \
         "Installed. Restart the Pi now to finish?" 8 60 </dev/tty >/dev/tty 2>&1; then
      sudo reboot
    fi
  fi
  pause_if_asked
  exit "$FAILED"
}

main "$@"
