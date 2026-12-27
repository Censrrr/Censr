#!/bin/bash
set -eu
cd "$(dirname "$0")"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc -O -swift-version 5 -module-cache-path "${CACHE:-${TMPDIR:-/tmp}/censr-swift-modules}" Engine.swift ChatDetection.swift LocalVision.swift Sample.swift Tests/Evaluate.swift -o "$temp/evaluate"
"$temp/evaluate" "$@"
