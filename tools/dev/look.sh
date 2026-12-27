#!/bin/bash
# tools/dev/look.sh what=room cam=0,3,12 at=0,2,0 out=/tmp/x.png
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-/home/user/godot-bin/godot}"
xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path . --rendering-driver opengl3 --audio-driver Dummy \
	--resolution "${SIZE:-960x444}" "${SCENE:-res://tools/dev/look.tscn}" -- "$@" 2>&1 \
	| grep -E "SHADER ERROR|^ERROR|^E +[0-9]+|SCRIPT ERROR|saved|tris|Parse Error|^ +at: |^LOOK|\[[0-9]\] " | grep -v "set_use_vsync" | head -${LINES_MAX:-40}
