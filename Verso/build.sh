#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/modules"
swift build -c release --disable-sandbox
bin_dir=$(swift build -c release --show-bin-path)
bundle="$PWD/dist/Verso.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$bin_dir/Verso" "$bundle/Contents/MacOS/Verso"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
cp Resources/Verso.icns "$bundle/Contents/Resources/Verso.icns"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
