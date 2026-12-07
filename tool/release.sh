#!/usr/bin/env bash
# Regenerates the embedded UI, checks everything, and builds build/dmarks.
set -euo pipefail
cd "$(dirname "$0")/.."
dart run tool/embed.dart
dart format --set-exit-if-changed . >/dev/null
dart analyze --fatal-infos
dart test
mkdir -p build
dart compile exe bin/dmarks.dart -o build/dmarks
ls -lh build/dmarks
