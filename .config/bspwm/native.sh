#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu; config_dir=${0%/*}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/spectre-desktop-helpers
case ${1-} in
    build)
        shift
        command -v cargo >/dev/null 2>&1 || export PATH=${CARGO_HOME:-$HOME/.cargo}/bin:$PATH
        mkdir -p -- "$cache/bin"; exec 9>"$cache/build.lock"; flock 9
        cargo build --locked --release --manifest-path "$config_dir/native/Cargo.toml" --target-dir "$cache/target" "$@"
        # Keep each entry point atomic and share one executable inode.
        tmp=$(mktemp -d -- "$cache/bin/.build-XXXXXX"); trap 'rm -rf -- "$tmp"' EXIT
        install -m 755 -- "$cache/target/release/spectre-desktop-helpers" "$tmp/helpers"
        for helper in scroll window-rules super-release; do
            ln "$tmp/helpers" "$tmp/$helper"; mv -f -- "$tmp/$helper" "$cache/bin/$helper"
        done
        exit ;;
    scroll|super-release) helper=$1; shift ;;
    [0-9]*) helper=window-rules ;; # bspwm passes the X11 window ID first.
    *) printf '%s\n' 'Usage: native.sh build | scroll next|prev | super-release' >&2; exit 2 ;;
esac
if [ -x "$cache/bin/$helper" ]; then exec "$cache/bin/$helper" "$@"; fi
case $helper in
    scroll) exec python3 -S "$config_dir/../../.local/lib/workspaces.py" scroll "$@" ;;
    *) exec python3 -S "$config_dir/../quickshell/desktop.py" "$helper" "$@" ;;
esac
