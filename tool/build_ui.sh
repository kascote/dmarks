#!/usr/bin/env bash
# Builds the web UI into build/ui/: the static files of ui/web/ plus
# main.dart.js compiled with dart compile js. That directory is what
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
dart compile js "${opts[@]}" -o "$out/main.dart.js" "$root/ui/web/main.dart" >/dev/null
rm -f "$out/main.dart.js.deps"
echo "UI built into build/ui/ (${opts[*]})"
