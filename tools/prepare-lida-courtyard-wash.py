"""Clip the courtyard's gate frame and timber accents to accepted surfaces."""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from pxr import Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
BUNDLE = ROOT / "App/Resources"


def mesh(stage, path):
    prim = stage.GetPrimAtPath(path)
    assert prim.IsA(UsdGeom.Mesh), path
    mesh = UsdGeom.Mesh(prim)
    assert all(count == 3 for count in mesh.GetFaceVertexCountsAttr().Get())
    vertices = np.asarray(mesh.GetPointsAttr().Get())
    return vertices[np.asarray(mesh.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)]


def clip(vertices, axis, bound, lower):
    if not len(vertices):
        return vertices
    result = []
    for a, b in zip(vertices, np.roll(vertices, -1, axis=0)):
        d, e = (a[axis] - bound) * lower, (b[axis] - bound) * lower
        if d >= 0:
            result.append(a)
        if (d < 0 < e) or (e < 0 < d):
            result.append(a + (b - a) * d / (d - e))
    return np.asarray(result)


def patch(label, source, mask_bounds, uv_axes, offset, alpha, color, select):
    vertices = []
    clips = [(axis, limits) for axis, limits in enumerate(mask_bounds) if limits is not None]
    for triangle in source:
        if not select(triangle):
            continue
        polygon = triangle
        for axis, (lo, hi) in clips:
            polygon = clip(clip(polygon, axis, lo, 1), axis, hi, -1)
        for i in range(1, len(polygon) - 1):
            tri = polygon[[0, i, i + 1]]
            normal = np.cross(tri[1] - tri[0], tri[2] - tri[0])
            if np.linalg.norm(normal) < 0.000001:
                continue
            for vertex in tri:
                uv = [(vertex[axis] - lo) / (hi - lo) for axis, lo, hi in uv_axes]
                vertices.append({"xyz": [round(float(x), 6) for x in offset(vertex)],
                                 "uv": [round(float(x), 6) for x in uv]})
    assert vertices, label
    return {"id": label, "vertices": vertices, "opacity": alpha, "rgb": color}


def normal(triangle):
    raw = np.cross(triangle[1] - triangle[0], triangle[2] - triangle[0])
    return raw / max(0.000001, np.linalg.norm(raw))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    court_path, gallery_path = (BUNDLE / name for name in ("Lida-14-court.usdz", "Lida-15-gallery.usdz"))
    baseline = json.loads((ROOT / "build/lida-15/READY.json").read_text())
    for file, key in ((court_path, "layerSHA256"), (gallery_path, "galleryLayerSHA256")):
        assert hashlib.sha256(file.read_bytes()).hexdigest() == baseline[key]
    court, gallery = map(lambda path: Usd.Stage.Open(str(path)), (court_path, gallery_path))
    base_path = BUNDLE / "LidaAtlas.usdz"
    assert hashlib.sha256(base_path.read_bytes()).hexdigest() == baseline["assetSHA256"]
    base = Usd.Stage.Open(str(base_path))

    joinery = mesh(court, "/LidaCourt14/GateJoineryLeafOak")
    origin = np.asarray([-32.44906839, 42.21718989])
    along = np.asarray([0.99598875, -0.08947849])
    inward = np.asarray([-0.08947849, -0.99598875])

    def to_gallery_local(value):
        horizontal = value[..., [0, 2]] - origin
        return np.stack([horizontal @ along, value[..., 1], horizontal @ inward], axis=-1)

    def gallery_offset(vertex):
        x, z = origin + vertex[0] * along + (vertex[2] + 0.012) * inward
        return [x, vertex[1], z]

    rail = to_gallery_local(np.concatenate([
        mesh(gallery, "/LidaGallery15/Oak"), mesh(gallery, "/LidaGallery15/RetainedM007"),
    ]))
    posts = to_gallery_local(mesh(base, "/Lida/Geometry/Castle/M012"))
    patches = [
        patch("GateFrame", joinery, [(-46.8, -44.7), (2.71, 5.45), (21.1, 24.7)],
              [(2, 20.9, 24.9), (1, 2.50, 5.65)], lambda v: v + [0.009, 0, 0],
              0.27, [0.51, 0.36, 0.24], lambda t: abs(normal(t)[0]) > 0.50),
        patch("GalleryTimber", rail, [(10, 52), (12.98, 15.10), (4.43, 5.31)],
              [(0, 10, 52), (1, 11.2, 15.05)], gallery_offset,
              0.42, [0.42, 0.34, 0.27], lambda t: abs(normal(t)[2]) > 0.60),
        patch("GalleryPostFaces", posts, [(13, 50), (12.98, 15.32), (4.60, 5.23)],
              [(0, 13, 50), (1, 12.6, 15.55)], gallery_offset,
              0.27, [0.43, 0.34, 0.27], lambda t: abs(normal(t)[2]) > 0.75),
    ]
    resource = BUNDLE / "Lida-16-courtyard-wash.json"
    resource.write_text(json.dumps(patches, separators=(",", ":")) + "\n")
    sha = hashlib.sha256(resource.read_bytes()).hexdigest()
    resource.with_suffix(".sha256").write_text(sha + "\n")
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "wash-check.json").write_text(json.dumps({
        "sha256": sha, "base52CourtyardSHA256": baseline["layerSHA256"],
        "base52GallerySHA256": baseline["galleryLayerSHA256"],
        "triangles": {item["id"]: len(item["vertices"]) // 3 for item in patches},
        "maximumRenderOffsetM": 0.012, "globalExposureChanged": False,
        "gateFloorOverlay": False,
        "thresholdEmissionMesh": "CourtyardThresholdGraniteFinish",
    }, indent=2) + "\n")


if __name__ == "__main__":
    main()
