"""Verify the Atlas 08 USDZ publication and stage the Minsk destination."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import runpy
import shutil

from pxr import Gf, Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-08"
BASE = ROOT / "build/atlas-07"
BUILD = ROOT / "build/atlas-08"
RESOURCES = ROOT / "App/Resources"
model_checks = runpy.run_path(str(ROOT / "tools/prepare-atlas-fortress.py"))
project = runpy.run_path(str(ROOT / "tools/prepare-atlas-bayonet.py"))["camera_projection"]


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def surface_height(stage, east, south):
    mesh = UsdGeom.Mesh(stage.GetPrimAtPath("/Belarus/Meadow"))
    points = mesh.GetPointsAttr().Get()
    faces = mesh.GetFaceVertexIndicesAttr().Get()
    assert all(count == 3 for count in mesh.GetFaceVertexCountsAttr().Get())
    for index in range(0, len(faces), 3):
        a, b, c = (points[faces[index + offset]] for offset in range(3))
        if east < min(a[0], b[0], c[0]) or east > max(a[0], b[0], c[0]):
            continue
        if south < min(a[2], b[2], c[2]) or south > max(a[2], b[2], c[2]):
            continue
        det = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
        if abs(det) < 1e-8:
            continue
        w1 = ((b[2] - c[2]) * (east - c[0]) + (c[0] - b[0]) * (south - c[2])) / det
        w2 = ((c[2] - a[2]) * (east - c[0]) + (a[0] - c[0]) * (south - c[2])) / det
        w3 = 1 - w1 - w2
        if min(w1, w2, w3) >= -1e-5:
            return w1 * a[1] + w2 * b[1] + w3 * c[1]
    raise ValueError("Minsk anchor does not intersect the atlas land surface")


def geo_anchor(contract, terrain):
    anchor = contract["anchor"]
    city = next(c for c in read(RESOURCES / "Atlas-03-geography.json")["cities"] if c["id"] == "minsk")
    source_map = read(SOURCE / "map.json")
    latitude, longitude = anchor["latitude"], anchor["longitude"]
    assert math.dist([latitude, longitude], [source_map["latitude"], source_map["longitude"]]) < 1e-7
    assert math.dist([latitude, longitude], [53 + 54/60 + 12.78/3600, 27 + 33/60 + 22.03/3600]) < 0.0002
    km_per_degree = 6371.0088 * math.pi / 180
    east, height, south = anchor["xyz"]
    projected = [(longitude - 28) * km_per_degree * math.cos(math.radians(53.5)),
                 (53.5 - latitude) * km_per_degree]
    assert math.dist([east, south], projected) < 0.001
    terrain_height = surface_height(terrain, east, south)
    assert abs(height - terrain_height) < 0.025
    separation = math.dist([east, south], city["xyz"][::2])
    assert 0.4 <= separation <= 0.8
    return {"atlasGroundY": terrain_height, "capitalAnchorXZDistanceKm": separation, "capitalAnchor": city}


def camera_checks(path, contract):
    stage = Usd.Stage.Open(str(path))
    pose_target = contract["localAnchor"]["xyz"]
    cameras = contract["cameras"]
    assert cameras["overview"] != cameras["facade"]
    for camera in cameras.values():
        assert all(math.isfinite(v) for v in camera["eye"] + camera["target"])
        assert math.dist(camera["eye"], camera["target"]) >= 10
        assert 20 <= camera["horizontalFOVDegrees"] <= 75
    root = stage.GetPrimAtPath(contract["localAnchor"]["path"])
    meshes = [mesh for mesh in Usd.PrimRange(root) if mesh.IsA(UsdGeom.Mesh)]
    assert meshes
    xform = UsdGeom.XformCache()
    vertices = [xform.GetLocalToWorldTransform(mesh).Transform(Gf.Vec3d(*point))
                for mesh in meshes for point in UsdGeom.Mesh(mesh).GetPointsAttr().Get()]
    bounds = {}
    for name in ("overview", "facade"):
        camera = cameras[name]
        frames = {}
        for width, height in ((402, 658), (320, 450), (800, 500)):
            projected = [project(point, camera, width / height) for point in vertices]
            edges = [min(p[0] for p in projected), min(p[1] for p in projected),
                     max(p[0] for p in projected), max(p[1] for p in projected)]
            assert all(0.005 <= edge <= 0.995 for edge in edges), (name, edges)
            frames[f"{width}x{height}"] = edges
        bounds[name] = frames
    return {"anchorXYZ": pose_target, "townHallScreenBoundsNormalized": bounds, "townHallMeshes": len(meshes)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=BUILD / "integration-check.json")
    args = parser.parse_args()
    ready_path = SOURCE / "READY.json"
    ready = read(ready_path)
    assert ready["status"] == "ready" and ready["targetBuild"] == 65
    files = model_checks["verified_files"](SOURCE, ready)
    contract_path = SOURCE / ready["contract"]
    contract = read(contract_path)
    assert files[contract_path.name] == sha(contract_path)
    base = read(BASE / "READY.json")
    assert base["revision"] == "64-atlas-brest-courage-r2"
    terrain_path = RESOURCES / "Belarus-01.usdz"
    assert contract["baseAtlasSHA256"] == base["atlasSHA256"] == sha(terrain_path)
    geography = geo_anchor(contract, Usd.Stage.Open(str(terrain_path)))
    anchor = contract["localAnchor"]
    mini = model_checks["check_model"](SOURCE, contract["atlas"], "Minsk", files)
    local = model_checks["check_model"](SOURCE, contract["local"], "MinskSquare", files, anchor)
    camera_data = camera_checks(SOURCE / contract["local"]["asset"], contract)
    verification = read(SOURCE / ready["verification"])
    for kind in ("atlas", "local"):
        assert verification[kind]["usdcheckerARKitStrict"] is True
        assert verification[kind]["sha256"] == contract[kind]["sha256"]
    preview = ready.get("preview", "views/facade.jpg")
    assert files[preview] and (SOURCE / preview).read_bytes().startswith(b"\xff\xd8\xff")

    resources = {}
    for source, name in (
        (contract["atlas"]["asset"], "Atlas-08-town-hall-mini.usdz"),
        (contract["local"]["asset"], "Atlas-08-town-hall-local.usdz"),
        (preview, "Atlas-08-card-minskTownHall.jpg"),
    ):
        shutil.copyfile(SOURCE / source, RESOURCES / name)
        resources[name] = files[source]
    payload = RESOURCES / "Atlas-08-town-hall.json"
    write(payload, {
        "atlasAnchor": {key: contract["anchor"][key] for key in ("latitude", "longitude", "xyz")},
        "anchorName": anchor["name"],
        "anchorXYZ": anchor["xyz"],
        "overview": contract["cameras"]["overview"],
        "facade": contract["cameras"]["facade"],
    })
    resources[payload.name] = sha(payload)
    for name, digest in tuple(resources.items()):
        path = RESOURCES / name
        if path.suffix in (".usdz", ".json"):
            sidecar = path.with_suffix(".sha256")
            sidecar.write_text(digest + "\n")
            resources[sidecar.name] = sha(sidecar)
    write(args.report, {
        "sourceRevision": ready["version"],
        "sourceReadySHA256": sha(ready_path),
        "sourceManifestSHA256": files[contract_path.name],
        "resourcesSHA256": resources,
        "baseAtlasSHA256": base["atlasSHA256"],
        "atlasAnchor": contract["anchor"],
        "localAnchor": anchor,
        "georeference": geography,
        "cameras": contract["cameras"],
        "miniature": mini,
        "local": local,
        "geometry": camera_data,
        "previewSource": preview,
    })


if __name__ == "__main__":
    main()
