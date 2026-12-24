#!/bin/bash
# Build release files only from the requested commit. No upload or live service.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd -P)
if [[ "$(git rev-parse --show-toplevel)" != "$root" || -n "$(git status --porcelain)" ]]; then
    echo "Run from a clean Codex Reset Guard checkout to package HEAD." >&2
    exit 1
fi
commit=$(git rev-parse --verify HEAD)
version=$(/usr/bin/python3 -c 'import json; print(json.load(open("plugin/.codex-plugin/plugin.json"))["version"])')
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
arch=$(uname -m)
base="codex-reset-guard-$version"
mkdir -p build/release
tmp=$(mktemp -d "$root/build/package.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
out="$tmp/out"
mkdir "$out"
git archive --format=zip --prefix="$base/" "$commit" > "$out/$base-source.zip"
unzip -q "$out/$base-source.zip" -d "$tmp"
cd "$tmp/$base"
/usr/bin/python3 scripts/check.py
export COPYFILE_DISABLE=1
desktop="$tmp/$base-macos-$arch"
cli="$tmp/$base-cli-macos-$arch"
GUARD_BUILD_DIR="$desktop" /bin/bash plugin/launch.sh --build-only
/bin/bash plugin/build-cli.sh "$cli"
app="$desktop/Codex 额度守护.app"
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist"
cmp plugin/codex-guard "$app/Contents/Resources/codex-guard"
cmp plugin/codex-guard "$cli/codex-guard"
"$cli/codex-guard" --help >/dev/null
otool -L "$cli/codex-guardd" > "$tmp/libraries"
if grep -Eq '/(SwiftUI|AppKit)\.framework/' "$tmp/libraries"; then
    echo "The CLI unexpectedly links desktop UI frameworks" >&2
    exit 1
fi
cp -R plugin/skills "$cli/"
for folder in "$desktop" "$cli"; do
    cp LICENSE SECURITY.md "$folder/"
    name=$(basename "$folder")
    (cd "$tmp" && zip -qr "$out/$name.zip" "$name")
done
cd "$out"
for archive in *.zip; do
    unzip -tq "$archive"
done
shasum -a 256 ./*.zip > SHA256SUMS
shasum -a 256 -c SHA256SUMS
mv ./*.zip SHA256SUMS "$root/build/release/"
echo "Packaged $commit into build/release/ for $arch"
