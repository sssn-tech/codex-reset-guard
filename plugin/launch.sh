#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="${GUARD_BUILD_DIR:-$HOME/Library/Caches/CodexResetGuard}"
app="$base/Codex 额度守护.app"
bin="$app/Contents/MacOS/ResetGuard"
if [[ ! -x "$bin" || -n "$(find Sources Icon.swift launch.sh codex-guard -newer "$bin" -print -quit)" ]]; then
  mkdir -p "$base"
  tmp=$(mktemp -d "$base/compile.XXXXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  bundle="$tmp/Guard.app"
  mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
  MACOSX_DEPLOYMENT_TARGET=14.0 xcrun swiftc Sources/*.swift -o "$bundle/Contents/MacOS/ResetGuard"
  mkdir "$tmp/Guard.iconset"
  xcrun swift Icon.swift "$tmp/Guard.iconset"
  iconutil -c icns -o "$bundle/Contents/Resources/Guard.icns" "$tmp/Guard.iconset"
  cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.ss.codex-reset-guard</string>
<key>CFBundleName</key><string>Codex 额度守护</string>
<key>CFBundleExecutable</key><string>ResetGuard</string>
<key>CFBundleIconFile</key><string>Guard.icns</string>
<key>CFBundleVersion</key><string>12</string>
<key>CFBundleShortVersionString</key><string>0.7.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
  cp codex-guard "$bundle/Contents/Resources/codex-guard"
  codesign --force --sign - "$bundle"
  if [[ -e "$app" ]]; then mv "$app" "$tmp/previous.app"; fi
  mv "$bundle" "$app"
fi
if [[ "${1:-}" != "--build-only" ]]; then open "$app"; fi
