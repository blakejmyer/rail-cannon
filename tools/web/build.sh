#!/usr/bin/env bash
# Builds RailCannon as a web export into build/web, on Vercel or any Linux
# box: fetches the Godot editor and the one web export template it needs,
# imports the project and exports the "Web" preset. Vercel runs this as the
# build command (see vercel.json).
#
#   tools/web/build.sh            then serve build/web
#   GODOT=/path/to/godot tools/web/build.sh    to use an editor you already have
set -euo pipefail

VERSION="${GODOT_VERSION:-4.5.1}"
BASE="https://github.com/godotengine/godot/releases/download/${VERSION}-stable"
cd "$(dirname "$0")/../.."
CACHE="${GODOT_CACHE:-$PWD/.godot-bin}"
TEMPLATES="$HOME/.local/share/godot/export_templates/${VERSION}.stable"
OUT=build/web
mkdir -p "$TEMPLATES" "$OUT"
# keep the editor from importing its own output
touch build/.gdignore

GODOT="${GODOT:-}"
if [ -z "$GODOT" ]; then
	mkdir -p "$CACHE"
	if [ ! -x "$CACHE/godot" ]; then
		echo "Fetching Godot ${VERSION}"
		curl -fsSL -o "$CACHE/godot.zip" "$BASE/Godot_v${VERSION}-stable_linux.x86_64.zip"
		python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$CACHE/godot.zip" "$CACHE"
		mv "$CACHE/Godot_v${VERSION}-stable_linux.x86_64" "$CACHE/godot"
		chmod +x "$CACHE/godot"
		rm "$CACHE/godot.zip"
	fi
	GODOT="$CACHE/godot"
fi
if [ ! -f "$TEMPLATES/web_nothreads_release.zip" ]; then
	echo "Fetching the web export template"
	python3 tools/web/fetch_template.py "$BASE/Godot_v${VERSION}-stable_export_templates.tpz" \
		templates/web_nothreads_release.zip "$TEMPLATES/web_nothreads_release.zip"
fi

echo "Importing"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
echo "Exporting"
rm -f "$OUT"/index.*
"$GODOT" --headless --path . --export-release "Web" "$OUT/index.html" 2>&1 | grep -v "^$" | tail -n 20
# what the page shell needs beside the export
cp web/manifest.json web/icon-180.png web/icon-512.png "$OUT/"
cp assets/fonts/ChakraPetch-SemiBold.ttf "$OUT/font.ttf"
test -s "$OUT/index.wasm"
test -s "$OUT/index.pck"
ls -la "$OUT"
