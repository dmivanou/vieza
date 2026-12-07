"""Check projection and water checkpoints emitted in the iPhone Simulator."""
import json
import math
import subprocess
import sys
from pathlib import Path

out = Path(sys.argv[1])
diagnostics = out / "diagnostics"

def read(name):
    return json.loads((diagnostics / f"{name}.json").read_text())

anchors = read("anchors")
assert len(anchors) == 88, len(anchors)
assert {item["degrees"] for item in anchors} == {0, 90, 180, 270}
assert {item["radius"] for item in anchors} == {395, 520}
assert {len({item["id"] for item in anchors if item["degrees"] == angle and item["radius"] == radius})
        for angle in (0, 90, 180, 270) for radius in (395, 520)} == {11}
summary = {
    "measurements": len(anchors),
    "anchors": len({item["id"] for item in anchors}),
    "maxUSDZToJSONMeters": max(item["coordinateDifferenceM"] for item in anchors),
    "maxWGS84ToUSDZMeters": max(item["wgs84DifferenceM"] for item in anchors),
    "maxProjectionErrorPoints": max(item["screenDifferencePt"] for item in anchors),
}
assert summary["maxUSDZToJSONMeters"] < 0.005, summary
assert summary["maxWGS84ToUSDZMeters"] < 0.015, summary
assert summary["maxProjectionErrorPoints"] < 2, summary

start, end = read("water-start"), read("water-end")
assert end["frames"] - start["frames"] > 10 and end["reflectionPasses"] > 0 and not end["error"], (start, end)

def pixels(path):
    return subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", str(path),
                                    "-vf", "scale=560:360:flags=area", "-frames:v", "1",
                                    "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"])

def compare(first, second):
    # At the fixed LakeView pose, the bottom third is entirely below the far shoreline.
    a, b = pixels(first), pixels(second)
    assert len(a) == len(b) == 560 * 360 * 3
    split = 560 * 240 * 3
    water = [abs(i-j) for i,j in zip(a[split:], b[split:])]
    skyline = [abs(i-j) for i,j in zip(a[:560 * 110 * 3], b[:560 * 110 * 3])]
    return {"waterMeanRGBDifference": sum(water)/len(water), "waterPeakRGBDifference": max(water),
            "skylineMeanRGBDifference": sum(skyline)/len(skyline)}

frozen = compare(diagnostics/"ReflectionOn.png", diagnostics/"FrozenRepeat.png")
reflection = compare(diagnostics/"ReflectionOn.png", diagnostics/"ReflectionOff.png")
animation = compare(out/"frames/LakeView.png", diagnostics/"LakeAnimatedEnd.png")
assert frozen["waterMeanRGBDifference"] < 0.1, frozen
assert animation["waterMeanRGBDifference"] > 0.15, animation
assert reflection["waterMeanRGBDifference"] > 0.15, reflection
assert max(reflection["skylineMeanRGBDifference"], animation["skylineMeanRGBDifference"]) < 0.15
duration = float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                         "-of", "default=nw=1:nk=1", str(out/"LakeView.mp4")]))
assert math.isfinite(duration) and 5 <= duration <= 8
summary["water"] = {
    "updatedFramesDuringRecording": end["frames"] - start["frames"],
    "reflectionRenderPasses": end["reflectionPasses"],
    "durationSeconds": duration,
    "frozen": frozen, "reflectionToggle": reflection, "animation": animation,
}
(out/"verification.json").write_text(json.dumps(summary, indent=2) + "\n")
print(json.dumps(summary, indent=2))
