#!/bin/bash
set -eu
cd "$(dirname "$0")"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
ln -s "$PWD/tessdata" "$temp/tessdata"
swiftc -swift-version 5 -module-cache-path "${CACHE:-${TMPDIR:-/tmp}/censr-swift-modules}" Localization.swift Engine.swift ChatDetection.swift LocalVision.swift Sample.swift Model.swift Host.swift Views.swift Tests/main.swift -o "$temp/check"
"$temp/check" "$@"
