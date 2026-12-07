#!/usr/bin/env bash
# Builds the web UI into build/ui/: the static files of ui/web/ plus each
# page's script, compiled with dart compile js: ui/web/<page>.dart becomes
# <page>.dart.js (main for index.html, add for add.html). That directory is what
# tool/embed.dart embeds and what `dmarks serve --web-dir build/ui` serves.
#
#   tool/build_ui.sh [--release]
#
#   --release   -O2 and no source maps (default: -O1 with source maps)
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root/build/ui"
opts=(-O1)
case "${1:-}" in
  --release) opts=(-O2 --no-source-maps) ;;
  '') ;;
  *) echo "build_ui.sh: unknown argument: $1" >&2; exit 2 ;;
esac

rm -rf "$out"
mkdir -p "$out"
(cd "$root/ui/web" && find . -type f ! -name '*.dart' ! -name '.*' -exec cp {} "$out/{}" \;)
for entry in "$root"/ui/web/*.dart; do
  name="$(basename "$entry")"
  dart compile js "${opts[@]}" -o "$out/$name.js" "$entry" >/dev/null
  rm -f "$out/$name.js.deps"
done
echo "UI built into build/ui/ (${opts[*]})"
