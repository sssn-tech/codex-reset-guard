#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
target="${1:-$PWD/../build/cli}"
mkdir -p "$target"
tmp=$(mktemp -d "$target/compile.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
MACOSX_DEPLOYMENT_TARGET=14.0 xcrun swiftc -DCLI_ONLY Sources/{Language,Policy,Client,History,Monitor,Control,Service}.swift -o "$tmp/codex-guardd"
cp codex-guard "$tmp/codex-guard"
mv "$tmp/codex-guardd" "$target/codex-guardd"
mv "$tmp/codex-guard" "$target/codex-guard"
