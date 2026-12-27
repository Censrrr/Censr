#!/bin/bash
set -eu
cd "$(dirname "$0")"
bundle="${1:-../Censr.app}"
cache="${CACHE:-${TMPDIR:-/tmp}/censr-swift-modules}"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/"
cp -R tessdata en.lproj zh-Hans.lproj "$bundle/Contents/Resources/"
if test -f Censr.icns; then cp Censr.icns "$bundle/Contents/Resources/"; fi
swiftc -O -swift-version 5 -module-cache-path "$cache" -target "$(uname -m)-apple-macosx14.0" Localization.swift Engine.swift ChatDetection.swift LocalVision.swift Sample.swift Model.swift Views.swift Host.swift main.swift -o "$bundle/Contents/MacOS/Censr"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
