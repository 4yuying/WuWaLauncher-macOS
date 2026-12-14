#!/bin/bash
# This suite never launches the game. Only test processes are reprioritized.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p .build
out="$(mktemp -d "$PWD/.build/tests.XXXXXXXX")"
compiler=(xcrun swiftc -swift-version 6 -O -warnings-as-errors -target arm64-apple-macos14.2)
common=(Sources/Tasks.swift Sources/Audio.swift)
"${compiler[@]}" "${common[@]}" Sources/Policy.swift Tests/PolicyTests.swift -o "$out/PolicyTests"
"$out/PolicyTests"
"${compiler[@]}" "${common[@]}" Sources/Lease.swift Tests/LeaseTests.swift -o "$out/LeaseTests"
"$out/LeaseTests"
"${compiler[@]}" "${common[@]}" Tests/Inspect.swift -o "$out/Inspect"
"$out/Inspect"
"${compiler[@]}" Sources/Metrics.swift "${common[@]}" Sources/{Lease,Policy,Controller,Menu,Input}.swift Tests/SessionTests.swift -o "$out/SessionTests"
"$out/SessionTests"
"${compiler[@]}" Sources/Metrics.swift "${common[@]}" Sources/Policy.swift Tests/Overhead.swift -o "$out/Overhead"
"$out/Overhead"
if [[ "$#" -gt 0 ]]; then
  /usr/bin/python3 -B Tests/Idle.py "$1"
fi
