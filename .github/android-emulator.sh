#!/usr/bin/env bash
# An Android emulator with no window, for the integration tests: the
# system image and the AVD are made on first use, then reused if they are
# still there. Every boot wipes the AVD's data, so each run installs the
# app on a device that has never seen it.
#
#   SYSTEM_IMAGE='system-images;android-36;google_apis;x86_64' \
#     .github/android-emulator.sh start     # prints the serial when ready
#   .github/android-emulator.sh stop
#
# Needs ANDROID_HOME (set on GitHub's Ubuntu runners) and, for start, KVM:
# on a runner it opens /dev/kvm with sudo, as the emulator needs. Off a
# runner, EMULATOR_PORT and ANDROID_USER_HOME keep it apart from the
# machine's other emulators and AVDs.
set -euo pipefail
sdk="${ANDROID_HOME:?ANDROID_HOME is not set}"
avd=gerfaut-ci
# avdmanager writes the AVD under ANDROID_USER_HOME, or under
# $XDG_CONFIG_HOME/.android when that is unset and ~/.android does not
# exist yet, as on a fresh runner; the emulator looks for it in
# ANDROID_AVD_HOME. Both are set, to the same folder.
export ANDROID_USER_HOME="${ANDROID_USER_HOME:-$HOME/.android}"
export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
avd_home="$ANDROID_AVD_HOME"
port="${EMULATOR_PORT:-5554}"
serial="emulator-$port"
log="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/android-emulator-$port.log"
pidfile="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/android-emulator-$port.pid"
adb="$sdk/platform-tools/adb"

case "${1:-}" in
  start)
    image="${SYSTEM_IMAGE:?SYSTEM_IMAGE is not set}"
    tools="$sdk/cmdline-tools/latest/bin"

    [ -e /dev/kvm ] || { echo "::error::no /dev/kvm on this machine: the emulator would crawl"; exit 1; }
    # A runner's user is not in the kvm group; a udev rule would apply
    # later than this check, the mode set here applies at once. Never a
    # password prompt: where sudo asks for one, the check below fails.
    [ -w /dev/kvm ] || sudo -n chmod 0666 /dev/kvm || true
    [ -w /dev/kvm ] || { echo "::error::/dev/kvm is not writable: the emulator would crawl"; exit 1; }

    if [ ! -d "$sdk/${image//;//}" ]; then
      "$tools/sdkmanager" --install "$image" > /dev/null
    fi
    [ -x "$sdk/emulator/emulator" ] || "$tools/sdkmanager" --install emulator > /dev/null

    # A phone's screen, 1080 by 2400.
    if [ ! -d "$avd_home/$avd.avd" ]; then
      echo no | "$tools/avdmanager" create avd --name "$avd" --package "$image" --device pixel_6 > /dev/null
    fi

    "$sdk/emulator/emulator" -avd "$avd" -port "$port" -no-window -no-audio -no-boot-anim \
      -no-snapshot -wipe-data -gpu swiftshader_indirect \
      -camera-back none -camera-front none > "$log" 2>&1 &
    echo $! > "$pidfile"

    # Booted when Android says so and the package manager answers, which
    # the app's installation needs. Ten minutes at most, and a dead
    # emulator stops the wait at once.
    booted() {
      [ "$("$adb" -s "$serial" shell getprop sys.boot_completed 2> /dev/null | tr -d '\r')" = 1 ] &&
        "$adb" -s "$serial" shell pm path android > /dev/null 2>&1
    }
    deadline=$((SECONDS + 600))
    until booted; do
      if ! kill -0 "$(cat "$pidfile")" 2> /dev/null; then
        echo "::error::the emulator stopped while booting"
        tail -n 40 "$log"
        exit 1
      fi
      if [ "$SECONDS" -ge "$deadline" ]; then
        echo "::error::the emulator did not boot in 10 minutes"
        tail -n 40 "$log"
        exit 1
      fi
      sleep 3
    done

    # The screen awake and unlocked. Animations stay on, as on a phone out
    # of the box: turned off, they would put the app in its reduced-motion
    # layout for every test.
    "$adb" -s "$serial" shell svc power stayon true
    "$adb" -s "$serial" shell input keyevent 82
    echo "$serial booted in ${SECONDS} s"
    ;;
  stop)
    "$adb" -s "$serial" emu kill 2> /dev/null || true
    if [ -f "$pidfile" ]; then
      pid=$(cat "$pidfile")
      for _ in $(seq 30); do
        kill -0 "$pid" 2> /dev/null || exit 0
        sleep 1
      done
      kill "$pid" 2> /dev/null || true
    fi
    ;;
  *)
    echo "usage: $0 start|stop" >&2
    exit 2
    ;;
esac
