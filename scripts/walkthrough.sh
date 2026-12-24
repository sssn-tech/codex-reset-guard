#!/bin/bash
# Render the SwiftUI panel or the CLI transcript, then encode delta frames.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v ffmpeg >/dev/null || { echo "Install FFmpeg to render the README animation." >&2; exit 1; }
mkdir -p build docs/images
work=$(mktemp -d "$PWD/build/walkthrough.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
demo="${1:-walkthrough}"
case "$demo" in
    walkthrough)
        xcrun swiftc plugin/Sources/{Language,Policy,Client,History,Monitor,Beacon,Panel}.swift \
            tests/Walkthrough.swift -o "$work/render" ;;
    cli)
        xcrun swiftc plugin/Sources/Language.swift tests/TerminalDemo.swift -o "$work/render" ;;
    *) echo "Choose walkthrough or cli" >&2; exit 1 ;;
esac
for lang in zh en; do
    "$work/render" "$work" "$lang"
    ffmpeg -hide_banner -loglevel error -f concat -safe 0 -i "$work/frames.ffconcat" \
        -filter_complex 'split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle' \
        -fps_mode vfr -loop 0 -final_delay 240 -gifflags +offsetting+transdiff "$work/$lang.gif"
done
for lang in zh en; do
    mv "$work/$lang.gif" "docs/images/$demo-$lang.gif"
done
