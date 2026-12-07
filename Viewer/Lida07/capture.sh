#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="${LIDA_BUILD_DIR:-$root/build/lida-07}"
device="${1:?Supply the UUID of the one booted iPhone Simulator}"
bundle=by.dima.vieza.lida07.viewer
sim() { xcrun simctl "$@"; }
booted="$(sim list devices booted -j | python3 -c 'import json, sys; print("\n".join(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group))')"
[[ "$booted" == "$device" ]] || { echo "Expected exactly one booted simulator, $device" >&2; exit 2; }
mkdir -p "$out/frames" "$out/diagnostics" "$out/work/raw"
app="${LIDA_APP_PATH:-$root/build/lida-07/simulator/LidaViewer.app}"
sim install "$device" "$app"
installed="$(sim get_app_container "$device" "$bundle" app)"
cmp "$app/Lida-07.usdz" "$installed/Lida-07.usdz"
cmp "$app/LidaViewer.debug.dylib" "$installed/LidaViewer.debug.dylib"
shasum -a 256 "$installed/Lida-07.usdz" "$installed/LidaViewer.debug.dylib" > "$out/diagnostics/installed-sha256.txt"
docs="$(sim get_app_container "$device" "$bundle" data)/Documents"
cleanup() { sim terminate "$device" "$bundle" >/dev/null 2>&1 || true; }
trap cleanup EXIT
launch() {
    cleanup
    rm -f "$docs/capture-status.json" "$docs/water-status.json" "$docs/anchors.json"
    sim launch "$device" "$bundle" "$@"
}
wait_file() {
    local file="$1"
    for ((attempt=0; attempt<160; attempt++)); do
        [[ ! -s "$file" ]] || return 0
        sleep 0.25
    done
    echo "Timed out waiting for $file" >&2
    return 1
}
viewport() {
    python3 - "$1" <<'PY'
import json, sys
status = json.load(open(sys.argv[1]))
assert not status.get("error") and not status["waterError"], status
assert status["anchors"] == 11 and status["waterFrames"] > 0, status
x, y, w, h = map(round, status["viewportPixels"])
print(f"crop={w}:{h}:{x}:{y}:exact=1")
PY
}
snapshot() {
    local name="$1" destination="$2" crop="$3"
    sim io "$device" screenshot "$out/work/raw/$name.png" 2>/dev/null
    ffmpeg -nostdin -loglevel error -y -i "$out/work/raw/$name.png" -vf "$crop" -frames:v 1 -update 1 "$destination"
}
capture() {
    local key="$1" destination="$2" label="$3"
    shift 3
    launch --capture "$key" "$@"
    wait_file "$docs/capture-status.json"
    cp "$docs/capture-status.json" "$out/diagnostics/$label.json"
    snapshot "$label" "$destination" "$(viewport "$docs/capture-status.json")"
}
capture GediminasView "$out/frames/GediminasView.png" GediminasView --freeze-water
capture WestApproach "$out/frames/WestApproach.png" WestApproach --freeze-water
capture GediminasView "$out/diagnostics/MonumentMatch06.png" MonumentMatch06 --freeze-water --match-shadow-06

launch --capture Orbit --audit --freeze-water
wait_file "$docs/anchors.json"
cp "$docs/anchors.json" "$out/diagnostics/anchors.json"

capture LakeView "$out/diagnostics/WaterStart.png" LakeView
cp "$docs/water-status.json" "$out/diagnostics/water-start.json"
lake_crop="$(viewport "$docs/capture-status.json")"
sleep 3
snapshot WaterEnd "$out/diagnostics/WaterEnd.png" "$lake_crop"
cp "$docs/water-status.json" "$out/diagnostics/water-end.json"
capture LakeView "$out/diagnostics/ReflectionOn.png" ReflectionOn --freeze-water
sleep 1
snapshot FrozenRepeat "$out/diagnostics/FrozenRepeat.png" "$lake_crop"
capture LakeView "$out/diagnostics/ReflectionOff.png" ReflectionOff --freeze-water --no-reflection
python3 "$here/verify-capture.py" "$out" "$root/build/lida-06"
