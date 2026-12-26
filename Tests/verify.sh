#!/bin/bash
# Fast essential checks by default; pass --full for Release performance budgets & full audits.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
mode=fast
case "${1:-}" in
    --push|--full) mode="${1#--}"; shift ;;
esac
if [[ $# -gt 1 || "${1:-}" == -* ]]; then
    echo 'Usage: Tests/verify.sh [--push|--full] [simulator-udid]' >&2
    exit 2
fi
device=${1:-}
if [[ -z "$device" ]]; then
    device=$(xcrun simctl list devices booted -j | python3 -c '
import json,sys
phones = [d for ds in json.load(sys.stdin)["devices"].values() for d in ds if "iPhone" in d.get("deviceTypeIdentifier", "")]
if len(phones) != 1:
    sys.exit("Pass the Simulator UDID as the first argument when multiple or no iPhones are booted")
print(phones[0]["udid"])')
fi
Tests/prebuild.sh 20261224
results=$(mktemp -d "${TMPDIR:-/tmp}/BugChaser-review.XXXXXXXX")
derived="${REVIEW_DERIVED_DATA:-$HOME/Library/Caches/app-checks/DerivedData/BugChaser}"
echo "Test results in $results"
if [[ "$mode" != full ]]; then
    xcodebuild -scheme "Bug Chaser" -configuration Debug -destination "platform=iOS Simulator,id=$device" \
        -parallel-testing-enabled NO -derivedDataPath "$derived" -resultBundlePath "$results/app.xcresult" \
        -skip-testing:BugChaserUITests/BugChaserUITests/testPerformanceBudgets \
        -skip-testing:BugChaserUITests/BugChaserUITests/testAccessibilityLargeText \
        ONLY_ACTIVE_ARCH=YES test
    exit 0
fi
xcodebuild -scheme "Bug Chaser" -configuration Release -destination "platform=iOS Simulator,id=$device" \
    -parallel-testing-enabled NO -derivedDataPath "$derived-Release" -resultBundlePath "$results/app.xcresult" \
    ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES test
xcrun xcresulttool get test-results metrics --path "$results/app.xcresult" > "$results/metrics.json"
python3 - "$results/metrics.json" <<'PY'
import json, math, sys
with open(sys.argv[1]) as source:
    tests = json.load(source)
metrics = [m for test in tests if test["testIdentifier"].endswith("/testPerformanceBudgets()")
           for run in test["testRuns"] for m in run["metrics"]]
for suffix, unit, budget in [(".physical_peak", "kB", 84000),
                             ("Scroll_DraggingAndDeceleration.duration", "s", 1.35)]:
    values = [x for m in metrics if m["identifier"].endswith(suffix) and m["unitOfMeasurement"] == unit
              for x in m["measurements"]]
    if len(values) < 2 or any(not math.isfinite(x) or x <= 0 for x in values):
        sys.exit(f"Missing or invalid {suffix} measurements in {unit}: {values}")
    print(f"{suffix} worst {max(values):.3f} {unit}, limit {budget} {unit}")
    if max(values) > budget:
        sys.exit(f"{suffix} exceeded its budget")
PY
