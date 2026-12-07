#!/usr/bin/env bash
# Everything a change must pass: build the UI, embed it, format, analyze and
# test the whole workspace (VM, plus Chrome for @TestOn('browser') files).
# A fresh clone runs this before `dart analyze` works: assets.g.dart is
# build output.
#
#   tool/check.sh [--release]   (--release builds the UI with -O2)
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

# Chrome for `dart test -p chrome` (headless). Honour CHROME_EXECUTABLE.
if [[ -z "${CHROME_EXECUTABLE:-}" && -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ]]; then
  export CHROME_EXECUTABLE="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
fi

step() { printf '\n==> %s\n' "$*"; }

step 'dart pub get'
dart pub get >/dev/null

step 'build UI'
tool/build_ui.sh "$@"

step 'embed UI'
dart run tool/embed.dart

step 'dart format (check)'
dart format --output=none --set-exit-if-changed .

step 'dart analyze'
dart analyze --fatal-infos --fatal-warnings .

for dir in . packages/* ui; do
  [[ -d "$dir/test" ]] || continue
  all="$(find "$dir/test" -name '*_test.dart' | sort)"
  browser="$(grep -rls "@TestOn('browser')" "$dir/test" --include='*_test.dart' | sort || true)"

  if [[ -n "$(comm -23 <(echo "$all") <(echo "$browser"))" ]]; then
    step "VM tests: $dir"
    (cd "$dir" && dart test -p vm)
  fi
  if [[ -n "$browser" ]]; then
    step "Chrome tests: $dir"
    (cd "$dir" && dart test -p chrome)
  fi
done

step 'All checks passed'
