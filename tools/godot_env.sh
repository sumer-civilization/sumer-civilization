#!/usr/bin/env bash
# Sourced by the other tools. Resolves the Godot binary and, when no GPU is present
# (cloud containers), points Vulkan at the lavapipe software rasteriser if it is installed.
GODOT_BIN="${GODOT_BIN:-$(command -v godot || command -v godot4 || true)}"
if [ -z "$GODOT_BIN" ]; then
	echo "Godot 4 binary not found. Set GODOT_BIN or put 'godot' on PATH." >&2
	exit 127
fi
if [ -z "${VK_ICD_FILENAMES:-}" ] && [ -f /opt/lavapipe/lvp_icd.json ]; then
	export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
fi
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
