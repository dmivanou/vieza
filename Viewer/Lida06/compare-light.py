"""Compare fixed screen regions from matching Blender and RealityKit camera poses."""
import json
import statistics
import subprocess
import sys
from pathlib import Path

baseline, capture, report = map(Path, sys.argv[1:])
root = Path(__file__).resolve().parents[2]
reference = root / "design/lida-06/frames/blender"
width, height = 480, 320
views = {
    "Church": ("church", {
        "plaster": (233, 165, 247, 184),
        "lightArchitecture": (207, 238, 225, 246),
        "foregroundPaving": (302, 280, 356, 290),
    }),
    "GediminasView": ("gediminas", {
        "bronze": (280, 100, 295, 120),
        "granite": (247, 188, 265, 205),
        "castShadow": (115, 280, 160, 295),
        "litPaving": (370, 280, 425, 295),
    }),
    "WestApproach": ("west-gate", {
        "brick": (176, 49, 210, 65),
        "fieldstone": (240, 128, 277, 144),
        "paving": (240, 224, 279, 237),
        "doorway": (203, 152, 222, 176),
    }),
}

def pixels(file):
    data = subprocess.check_output([
        "ffmpeg", "-nostdin", "-v", "error", "-i", str(file), "-frames:v", "1",
        "-vf", f"scale={width}:{height}:flags=area", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
    ])
    assert len(data) == width * height * 3, file
    return data

def luma(image, xyxy):
    x0, y0, x1, y1 = xyxy
    values = []
    for y in range(y0, y1):
        for x in range(x0, x1):
            offset = (y * width + x) * 3
            r, g, b = image[offset:offset + 3]
            values.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
    return round(statistics.fmean(values), 2)

result = {"metric": "Mean display luma from 8-bit RGB, Rec.709 coefficients",
          "regionCanvasPixels": [width, height], "views": {}}
errors_before, errors_after = [], []
for name, (design_view, regions) in views.items():
    photos = {
        "blender": pixels(reference / f"{design_view}.jpg"),
        "previousViewer": pixels(baseline / f"{name}.png"),
        "recapturedViewer": pixels(capture / f"{name}.png"),
    }
    entries = {}
    for label, region in regions.items():
        readings = {key: luma(photo, region) for key, photo in photos.items()}
        entries[label] = {"regionXYXY": region, **readings}
        errors_before.append(abs(readings["previousViewer"] - readings["blender"]))
        errors_after.append(abs(readings["recapturedViewer"] - readings["blender"]))
    result["views"][name] = entries

monument = result["views"]["GediminasView"]
result["monumentLitToShadowDifference"] = {
    key: round(monument["litPaving"][key] - monument["castShadow"][key], 2)
    for key in ("blender", "previousViewer", "recapturedViewer")
}
result["meanAbsoluteDifferenceFromBlender"] = {
    "previousViewer": round(statistics.fmean(errors_before), 2),
    "recapturedViewer": round(statistics.fmean(errors_after), 2),
}
report.write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps(result["meanAbsoluteDifferenceFromBlender"], indent=2))
print(json.dumps(result["monumentLitToShadowDifference"], indent=2))
