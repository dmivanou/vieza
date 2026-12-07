"""Verify and integrate the combined Minsk square for Atlas 09."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import runpy
import shutil

from pxr import Gf, Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-09"
BASE = ROOT / "build/atlas-08"
BUILD = ROOT / "build/atlas-09"
RESOURCES = ROOT / "App/Resources"
model_checks = runpy.run_path(str(ROOT / "tools/prepare-atlas-fortress.py"))
project = runpy.run_path(str(ROOT / "tools/prepare-atlas-bayonet.py"))["camera_projection"]


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def check_scene(path, previous_path, anchors, cameras):
    stage = Usd.Stage.Open(str(path))
    previous = Usd.Stage.Open(str(previous_path))
    assert stage.GetDefaultPrim().GetPath().pathString == "/MinskSquare"
    transforms = UsdGeom.XformCache()
    subjects = {}
    for label, anchor in anchors.items():
        prim = stage.GetPrimAtPath(anchor["path"])
        assert prim and prim.GetName() == anchor["name"]
        assert sum(p.GetName() == anchor["name"] for p in stage.Traverse()) == 1
        assert math.dist(transforms.GetLocalToWorldTransform(prim).ExtractTranslation(), anchor["xyz"]) < 0.001
        meshes = [mesh for mesh in Usd.PrimRange(prim) if mesh.IsA(UsdGeom.Mesh)]
        assert meshes
        subjects[label] = [transforms.GetLocalToWorldTransform(mesh).Transform(Gf.Vec3d(*point))
                           for mesh in meshes for point in UsdGeom.Mesh(mesh).GetPointsAttr().Get()]

    original_town_hall = previous.GetPrimAtPath(anchors["townHall"]["path"])
    original_transforms = UsdGeom.XformCache()
    retained = 0
    for mesh in Usd.PrimRange(original_town_hall):
        if not mesh.IsA(UsdGeom.Mesh):
            continue
        new_mesh = stage.GetPrimAtPath(mesh.GetPath())
        assert new_mesh
        assert transforms.GetLocalToWorldTransform(new_mesh) == original_transforms.GetLocalToWorldTransform(mesh)
        for attribute in ("points", "faceVertexCounts", "faceVertexIndices"):
            assert new_mesh.GetAttribute(attribute).Get() == mesh.GetAttribute(attribute).Get(), mesh.GetPath()
        retained += 1

    assert retained > 0
    report = {}
    for pose, labels in {
        "siteOverview": ("townHall", "cathedral"),
        "facade": ("townHall",),
        "cathedral": ("cathedral",),
    }.items():
        camera = cameras[pose]
        assert all(math.isfinite(v) for v in camera["eye"] + camera["target"])
        assert math.dist(camera["eye"], camera["target"]) >= 10
        assert 20 <= camera["horizontalFOVDegrees"] <= 75
        frames = {}
        for width, height in ((402, 658), (320, 450), (800, 500)):
            boxes = {}
            for label in labels:
                vertices = [project(point, camera, width / height) for point in subjects[label]]
                edges = [min(p[0] for p in vertices), min(p[1] for p in vertices),
                         max(p[0] for p in vertices), max(p[1] for p in vertices)]
                assert all(0.005 <= edge <= 0.995 for edge in edges), (pose, label, edges)
                boxes[label] = edges
            if len(boxes) == 2:
                hall, cathedral = boxes["townHall"], boxes["cathedral"]
                assert max(hall[0] - cathedral[2], cathedral[0] - hall[2]) > 0.02, boxes
            frames[f"{width}x{height}"] = boxes
        report[pose] = frames
    return {"retainedTownHallMeshes": retained, "screenBoundsNormalized": report}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    source = parser.parse_args().source
    ready_path = source / "READY.json"
    ready = read(ready_path)
    assert ready["status"] == "ready" and ready["targetBuild"] == 66
    files = model_checks["verified_files"](source, ready)
    contract_path = source / ready["contract"]
    contract = read(contract_path)
    assert files[ready["contract"]] == sha(contract_path)
    base = read(BASE / "READY.json")
    assert base["revision"] == "65-atlas-minsk-town-hall-r2"
    prior_path = BASE / base["artifact"] / "Atlas-08-town-hall-local.usdz"
    assert sha(prior_path) == base["localUSDZSHA256"]
    assert contract["baseLocalSHA256"] == base["localUSDZSHA256"]
    cameras = contract["cameras"]
    assert cameras["facade"] == base["cameras"]["facade"]
    town_hall = contract["localAnchor"]
    assert town_hall == base["localAnchor"]
    cathedral = contract["cathedralAnchor"]
    source_map = read(SOURCE / "map.json")
    assert math.dist(cathedral["xyz"], source_map["xyz"]) < 0.03
    assert math.dist([cathedral["latitude"], cathedral["longitude"]],
                     [source_map["latitude"], source_map["longitude"]]) < 1e-7
    local = contract["local"]
    path = source / local["asset"]
    assert local["asset"] == ready["artifact"] and local["sha256"] == ready["sha256"]
    verification = read(source / ready["verification"])
    assert files[ready["verification"]] and verification["sha256"] == local["sha256"]
    assert verification["usdcheckerARKitStrict"] is True
    asset = model_checks["check_model"](source, local, "MinskSquare", files, cathedral)
    analysis = check_scene(path, prior_path, {"townHall": town_hall, "cathedral": cathedral}, cameras)
    preview = ready["preview"]
    assert files[preview] and (source / preview).read_bytes().startswith(b"\xff\xd8\xff")

    target = RESOURCES / "Atlas-09-minsk-square-local.usdz"
    image = RESOURCES / "Atlas-09-card-minskCathedral.jpg"
    settings = RESOURCES / "Atlas-09-minsk-square.json"
    shutil.copyfile(path, target)
    shutil.copyfile(source / preview, image)
    write(settings, {
        "anchorName": cathedral["name"],
        "anchorXYZ": cathedral["xyz"],
        "overview": cameras["siteOverview"],
        "cathedral": cameras["cathedral"],
    })
    resources = {image.name: sha(image)}
    for file in (target, settings):
        resources[file.name] = sha(file)
        sidecar = file.with_suffix(".sha256")
        sidecar.write_text(resources[file.name] + "\n")
        resources[sidecar.name] = sha(sidecar)

    write(BUILD / "integration-check.json", {
        "sourceReady": str(ready_path.resolve().relative_to(ROOT)),
        "sourceReadySHA256": sha(ready_path),
        "sourceManifestSHA256": sha(contract_path),
        "sourceVerification": verification,
        "baseLocalUSDZSHA256": sha(prior_path),
        "resourcesSHA256": resources,
        "townHallAnchor": town_hall,
        "cathedralAnchor": cathedral,
        "cameras": cameras,
        "asset": asset,
        "geometry": analysis,
        "previewSource": preview,
    })


if __name__ == "__main__":
    main()
