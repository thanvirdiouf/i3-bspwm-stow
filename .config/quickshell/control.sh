#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Preserve the Stow symlink path used by i3 for Quickshell IPC.
# Keep X11 usable before the first Guix activation or after rollback.
case "${1:-}" in
    bar|monitor|workspaceNext|workspacePrevious|picom)
        if [ -d "$HOME/.guix-home/profile/bin" ]; then
            PATH="$HOME/.guix-home/profile/bin:$PATH"
        fi ;;
esac
run_graphical() {
    case "$(readlink -f "$(command -v "$1")")" in
        /nix/store/*) exec nixGL "$@" ;;
        *) exec "$@" ;;
    esac
}
case "${1:-}" in
    bar) run_graphical quickshell --no-duplicate ;;
    launcher) exec rofi -show drun ;;
    monitor|workspaceNext|workspacePrevious)
        config_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -L)
        if quickshell ipc --path "$config_dir/shell.qml" call desktop "$1" 2>/dev/null; then exit 0; fi
        exec i3-nagbar -t warning -m 'Start Quickshell to open the desktop panel.' ;;
    picom) shift
        set -eu; config_dir=$(CDPATH= cd -- "$(dirname -- "$(readlink -f -- "$0")")"/../picom && pwd)
        compositor=$(command -v picom)
        major=$("$compositor" --version | sed -n 's/^v\{0,1\}\([0-9][0-9]*\).*/\1/p' | head -n 1)
        config="$config_dir/picom.conf"
        case "$major" in
            '') printf '%s\n' "Cannot determine Picom version: $compositor" >&2; exit 1 ;;
            *) if [ "$major" -lt 12 ]; then config="$config_dir/legacy.conf"; fi ;;
        esac
        run_graphical "$compositor" --config "$config" "$@" ;;
    kitty) shift
        if [ -n "${PYTHONPYCACHEPREFIX:-}" ]; then exec kitty "$@"; fi
        # The distro package lacks the optimized bytecode Kitty requests on startup.
        export PYTHONPYCACHEPREFIX="${XDG_CACHE_HOME:-$HOME/.cache}/kitty/pycache"
        exec kitty -o 'env=PYTHONPYCACHEPREFIX' "$@" ;;
    resources) shift
        # Compile once per source version. Concurrent shell instances publish atomically.
        set -eu; src=$(dirname -- "$(readlink -f -- "$0")")/resources.c
        cache=${XDG_CACHE_HOME:-$HOME/.cache}/quickshell
        mkdir -p -- "$cache"
        digest=$(sha256sum -- "$src")
        bin="$cache/resources-$(uname -m)-${digest%% *}"
        if [ ! -x "$bin" ]; then
            tmp=$(mktemp -- "$cache/.resources-XXXXXX"); trap 'rm -f -- "$tmp"' EXIT
            cc -std=c11 -O2 -Wall -Wextra "$src" -o "$tmp" $(pkg-config --cflags --libs glib-2.0) -lm
            chmod 0755 "$tmp"
            mv -f -- "$tmp" "$bin"
        fi
        exec "$bin" "$@" ;;
esac

