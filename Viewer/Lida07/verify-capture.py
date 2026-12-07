"""Check paired cameras, rotating POI anchors, and fixed-camera water controls."""
import json
import math
import statistics
import subprocess
import sys
from pathlib import Path

out, previous = map(Path, sys.argv[1:])
diagnostics = out / "diagnostics"

def load(name, directory=diagnostics):
    return json.loads((directory / f"{name}.json").read_text())

cameras = {}
for key in ("GediminasView", "WestApproach", "LakeView"):
    actual, reference = load(key), load(key, previous / "diagnostics")
    for field in ("cameraEye", "cameraTarget", "viewportPixels"):
        assert math.dist(actual[field], reference[field]) < 0.01, (key, field, actual)
    for field in ("horizontalFOVDegrees", "verticalFOVDegrees"):
        assert math.isclose(actual[field], reference[field], abs_tol=1e-4), (key, field, actual)
    cameras[key] = {k: actual[k] for k in ("cameraEye", "cameraTarget", "viewportPixels", "horizontalFOVDegrees")}

anchors = load("anchors")
assert len(anchors) == 88
for angle in (0, 90, 180, 270):
    for radius in (395, 520):
        group = {a["id"] for a in anchors if a["degrees"] == angle and a["radius"] == radius}
        assert len(group) == 11, (angle, radius, group)
position_error = max(a["coordinateDifferenceM"] for a in anchors)
geo_error = max(a["wgs84DifferenceM"] for a in anchors)
screen_error = max(a["screenDifferencePt"] for a in anchors)
assert position_error < 0.005 and geo_error < 0.015 and screen_error < 2, (position_error, geo_error, screen_error)

def pixels(path, width, height):
    rgb = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(path), "-frames:v", "1", "-vf",
                                   f"scale={width}:{height}:flags=area", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"])
    assert len(rgb) == width * height * 3, path
    return rgb

def difference(a, b):
    return statistics.fmean(abs(i - j) for i, j in zip(a, b))

def compare(first, second):
    width, height = 560, 360
    one, two = [pixels(diagnostics / f"{name}.png", width, height) for name in (first, second)]
    return {
        "waterMeanRGBDifference": difference(one[width * 240 * 3:], two[width * 240 * 3:]),
        "skylineMeanRGBDifference": difference(one[:width * 110 * 3], two[:width * 110 * 3]),
    }

start, end = load("water-start"), load("water-end")
updates = end["frames"] - start["frames"]
assert updates > 10 and end["reflectionPasses"] > 0 and not end["error"], (start, end)
freeze = compare("ReflectionOn", "FrozenRepeat")
reflection = compare("ReflectionOn", "ReflectionOff")
animation = compare("WaterStart", "WaterEnd")
assert freeze["waterMeanRGBDifference"] < 0.1, freeze
assert min(animation["waterMeanRGBDifference"], reflection["waterMeanRGBDifference"]) > 0.15, (animation, reflection)
assert max(animation["skylineMeanRGBDifference"], reflection["skylineMeanRGBDifference"]) < 0.15

def light_patch(image, box):
    x0, y0, x1, y1 = box
    luma = []
    for y in range(y0, y1):
        for x in range(x0, x1):
            offset = (y * 480 + x) * 3
            r, g, b = image[offset:offset + 3]
            luma.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
    return statistics.fmean(luma)

def shadow_measure(path):
    image = pixels(path, 480, 320)
    shadow = light_patch(image, (115, 280, 160, 295))
    lit = light_patch(image, (370, 280, 425, 295))
    return {"shadowLuma": shadow, "litLuma": lit, "contrast": lit - shadow}

reference_shadow = load("MonumentMatch06")
normal = load("GediminasView")
for field in ("cameraEye", "cameraTarget", "viewportPixels", "horizontalFOVDegrees", "sunlightLux", "fillLux"):
    assert reference_shadow[field] == normal[field], field
assert normal["shadowDistanceM"] == 50 and reference_shadow["shadowDistanceM"] == 165
shadow = {
    "reference165m": shadow_measure(diagnostics / "MonumentMatch06.png"),
    "viewer50m": shadow_measure(out / "frames/GediminasView.png"),
    "previous06": shadow_measure(previous / "frames/GediminasView.png"),
    "imageMeanRGBDifference": difference(pixels(out / "frames/GediminasView.png", 480, 320),
                                         pixels(diagnostics / "MonumentMatch06.png", 480, 320)),
}

report = {
    "camerasMatch06": cameras,
    "anchors": {"measurements": len(anchors), "positionErrorM": position_error,
                "wgs84ErrorM": geo_error, "projectionErrorPt": screen_error},
    "water": {"updates": updates, "animated": animation, "frozen": freeze, "reflectionToggle": reflection},
    "monumentShadow": shadow,
}
(out / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report, indent=2))
