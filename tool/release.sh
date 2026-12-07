#!/usr/bin/env bash
# Release build: checks (UI at -O2), the version check, `dart build cli`, and
# a tarball of the bundle (bin/dmarks + lib/libsqlite3.dylib).
#
#   tool/release.sh   ->  build/dmarks-<version>-macos-arm64.tar.gz
#
# Install: extract anywhere, then symlink bin/dmarks into your PATH.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

pub_version="$(sed -n 's/^version: *//p' pubspec.yaml)"
const_version="$(sed -n "s/^const version = '\(.*\)';/\1/p" lib/src/version.dart)"
if [[ "$pub_version" != "$const_version" ]]; then
  echo "release.sh: pubspec.yaml version ($pub_version) != lib/src/version.dart ($const_version)" >&2
  exit 1
fi

tool/check.sh --release

printf '\n==> dart build cli\n'
rm -rf build/cli
dart build cli --output build/cli

name="dmarks-$pub_version-macos-arm64"
rm -rf "build/$name" "build/$name.tar.gz"
cp -R build/cli/bundle "build/$name"
tar -czf "build/$name.tar.gz" -C build "$name"
rm -rf "build/$name"

printf '\n==> Built build/%s.tar.gz\n' "$name"
tar -tzvf "build/$name.tar.gz"
