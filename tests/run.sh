#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun swiftc plugin/Sources/{Language,Policy,Client,History,Monitor,Control}.swift tests/{SessionTests,Tests}.swift -o build/tests
build/tests
