#!/bin/zsh
# Builds scan.edit.app into app/build/. With --install it also copies it to ~/Applications.
# Needs the Xcode Command Line Tools (xcode-select --install). Run again after changing index.html or main.swift.
set -e
HERE="${0:A:h}"
ROOT="${HERE:h}"
OUT="$HERE/build/scan.edit.app"
VERSION="$(cat "$ROOT/VERSION" 2>/dev/null || echo 1.0.0)"
BUNDLE_ID="app.scanedit"
LEGACY_PATHS=0
AUTO_CLAUDE_CODE=0   # private builds only: see main.swift
[ -f "$HERE/local.config" ] && source "$HERE/local.config"   # optional, per-Mac overrides

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "The Swift compiler isn't installed. Run:  xcode-select --install   then try again." >&2; exit 1
fi
# Use the default macOS SDK, or, if the installed Swift compiler is too old for it, the newest one it can use.
mkdir -p "$HERE/build/obj"
print 'import Cocoa' > "$HERE/build/obj/probe.swift"
SDK=""
for s in "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)" $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk(N) /Applications/Xcode*.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX[0-9]*.sdk(N) 2>/dev/null | sort -rV); do
  [ -d "$s" ] || continue
  if xcrun swiftc -sdk "$s" -target arm64-apple-macos13 -typecheck "$HERE/build/obj/probe.swift" >/dev/null 2>&1; then SDK="$s"; break; fi
done
[ -z "$SDK" ] && { echo "No macOS SDK works with this Swift compiler. Update the Command Line Tools (Software Update) and try again." >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" "$HERE/build/obj"
# One app for Apple silicon and Intel Macs.
ARCHS=(arm64 x86_64)
BINS=()
for a in $ARCHS; do
  xcrun swiftc -O -sdk "$SDK" -target "$a-apple-macos13" -o "$HERE/build/obj/scan.edit-$a" "$HERE/main.swift"
  BINS+="$HERE/build/obj/scan.edit-$a"
done
lipo -create $BINS -output "$OUT/Contents/MacOS/scan.edit"

cp "$ROOT/index.html" "$OUT/Contents/Resources/index.html"
cp "$HERE/AppIcon.icns" "$OUT/Contents/Resources/AppIcon.icns"
LEGACY_KEY=""
[ "$LEGACY_PATHS" = "1" ] && LEGACY_KEY="<key>ScanEditLegacyPaths</key><true/>"
[ "$AUTO_CLAUDE_CODE" = "1" ] && LEGACY_KEY="$LEGACY_KEY<key>ScanEditAutoClaudeCode</key><true/>"
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>scan.edit</string>
  <key>CFBundleDisplayName</key><string>scan.edit</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>scan.edit</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
  <key>NSHumanReadableCopyright</key><string>MIT licence</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  $LEGACY_KEY
</dict></plist>
PLIST
codesign --force --deep -s - "$OUT"   # ad-hoc signature (not notarised)
echo "Built: $OUT ($VERSION)"

if [ "$1" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  if [ "$LEGACY_PATHS" = "1" ]; then rm -rf "$HOME/Applications/Film Scan Fixer.app"; fi
  rm -rf "$HOME/Applications/scan.edit.app"
  cp -R "$OUT" "$HOME/Applications/"
  echo "Installed: $HOME/Applications/scan.edit.app"
fi
