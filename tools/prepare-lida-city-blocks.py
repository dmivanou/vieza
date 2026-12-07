"""Verify and stage the two Lida city blocks and the agreed QA courtyard camera."""

from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import shutil

import numpy as np
from pxr import Gf, Usd, UsdGeom, UsdShade


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-20"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-20"


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def triangle_keys(prim):
    mesh = UsdGeom.Mesh(prim)
    transform = UsdGeom.XformCache().GetLocalToWorldTransform(prim)
    vertices = [tuple(transform.Transform(Gf.Vec3d(p))) for p in mesh.GetPointsAttr().Get()]
    indices = np.asarray(mesh.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)
    return Counter(tuple(sorted(vertices[i] for i in triangle)) for triangle in indices)


def main():
    baseline = read(ROOT / "build/lida-19/READY.json")
    publication = read(SOURCE / "READY.json")
    assert publication["status"] == "ready" and publication["targetBuild"] == 57
    assert publication["baseRevision"] == baseline["revision"] == "56-lida-shore-revision-r2"
    sums = SOURCE / publication["checksums"]
    assert sha(sums) == publication["checksumsSHA256"]
    verified = {}
    for line in sums.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        path = Path(name.removeprefix("*"))
        assert not path.is_absolute() and ".." not in path.parts and sha(SOURCE / path) == digest
        verified[path.as_posix()] = digest
    asset = SOURCE / publication["artifact"]
    assert verified[asset.name] == publication["sha256"] and asset.stat().st_size == publication["bytes"]
    replacement = SOURCE / publication["replacement"]
    camera_file = SOURCE / publication["camera"]
    coordinates_file = SOURCE / publication["coordinates"]
    assert {replacement.name, camera_file.name, coordinates_file.name} <= verified.keys()
    layout, camera = read(replacement), read(camera_file)
    coordinates = read(coordinates_file)
    overview_cameras = read(SOURCE / "cameras.json")
    assert "cameras.json" in verified and overview_cameras["courtyard"] == camera
    assert layout["asset"] == asset.stem
    for key in ("root", "requiredMeshes", "disableBasePrims", "disableQuarterPrims"):
        if key in publication:
            assert layout[key] == publication[key]
    assert all(len(camera[k]) == 3 and all(map(math.isfinite, camera[k])) for k in ("target", "eye"))
    assert math.dist(camera["eye"], camera["target"]) > 1
    assert 10 <= camera["horizontalFOVDegrees"] <= 110
    original_overview = read(BUNDLE / "LidaAtlas.coordinates.json")["overview"]
    for angle in (0, 90, 180, 270):
        pose = overview_cameras[f"overview{angle}"]
        assert pose["target"] == original_overview["target"]
        assert abs(pose["horizontalFOVDegrees"] - original_overview["horizontalFOVDegrees"]) < 1e-5
        assert abs(math.dist(pose["eye"], pose["target"]) - original_overview["distanceM"]) < 1e-4

    original_app = ROOT / "build/lida-19" / baseline["artifact"]
    base_path = BUNDLE / "LidaAtlas.usdz"
    quarter_path = BUNDLE / "Lida-12-quarter.usdz"
    assert sha(base_path) == baseline["assetSHA256"] == sha(original_app / base_path.name)
    assert coordinates["baseSHA256"] == baseline["assetSHA256"] and coordinates["baseRevision"] == baseline["revision"]
    assert sha(quarter_path) == sha(original_app / quarter_path.name)
    base = Usd.Stage.Open(str(base_path))
    quarter = Usd.Stage.Open(str(quarter_path))
    active_manifest_names = ("Lida-12-catalogue", "Lida-14-courtyard", "Lida-15-castle", "Lida-16-finish",
                             "Lida-17-street", "Lida-18-church-square", "Lida-19-shore-layout")
    active_manifests = [read(BUNDLE / (name + ".json")) for name in active_manifest_names]
    for key, stage, prefix in (("disableBasePrims", base, "/Lida/Geometry/"),
                               ("disableQuarterPrims", quarter, "/LidaQuarter12/")):
        disabled = layout.get(key, [])
        assert len(disabled) == len(set(disabled))
        already_replaced = {path for prior in active_manifests for path in prior.get(key, [])}
        for path in disabled:
            assert path.startswith(prefix) and path not in already_replaced and not path.endswith("/WaterSurface")
            assert stage.GetPrimAtPath(path).IsA(UsdGeom.Mesh), path

    stage = Usd.Stage.Open(str(asset))
    root = stage.GetDefaultPrim()
    assert root.GetName() == layout["root"] and UsdGeom.GetStageUpAxis(stage) == "Y"
    assert UsdGeom.GetStageMetersPerUnit(stage) == 1 and UsdGeom.XformCache().GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    meshes = [prim for prim in Usd.PrimRange(root) if prim.IsA(UsdGeom.Mesh)]
    names = [prim.GetName() for prim in meshes]
    assert len(names) == len(set(names)) and set(names) == set(layout["requiredMeshes"])
    face_count = 0
    for prim in meshes:
        mesh = UsdGeom.Mesh(prim)
        counts = mesh.GetFaceVertexCountsAttr().Get()
        assert counts and all(count == 3 for count in counts)
        assert np.isfinite(np.asarray(mesh.GetPointsAttr().Get())).all()
        assert UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0]
        face_count += len(counts)
    masked_paths = layout.get("disableBasePrims", []) + layout.get("disableQuarterPrims", [])
    assert set(masked_paths) == set(coordinates["removedTriangles"])
    mesh_by_name = {prim.GetName(): prim for prim in meshes}
    kept_faces = 0
    for path in masked_paths:
        original = base if path.startswith("/Lida/Geometry/") else quarter
        before = triangle_keys(original.GetPrimAtPath(path))
        retained = coordinates["retained"].get(path)
        after = triangle_keys(mesh_by_name[retained["mesh"]]) if retained else Counter()
        assert not after - before, path
        assert sum(before.values()) - sum(after.values()) == coordinates["removedTriangles"][path]
        if retained:
            assert sum(after.values()) == retained["triangles"]
        kept_faces += sum(after.values())
    assert set(record["group"] for record in coordinates["buildings"].values()) == {"A", "B"}
    buildings = coordinates["buildings"]
    assert buildings["60921673"]["eaveMeters"] > buildings["60921646"]["eaveMeters"]
    assert buildings["60921673"]["roofRiseMeters"] < 0.6 < buildings["60921646"]["roofRiseMeters"]

    staged = {BUNDLE / asset.name: asset, BUNDLE / "Lida-20-blocks-layout.json": replacement,
              BUNDLE / "Lida-20-courtyard-camera.json": camera_file}
    for dest, source in staged.items():
        shutil.copyfile(source, dest)
        dest.with_suffix(".sha256").write_text(sha(dest) + "\n")

    BUILD.mkdir(parents=True, exist_ok=True)
    (BUILD / "integration-check.json").write_text(json.dumps({
        "baseRevision": baseline["revision"],
        "resourcesSHA256": {path.name: sha(path) for path in staged},
        "baseAssetSHA256": baseline["assetSHA256"],
        "courtyardCamera": camera,
        "overviewAngles": [0, 90, 180, 270],
        "replacedBasePrims": layout.get("disableBasePrims", []),
        "replacedQuarterPrims": layout.get("disableQuarterPrims", []),
        "meshCount": len(meshes),
        "triangleCount": face_count,
        "retainedTrianglesUnchanged": kept_faces,
        "buildingsByBlock": {group: [key for key, record in coordinates["buildings"].items() if record["group"] == group]
                             for group in ("A", "B")},
        "entranceXZ": coordinates["entranceXZ"],
        "referenceBuildings": {number: buildings[way] for number, way in
                               (("19", "60921646"), ("20", "60921673"), ("20A", "281090981"))},
    }, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
