#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
work="${TARGET_TEMP_DIR:-${TMPDIR:-/tmp}}/BugChaserChecks"
mkdir -p "$work"
run="$(mktemp -d "$work/run.XXXXXXXX")"
trap 'rm -rf "$run"' EXIT
export TMPDIR="$run" HOME="$run" CFFIXED_USER_HOME="$run"
cp Resources/*.json "$run/"

compile_checks() {
    export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
    export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
    platform="$(xcrun --sdk macosx --show-sdk-platform-path)"
    frameworks="$platform/Developer/Library/Frameworks"
    runtime="$platform/Developer/usr/lib"

    xcrun --sdk macosx swiftc -swift-version 5 -warnings-as-errors -Onone -whole-module-optimization -D HOST_TESTS \
        -sdk "$SDKROOT" -target "$(uname -m)-apple-macosx14.0" \
        -module-cache-path "$work/modules" -F "$frameworks" -I "$runtime" -L "$runtime" \
        -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$runtime" \
        Models/*.swift Services/*.swift Tests/BugChaserTests.swift Tests/Host/Runner.swift "$@" \
        -o "$run/checks"
}

# The Xcode host target and the no-argument command only compile the unit suite.
if [ "$#" -eq 0 ]; then
    compile_checks
elif [ "$#" -eq 2 ] && [ "$1" = "--built" ]; then
    cp "$2" "$run/checks"
    shift 2
elif [ "$#" -eq 1 ]; then
    compile_checks -D FUNCTIONAL_FUZZ Tests/SeededRandom.swift Tests/Host/FunctionalFuzz.swift
else
    echo "Usage: Tests/prebuild.sh [decimal-seed]" >&2
    exit 2
fi
"$run/checks" "$@"
