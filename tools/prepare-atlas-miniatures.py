"""Validate and stage the three local Atlas 02 city models and their scene previews."""

import hashlib
import json
import math
from pathlib import Path
import shutil
from zipfile import ZipFile

from pxr import Gf, Usd, UsdGeom, UsdShade

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-02"
DESIGN = ROOT / "design/atlas-02"
BUILD = ROOT / "build/atlas-02"
RESOURCES = ROOT / "App/Resources"
CITIES = ("Mir", "Nesvizh", "Lida")


def checksum(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def load_json(path):
    return json.loads(path.read_text())


def model_geometry(file, city):
    with ZipFile(file) as archive:
        assert archive.testzip() is None
        assert len(archive.namelist()) == 1 and archive.namelist()[0].endswith(".usdc")
    stage = Usd.Stage.Open(str(file))
    root = stage.GetDefaultPrim()
    assert str(root.GetPath()) == "/" + city
    assert UsdGeom.GetStageUpAxis(stage) == "Y"
    assert UsdGeom.GetStageMetersPerUnit(stage) == 1
    assert UsdGeom.XformCache().GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    assert set(stage.GetUsedLayers()) <= {stage.GetRootLayer(), stage.GetSessionLayer()}

    meshes = [prim for prim in stage.Traverse() if prim.IsA(UsdGeom.Mesh)]
    assert meshes
    triangles = 0
    for mesh in meshes:
        assert UsdShade.MaterialBindingAPI(mesh).ComputeBoundMaterial()[0]
        faces = UsdGeom.Mesh(mesh).GetFaceVertexCountsAttr().Get()
        assert faces and all(count == 3 for count in faces)
        triangles += len(faces)
    world_range = UsdGeom.BBoxCache(Usd.TimeCode.Default(), [UsdGeom.Tokens.default_])
    bounds = world_range.ComputeWorldBound(root).ComputeAlignedRange()
    low, high = list(bounds.GetMin()), list(bounds.GetMax())
    assert all(map(math.isfinite, low + high))
    assert abs(low[1]) <= 0.35 and high[1] > 0
    radius = math.hypot(max(-low[0], high[0]), max(-low[2], high[2]))
    assert 11 <= radius <= 13.01, (city, radius)
    return {
        "minimum": low, "maximum": high, "meshCount": len(meshes),
        "triangles": triangles, "horizontalRadius": radius,
        "uniformDisplayScale": 13 / radius,
    }


def main():
    ready_file = SOURCE / "READY.json"
    publication = load_json(ready_file)
    assert publication["status"] == "ready" and publication["targetBuild"] == 59
    sums = SOURCE / publication.get("checksums", "SHA256SUMS")
    assert checksum(sums) == publication["checksumsSHA256"]
    supplied = {}
    for line in sums.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        relative = Path(name.removeprefix("*"))
        assert not relative.is_absolute() and ".." not in relative.parts
        assert checksum(SOURCE / relative) == digest, relative
        supplied[relative.as_posix()] = digest

    baseline = load_json(ROOT / "build/atlas-01/READY.json")
    layout = load_json(SOURCE / publication["layout"])
    assert publication["baseRevision"] == layout["baseRevision"] == baseline["revision"]
    assert layout["baseSHA256"] == baseline["atlasSHA256"]
    assert set(publication["artifacts"]) == {f"{city}-02.usdz" for city in CITIES}
    anchors_manifest = load_json(RESOURCES / "Belarus-01-anchors.json")
    for name in ("Belarus-01.usdz", "Belarus-01-anchors.json"):
        assert checksum(RESOURCES / name) == baseline["resourcesSHA256"][name]
    resource_hashes = {}
    geometry = {}
    inputs = []
    for city in CITIES:
        city_key = city.lower()
        file = SOURCE / f"{city}-02.usdz"
        digest = supplied[file.name]
        anchor = anchors_manifest["anchors"][city_key]
        exported = layout["cities"][city_key]
        assert anchor == exported["anchor"] and anchor["name"] == city
        assert digest == exported["sha256"] and file.stat().st_size == exported["bytes"]
        model = model_geometry(file, city)
        assert model["triangles"] == exported["triangles"]
        geometry[city_key] = {
            **model,
            "anchorXYZ": anchor["xyz"],
            "latitude": anchor["latitude"],
            "longitude": anchor["longitude"],
        }
        inputs.append((file, f"Atlas-02-{city_key}.usdz", digest))
        preview = DESIGN / "previews" / f"{city_key}.jpg"
        assert preview.read_bytes().startswith(b"\xff\xd8\xff")
        inputs.append((preview, f"Atlas-02-card-{city_key}.jpg", checksum(preview)))
    for source, name, digest in inputs:
        target = RESOURCES / name
        shutil.copyfile(source, target)
        resource_hashes[name] = digest
        if target.suffix == ".usdz":
            target.with_suffix(".sha256").write_text(digest + "\n")

    distance = math.dist(geometry["mir"]["anchorXYZ"][::2], geometry["nesvizh"]["anchorXYZ"][::2])
    report = {
        "sourceReadySHA256": checksum(ready_file),
        "baseAtlasSHA256": baseline["atlasSHA256"],
        "resourcesSHA256": resource_hashes,
        "cities": geometry,
        "mirNesvizhMinimumHorizontalClearanceKm": round(distance - 26, 3),
    }
    (BUILD / "integration-check.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
