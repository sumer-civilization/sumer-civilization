#!/usr/bin/env bash
# Renders a scene with the real Forward+ renderer and saves a screenshot.
# Usage: tools/shot.sh <res://scene.tscn | ""> <out.png> [frames=40] [extra user args...]
#   An empty scene argument runs the project's main scene.
#   Extra user args are passed after "--" and are readable via OS.get_cmdline_user_args().
# Needs a display: uses xvfb-run when DISPLAY is unset.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/godot_env.sh"
scene="${1:-}"; out="${2:?output png path required}"; frames="${3:-40}"
shift $(( $# < 3 ? $# : 3 ))
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
mkdir -p "$(dirname "$out")"
cmd=("$GODOT_BIN" --path "$PROJECT_DIR" --resolution "${SHOT_RES:-1600x900}" --audio-driver Dummy)
[ -n "$scene" ] && cmd+=("$scene")
cmd+=(-- "--shot=$out" "--frames=$frames" "$@")
if [ -z "${DISPLAY:-}" ]; then
	exec xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}"
else
	exec "${cmd[@]}"
fi
