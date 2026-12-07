"""Create the Vieža 50 night wash on the published 1323 surfaces."""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from pxr import Usd, UsdGeom
from shapely import constrained_delaunay_triangles
from shapely.geometry import Polygon, box


ROOT = Path(__file__).resolve().parents[1]
BUNDLE = ROOT / "App/Resources"
QUARTER = ROOT / "blender/lida-12/coordinates.json"


def mesh_triangles(stage, path):
    mesh = UsdGeom.Mesh.Get(stage, path)
    assert mesh and all(count == 3 for count in mesh.GetFaceVertexCountsAttr().Get())
    points = np.asarray(mesh.GetPointsAttr().Get())
    return points[np.asarray(mesh.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    archive = BUNDLE / "Lida-12-quarter.usdz"
    baseline = json.loads((ROOT / "build/lida-12/READY.json").read_text())
    assert hashlib.sha256(archive.read_bytes()).hexdigest() == baseline["quarterSHA256"]
    stage = Usd.Stage.Open(str(archive))
    root = "/LidaQuarter12"
    contour = np.asarray(json.loads(QUARTER.read_text())["buildings"]["9"][:-1])
    a, b = contour[np.argsort(contour[:, 1])[:2]]
    along = b - a
    width = np.linalg.norm(along)
    along /= width
    outward = np.asarray([-along[1], along[0]])
    if (contour.mean(axis=0) - a) @ outward > 0:
        outward *= -1
    origin = (a + b) * 0.5

    def local(points):
        distance = np.asarray(points)[..., [0, 2]] - origin
        return np.stack([distance @ along, np.asarray(points)[..., 1], distance @ outward], axis=-1)

    def world(u, y, depth):
        x, z = origin + u * along + depth * outward
        return [round(float(x), 6), round(float(y), 6), round(float(z), 6)]

    def vertex(u, y, depth, uv):
        return {"xyz": world(u, y, depth), "uv": [round(float(value), 6) for value in uv]}

    paving_bounds = box(-2.65, 1.43, 2.65, 5.3)
    paving = []
    for triangle in local(mesh_triangles(stage, root + "/PublicRealm/Paving")):
        if np.max(np.abs(triangle[:, 1] - 0.085)) > 0.001:
            continue
        area = Polygon(triangle[:, [0, 2]]).intersection(paving_bounds)
        for patch in constrained_delaunay_triangles(area).geoms:
            for u, depth in list(patch.exterior.coords)[:3]:
                paving.append(vertex(u, 0.098, depth, [(u + 2.65) / 5.3, (depth - 1.43) / 3.87]))
    steps, lowest = [], []
    tread_heights = set()
    for triangle in local(mesh_triangles(stage, root + "/Grill1323/Step")):
        normal = np.cross(triangle[1] - triangle[0], triangle[2] - triangle[0])
        normal /= np.linalg.norm(normal)
        if normal[1] < 0.99 and not (abs(normal[2]) > 0.99 and min(triangle[:, 2]) >= 0.79):
            continue
        if normal[1] > 0.99:
            tread_heights.add(round(float(triangle[0, 1]), 2))
        vertices = lowest if max(triangle[:, 1]) < 0.175 else steps
        for u, y, depth in triangle:
            vertices.append(vertex(u, y + (0.008 if normal[1] > 0.99 else 0),
                                   depth + (0.008 if abs(normal[2]) > 0.99 else 0),
                                   [(u + 1.85) / 3.7, 0.5]))
    assert tread_heights == {0.17, 0.28, 0.39, 0.5}

    # Four thin bands sit on the frame between the glass panels. The glass stays clear.
    frames = []
    for left, right, bottom, top in [
        (-1.231, -1.149, 0.52, 2.49), (1.149, 1.231, 0.52, 2.49),
        (-0.041, 0.041, 0.535, 2.485), (-1.149, 1.149, 2.438, 2.502),
    ]:
        corners = [(left, bottom, [0.08, 0.22]), (right, bottom, [0.92, 0.22]),
                   (right, top, [0.92, 0.78]), (left, top, [0.08, 0.78])]
        frames.extend(vertex(*corners[i][:2], 0.183, corners[i][2]) for i in (0, 1, 2, 0, 2, 3))
    assert paving and steps and lowest and frames
    layer = BUNDLE / "Lida-13-entrance-wash.json"
    groups = [
        {"id": "Paving", "vertices": paving, "opacity": 0.40, "rgb": [0.69, 0.53, 0.36]},
        {"id": "Treads", "vertices": steps, "opacity": 0.50, "rgb": [0.71, 0.60, 0.46]},
        {"id": "BottomRiser", "vertices": lowest, "opacity": 0.70, "rgb": [0.77, 0.66, 0.50]},
        {"id": "DoorFrames", "vertices": frames, "opacity": 0.73, "rgb": [0.67, 0.52, 0.37]},
    ]
    layer.write_text(json.dumps(groups, ensure_ascii=False, separators=(",", ":")) + "\n")
    sha = hashlib.sha256(layer.read_bytes()).hexdigest()
    layer.with_suffix(".sha256").write_text(sha + "\n")
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "entrance-wash-check.json").write_text(json.dumps({
        "sha256": sha, "sourceQuarterSHA256": baseline["quarterSHA256"],
        "triangles": {group["id"]: len(group["vertices"]) // 3 for group in groups},
        "treadHeightsM": sorted(tread_heights),
        "pavingHeightM": 0.085,
        "glazingCovered": False,
    }, indent=2) + "\n")


if __name__ == "__main__":
    main()
