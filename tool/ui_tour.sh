#!/usr/bin/env bash
# ui_tour.sh - screenshot tour of Xpense Tracker on a running Android emulator.
#
# Drives the app through uiautomator dumps: every tap is found by visible
# label (text, then content-desc), never by fixed coordinates, so it keeps
# working while screens are redesigned. A step whose label is missing is
# logged as SKIP and the tour continues.
#
# Usage:
#   tool/ui_tour.sh <out-dir> [options]
#
# Options:
#   --seed             Settings -> Developer -> Load demo data first (debug builds only)
#   --sign-in          sign in with an email code read from local Mailpit
#   --email ADDR       address for --sign-in (default ui.tour@example.com)
#   --mailpit URL      Mailpit API base (default http://127.0.0.1:54324/api/v1)
#   --passes LIST      comma list of passes (default light,dark,light-scale).
#                      A name starting with "dark" runs in night mode; a name
#                      containing "scale" runs at --scale font scale.
#   --scale N          font scale for scale passes (default 1.3)
#   --scrolls N        screenshots scrolled down per screen (default 2)
#   --settle SECS      wait after each tap/swipe (default 0.9)
#   --serial ID        adb device (default emulator-5554, or $ANDROID_SERIAL)
#   --adb PATH         adb binary (default ~/Library/Android/sdk/platform-tools/adb)
#
# What each pass captures, into <out-dir>/<pass>/NN-name.png:
#   launch; every dock tab with scroll positions; segments and pages opened
#   from each tab (Money -> Loans/Projects, search, group sheets); the "+" tray
#   and each tray entry; Settings and the pages it pushes (Account, Theme,
#   Categories, Backup, About). The log is <out-dir>/tour.log, ending with a
#   list of skipped steps.
#
# Light/dark uses 'cmd uimode night'. The tour first sets the in-app theme to
# System (Settings -> Theme) so the app follows it. Font scale and night mode
# are restored on exit, including on Ctrl-C.
#
# The app must already be installed, e.g.:
#   flutter build apk --debug --dart-define-from-file=env/dev.json
#   adb install -r build/app/outputs/flutter-apk/app-debug.apk
#
# Examples:
#   tool/ui_tour.sh /tmp/tour
#   tool/ui_tour.sh /tmp/tour --seed --sign-in --passes light,dark
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $# -lt 1 || "$1" == -* ]]; then
  sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'
  exit 2
fi

out="$1"; shift
adb="${ADB:-$HOME/Library/Android/sdk/platform-tools/adb}"
serial="${ANDROID_SERIAL:-emulator-5554}"
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  case "${args[$i]}" in
    --adb) adb="${args[$((i + 1))]}" ;;
    --serial) serial="${args[$((i + 1))]}" ;;
  esac
done

command -v python3 >/dev/null || { echo "python3 not found" >&2; exit 1; }
[[ -x "$adb" ]] || { echo "adb not found at $adb (set ADB or --adb)" >&2; exit 1; }
"$adb" -s "$serial" get-state >/dev/null 2>&1 || { echo "device $serial is not connected" >&2; exit 1; }
"$adb" -s "$serial" shell pm path com.example.xpense_traker >/dev/null 2>&1 \
  || { echo "com.example.xpense_traker is not installed on $serial" >&2; exit 1; }

# Belt and braces: the Python side restores these too, but not if it is killed.
font0="$("$adb" -s "$serial" shell settings get system font_scale | tr -d '\r')"
[[ "$font0" =~ ^[0-9.]+$ ]] || font0=1.0
night0="$("$adb" -s "$serial" shell cmd uimode night | tr -d '\r' | grep -q yes && echo yes || echo no)"
restore() {
  "$adb" -s "$serial" shell settings put system font_scale "$font0" >/dev/null 2>&1 || true
  "$adb" -s "$serial" shell cmd uimode night "$night0" >/dev/null 2>&1 || true
}
trap restore EXIT

mkdir -p "$out"
python3 "$here/ui_tour.py" "$out" --adb "$adb" --serial "$serial" "$@"