# Power, hardware and tray commands use Bash. Keep the IPC commands above usable from sh.
if [ -z "${BASH_VERSION:-}" ]; then exec bash "$0" "$@"; fi
command=${1:-}; shift || :
case $command in
    power)
        unit=rofi-wake-lock.service
        menu=(rofi -dmenu -i -theme "$HOME/.config/rofi/config.rasi")
        if systemctl --user is-active --quiet "$unit"; then active=true; wake="󰅶 Wake Lock On · Turn Off"
        else active=false; wake="󰅶 Wake Lock Off · Turn On"; fi
        theme='mainbox {spacing: 1%;} window {width: calc(20% max 300px); height: 32%; background-image: none; padding: 1%;} entry {enabled: false;} listview {lines: 5;} element {padding: calc(1% + 4px) 1%;}'
        chosen=$(printf '%s\n' '⏻ Power Off' '⟳ Reboot' '⏾ Suspend' '➜ Log Out' "$wake" | "${menu[@]}" -no-custom -theme-str "$theme" -p Power)
        confirm_action() {
            local theme='window {width: 15%; height: 25%; background-image: none; padding: 1%;} entry {enabled: false;} listview {lines: 2;}'
            [[ $(printf 'Yes\nNo' | "${menu[@]}" -theme-str "$theme" -p "$1?") == Yes ]]
        }
        case "$chosen" in
            "$wake")
                if "$active"; then systemctl --user stop "$unit" || rofi -e "Could not turn off the wake lock."
                elif ! systemd-run --user --quiet --collect --unit="$unit" --service-type=notify --property=TimeoutStartSec=10s \
                    --setenv="DISPLAY=$DISPLAY" --setenv="XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}" \
                    -- python3 "$(dirname -- "${BASH_SOURCE[0]}")/desktop.py" wake-lock; then rofi -e "Could not turn on the wake lock."; fi ;;
            '⏻ Power Off') confirm_action "Power Off" && systemctl poweroff ;;
            '⟳ Reboot') confirm_action Reboot && systemctl reboot ;;
            '⏾ Suspend') confirm_action Suspend && systemctl suspend ;;
            '➜ Log Out') confirm_action "Log Out" && loginctl kill-session $XDG_SESSION_ID ;;
            *) exit 1 ;;
        esac ;;
    battery)
        supply=/sys/class/power_supply
        read -r capacity < "$supply/BAT1/capacity" || exit 1
        read -r status < "$supply/BAT1/status" || exit 1
        [[ $capacity =~ ^[0-9]+$ ]] || exit 1
        capacity=$((10#$capacity)); (( capacity <= 100 )) || exit 1
        online=0; [[ ! -r $supply/ACAD/online ]] || read -r online < "$supply/ACAD/online"
        icons=(    ); icon=${icons[capacity * 5 / 101]}
        if [[ $status == Full || $capacity == 100 ]]; then icon=
        elif [[ $status == Charging ]]; then icon=
        elif [[ $online == 1 ]]; then icon=
        fi
        color=
        if [[ $online != 1 && $status != Charging ]]; then
            if (( capacity <= 15 )); then color=${2:-#A54242}; elif (( capacity <= 30 )); then color=${1:-#E5C07B}; fi
        fi
        printf '%s%s%% %s%s\n' "${color:+%{F$color\}}" "$capacity" "$icon" "${color:+%{F-\}}" ;;
    brightness)
        bus=3 # Acer PM161Q B1 on HDMI
        exec 9>"${XDG_RUNTIME_DIR:-/tmp}/polybar-brightness-${UID}-${bus}.lock"
        flock -w 10 9 || exit 1
        case "${1:-read}" in
            up) LC_ALL=C ddcutil --bus "$bus" setvcp 10 + 5; exit $? ;;
            down) LC_ALL=C ddcutil --bus "$bus" setvcp 10 - 5; exit $? ;;
            read) ;;
            *) exit 2 ;;
        esac
        for attempt in 1 2 3; do
            if output=$(LC_ALL=C ddcutil --bus "$bus" --brief getvcp 10); then
                while read -r type code format value _; do
                    if [[ $type == VCP && $code == 10 && $format == C && $value =~ ^[0-9]+$ ]]; then
                        printf '%s\n' "$value"; exit 0
                    fi
                done <<< "$output"
            fi
            (( attempt == 3 )) || sleep 0.2
        done
        exit 1 ;;
    tray-bridge)
        set -euo pipefail
        bridge=$(command -v xembedsniproxy || command -v xembed-sni-proxy || true)
        if [[ -z "$bridge" ]]; then bridge="${XDG_DATA_HOME:-$HOME/.local/share}/quickshell/xembed-sni-proxy/xembedsniproxy"; fi
        if [[ ! -x "$bridge" ]]; then printf '%s\n' 'Legacy tray bridge missing: run bash ~/.config/quickshell/control.sh install-tray-bridge' >&2; exit 1; fi
        # Isolate the system Qt 5 bridge from Quickshell Qt 6.
        exec env -u QT_PLUGIN_PATH -u QT_QPA_PLATFORM_PLUGIN_PATH -u QML2_IMPORT_PATH -u QML_IMPORT_PATH -u LD_LIBRARY_PATH "$bridge" ;;
    install-tray-bridge)
        set -euo pipefail
        destination="${XDG_DATA_HOME:-$HOME/.local/share}/quickshell/xembed-sni-proxy"
        temporary=$(mktemp -d)
        trap 'rm -rf -- "$temporary"' EXIT
        if (( $# > 1 )); then printf 'Usage: %s install-tray-bridge [plasma-workspace.deb]\n' "$0" >&2; exit 2; fi
        if (( $# == 1 )); then
            archive=$(realpath -- "$1")
        else
            (cd "$temporary" && apt-get download plasma-workspace)
            shopt -s nullglob
            archives=("$temporary"/plasma-workspace_*.deb)
            if (( ${#archives[@]} != 1 )); then printf '%s\n' 'Expected one plasma-workspace package.' >&2; exit 1; fi
            archive=${archives[0]}
        fi
        dpkg-deb --extract "$archive" "$temporary/package"
        binary="$temporary/package/usr/bin/xembedsniproxy"
        if [[ ! -x "$binary" ]]; then printf '%s\n' 'This package does not contain usr/bin/xembedsniproxy.' >&2; exit 1; fi
        dependencies=$(ldd "$binary")
        if [[ "$dependencies" == *'not found'* ]]; then
            printf '%s\n' "$dependencies" >&2
            printf '%s\n' 'Install the missing runtime libraries before installing the bridge.' >&2
            exit 1
        fi
        install -d "$destination"
        install -m 755 "$binary" "$destination/xembedsniproxy"
        install -m 644 "$temporary/package/usr/share/doc/plasma-workspace/copyright" "$destination/copyright"
        dpkg-deb --field "$archive" Package Version Architecture > "$destination/package.txt"
        printf 'Installed tray bridge at %s\n' "$destination/xembedsniproxy" ;;
    *) printf '%s\n' 'Usage: control.sh bar|launcher|monitor|workspaceNext|workspacePrevious|picom|kitty|resources|power|battery|brightness|tray-bridge|install-tray-bridge' >&2; exit 2 ;;
esac
