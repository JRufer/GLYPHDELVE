#!/bin/bash
# build_film.sh <scene.js> <assets.js> <out.html> [title]: one self-contained page
set -e
D=$(cd "$(dirname "$0")" && pwd); S=$(realpath "$1"); OUT=$(realpath -m "$3")
ENTRY=$(mktemp -p "$D" .entry-XXXX.js)
printf "import scene from '%s';\nimport { runFilm } from './film_runtime.js';\nrunFilm(scene);\n" "$S" > "$ENTRY"
(cd "$D" && npx esbuild "$ENTRY" --bundle --minify --format=iife --outfile="$ENTRY.out" --log-level=error)
python3 - "$2" "$ENTRY.out" "$OUT" "${4:-GLYPHDELVE film}" <<'PY'
import sys
a, app, out, title = sys.argv[1:5]
page = f'''<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title><style>html,body{{margin:0;height:100%;background:#000;overflow:hidden}}canvas{{display:block}}</style></head>
<body><script>{open(a).read()}</script><script>{open(app).read().replace("</script", "<\\/script")}</script></body></html>'''
open(out, 'w').write(page)
PY
rm -f "$ENTRY" "$ENTRY.out"; echo "built $OUT"
