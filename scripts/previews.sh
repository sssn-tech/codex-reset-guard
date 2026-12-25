#!/bin/bash
# Generate only from the isolated PreviewReader fixture, never from the live panel.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build docs/images
xcrun swiftc plugin/Sources/{Language,Policy,Client,History,Monitor,Beacon,Panel}.swift \
    tests/Preview.swift -o build/preview
build/preview
for name in zh en active active-en confirm history forever zero zero-en; do
    cp "build/preview-$name.png" "docs/images/$name.png"
done
