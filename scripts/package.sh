#!/bin/zsh
# Makes dist/scan.edit-<version>.zip, ready to attach to a GitHub release.
set -e
ROOT="${0:A:h:h}"
VERSION="$(cat "$ROOT/VERSION")"
# Release builds never use this Mac's private settings.
mv "$ROOT/app/local.config" "$ROOT/app/local.config.hold" 2>/dev/null || true
trap 'mv "$ROOT/app/local.config.hold" "$ROOT/app/local.config" 2>/dev/null || true' EXIT
"$ROOT/app/build.sh"
mkdir -p "$ROOT/dist"
ZIP="$ROOT/dist/scan.edit-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$ROOT/app/build/scan.edit.app" "$ZIP"
shasum -a 256 "$ZIP"
echo "Packaged: $ZIP"
