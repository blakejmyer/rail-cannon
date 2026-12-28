#!/bin/bash
# tools/dev/look.sh what=room cam=0,3,12 at=0,2,0 out=/tmp/x.png
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-/home/user/godot-bin/godot}"
CACHE=.godot/global_script_class_cache.cfg
if [ ! -f "$CACHE" ] || [ -n "$(find src tools addons -name '*.gd' -newer "$CACHE" -print -quit)" ] || [ -n "$(find assets -newer "$CACHE" -type f ! -name '*.import' -print -quit)" ]; then
	"$GODOT" --headless --path . --import 2>&1 | grep -E "SCRIPT ERROR|Parse Error" | head -10
	touch "$CACHE"
fi
timeout "${TIMEOUT:-100}" xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path . --rendering-driver opengl3 --audio-driver Dummy \
	--fixed-fps 60 --resolution "${SIZE:-960x444}" "${SCENE:-res://tools/dev/look.tscn}" -- "$@" 2>&1 \
	| grep -E "SHADER ERROR|^ERROR|^E +[0-9]+|SCRIPT ERROR|saved|tris|Parse Error|^ +at: |^LOOK|\[[0-9]\] " | grep -v "set_use_vsync" | head -${LINES_MAX:-40}
