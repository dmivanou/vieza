#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="$(cd "${LIDA_BUILD_DIR:-$here/../../build/lida-06}" && pwd)"
device="${1:?Supply the UUID of the one booted iPhone Simulator}"
bundle=by.dima.vieza.lida06.viewer
sim() { xcrun simctl "$@"; }
booted="$(sim list devices booted -j | python3 -c 'import json,sys; print("\n".join(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group))')"
if [[ "$booted" != "$device" ]]; then
    echo "Expected exactly one booted simulator, matching $device" >&2
    exit 2
fi
mkdir -p "$out/frames" "$out/diagnostics" "$out/work/raw"
sim install "$device" "$out/simulator/LidaViewer.app"
container="$(sim get_app_container "$device" "$bundle" data)"
docs="$container/Documents"
recorder=
cleanup() {
    if [[ -n "$recorder" ]]; then kill -INT "$recorder" 2>/dev/null || true; fi
    sim terminate "$device" "$bundle" >/dev/null 2>&1 || true
}
trap cleanup EXIT
wait_file() {
    for ((attempt=0; attempt<120; attempt++)); do
        if [[ -s "$1" ]]; then return; fi
        sleep 0.25
    done
    echo "Timed out waiting for $1" >&2
    return 1
}
launch() {
    sim terminate "$device" "$bundle" >/dev/null 2>&1 || true
    rm -f "$docs/capture-status.json" "$docs/water-status.json" "$docs/anchors.json"
    sim launch "$device" "$bundle" "$@"
}
geometry() {
    python3 - "$1" <<'PY'
import json, sys
stage=json.load(open(sys.argv[1]))
assert not stage.get("error"),stage
assert stage["anchors"] == 11 and stage["waterFrames"] > 0 and stage["waterError"] == "",stage
x,y,w,h=(round(v) for v in stage["viewportPixels"])
print(f"crop={w}:{h}:{x}:{y}:exact=1")
PY
}
snapshot() {
    local name="$1" target="$2" crop="$3"
    sim io "$device" screenshot "$out/work/raw/$name.png" 2>/dev/null
    ffmpeg -nostdin -loglevel error -y -i "$out/work/raw/$name.png" -vf "$crop" -frames:v 1 -update 1 "$target"
}
for entry in Church GediminasView WestApproach; do
    launch --capture "$entry" --freeze-water
    wait_file "$docs/capture-status.json"
    cp "$docs/capture-status.json" "$out/diagnostics/$entry.json"
    crop="$(geometry "$docs/capture-status.json")"
    snapshot "$entry" "$out/frames/$entry.png" "$crop"
done
for entry in Church GediminasView; do
    launch --capture "$entry" --freeze-water --geometry-review
    wait_file "$docs/capture-status.json"
    cp "$docs/capture-status.json" "$out/diagnostics/${entry}Geometry.json"
    crop="$(geometry "$docs/capture-status.json")"
    snapshot "${entry}Geometry" "$out/diagnostics/${entry}Geometry.png" "$crop"
done
launch --capture Orbit --audit --freeze-water
wait_file "$docs/anchors.json"
cp "$docs/anchors.json" "$out/diagnostics/anchors.json"
launch --capture LakeView
wait_file "$docs/capture-status.json"
cp "$docs/capture-status.json" "$out/diagnostics/LakeView.json"
crop="$(geometry "$docs/capture-status.json")"
snapshot LakeView "$out/frames/LakeView.png" "$crop"
cp "$docs/water-status.json" "$out/diagnostics/water-start.json"
xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/work/raw/lake.mp4" &
recorder=$!
sleep 7
kill -INT "$recorder"
wait "$recorder" || test -s "$out/work/raw/lake.mp4"
recorder=
cp "$docs/water-status.json" "$out/diagnostics/water-end.json"
snapshot LakeAnimatedEnd "$out/diagnostics/LakeAnimatedEnd.png" "$crop"
ffmpeg -nostdin -loglevel error -y -i "$out/work/raw/lake.mp4" -vf "$crop,scale=1120:720:flags=lanczos,fps=30" \
    -t 7 -an -c:v libx264 -pix_fmt yuv420p -movflags +faststart "$out/LakeView.mp4"

launch --capture LakeView --freeze-water
wait_file "$docs/capture-status.json"
crop="$(geometry "$docs/capture-status.json")"
snapshot ReflectionOn "$out/diagnostics/ReflectionOn.png" "$crop"
sleep 1
snapshot FrozenRepeat "$out/diagnostics/FrozenRepeat.png" "$crop"
launch --capture LakeView --freeze-water --no-reflection
wait_file "$docs/capture-status.json"
snapshot ReflectionOff "$out/diagnostics/ReflectionOff.png" "$crop"
python3 "$here/verify-capture.py" "$out"
