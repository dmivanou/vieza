#!/bin/bash
set -euo pipefail

if [[ $# != 3 ]]; then
    echo 'Usage: capture-nesvizh-quarter.sh XCTESTRUN SIMULATOR_UDID OUTPUT_DIR' >&2
    exit 2
fi

test_run=$1
device=$2
output=$3
mkdir -p "$output"
if [[ -e "$output/raw.mp4" || -e "$output/review.xcresult" ]]; then
    echo "Choose a new output directory: $output" >&2
    exit 2
fi

xcrun simctl status_bar "$device" override --time '9:41' --dataNetwork wifi \
    --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
    --batteryState discharging --batteryLevel 100

date -u '+%Y-%m-%dT%H:%M:%SZ' > "$output/record-start.txt"
xcrun simctl io "$device" recordVideo --codec=h264 "$output/raw.mp4" > "$output/record.log" 2>&1 &
recorder=$!
stop_recording() {
    kill -INT "$recorder" 2>/dev/null || true
    wait "$recorder" || true
}
trap stop_recording EXIT
xcodebuild test-without-building -xctestrun "$test_run" -destination "id=$device" \
    -parallel-testing-enabled NO \
    -only-testing:ViezaUITests/NesvizhQuarterUITests/testMatchedQuarterViewsAndHalfTurn \
    -resultBundlePath "$output/review.xcresult" > "$output/review.log" 2>&1
stop_recording
trap - EXIT
xcrun xcresulttool export attachments --path "$output/review.xcresult" --output-path "$output/attachments"
