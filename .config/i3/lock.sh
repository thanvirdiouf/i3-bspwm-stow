#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Keep this color synchronized with BACKGROUND in picom/lockscreen.frag.
# exec + --nofork preserves xss-lock's sleep descriptor until i3lock is ready.
config_dir=$(CDPATH= cd -- "$(dirname -- "$(readlink -f -- "$0")")" && pwd)
image="$config_dir/lockscreen-image.png"
set -- --nofork --color=1e1e2e
[ ! -r "$image" ] || set -- "$@" --image="$image"
exec i3lock "$@"
