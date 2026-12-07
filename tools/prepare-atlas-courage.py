"""Verify and stage the Atlas 07 Brest Fortress RealityKit scene."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import runpy
import shutil

from pxr import Gf, Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-07"
RESOURCE = ROOT / "App/Resources"
BUILD = ROOT / "build/atlas-07"
BASE = ROOT / "build/atlas-06"
project = runpy.run_path(str(ROOT / "tools/prepare-atlas-bayonet.py"))["camera_projection"]


def load(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def published_files(ready):
    sums = SOURCE / ready["checksums"]
    assert sha(sums) == ready["checksumsSHA256"]
    published = {}
    for line in sums.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        relative = Path(name.removeprefix("*"))
        assert not relative.is_absolute() and ".." not in relative.parts
        assert sha(SOURCE / relative) == digest, name
        published[relative.as_posix()] = digest
    return published


def check_geometry(path, old_path, anchors, cameras):
    stage = Usd.Stage.Open(str(path))
    old = Usd.Stage.Open(str(old_path))
    assert stage and old
    assert UsdGeom.GetStageUpAxis(stage) == "Y" and UsdGeom.GetStageMetersPerUnit(stage) == 1
    assert set(stage.GetUsedLayers()) <= {stage.GetRootLayer(), stage.GetSessionLayer()}
    root = stage.GetDefaultPrim()
    assert root.GetPath().pathString == "/BrestGate"
    xforms = UsdGeom.XformCache()
    assert xforms.GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    for anchor in anchors:
        prim = stage.GetPrimAtPath(anchor["path"])
        assert prim and prim.IsA(UsdGeom.Xform) and prim.GetName() == anchor["name"]
        assert sum(p.GetName() == anchor["name"] for p in stage.Traverse()) == 1
        assert math.dist(xforms.GetLocalToWorldTransform(prim).ExtractTranslation(), anchor["xyz"]) < 0.001

    retained = []
    changed = []
    for prior in old.Traverse():
        if not prior.IsA(UsdGeom.Mesh):
            continue
        current = stage.GetPrimAtPath(prior.GetPath())
        same = current and all(prior.GetAttribute(name).Get() == current.GetAttribute(name).Get()
                               for name in ("points", "faceVertexCounts", "faceVertexIndices"))
        mesh_path = prior.GetPath().pathString
        if same:
            retained.append(mesh_path)
        else:
            assert mesh_path.startswith("/BrestGate/CeremonialSquare/"), mesh_path
            changed.append(mesh_path)

    sculpture = stage.GetPrimAtPath(anchors[-1]["path"])
    meshes = [prim for prim in Usd.PrimRange(sculpture) if prim.IsA(UsdGeom.Mesh)]
    assert meshes
    bounds = UsdGeom.BBoxCache(Usd.TimeCode.Default(), ["default"]).ComputeWorldBound(sculpture).ComputeAlignedRange()
    dimensions = list(bounds.GetSize())
    assert all(math.isfinite(d) and d > 0 for d in dimensions)
    points = [xforms.GetLocalToWorldTransform(prim).Transform(Gf.Vec3d(*point))
              for prim in meshes for point in UsdGeom.Mesh(prim).GetPointsAttr().Get()]
    framing = {}

    def screen_bounds(subject, camera, aspect):
        projection = [project(point, camera, aspect) for point in subject]
        return [min(p[0] for p in projection), min(p[1] for p in projection),
                max(p[0] for p in projection), max(p[1] for p in projection)]

    for pose in (("courageR1" if "courageR1" in cameras else "courage"), "courageSide"):
        frames = {}
        for width, height in ((402, 620), (320, 450), (800, 500)):
            edges = screen_bounds(points, cameras[pose], width / height)
            assert all(0.005 <= edge <= 0.995 for edge in edges), (pose, width, height, edges)
            frames[f"{width}x{height}"] = edges
        framing[pose] = frames

    face_names = {"FaceAndJaw", "FoldedFieldCap", "EarLeft", "EarRight"}
    face_points = [xforms.GetLocalToWorldTransform(prim).Transform(Gf.Vec3d(*point))
                   for prim in meshes if prim.GetName() in face_names
                   for point in UsdGeom.Mesh(prim).GetPointsAttr().Get()]
    assert face_points
    front_bounds = screen_bounds(face_points, cameras["courage"], 402 / 620)
    profile_bounds = screen_bounds(face_points, cameras["profileDetail"], 402 / 620)
    assert all(0.005 <= edge <= 0.995 for edge in front_bounds + profile_bounds), (front_bounds, profile_bounds)

    obelisk = stage.GetPrimAtPath(anchors[1]["path"] + "/Monument")
    assert obelisk.IsA(UsdGeom.Mesh)
    obelisk_points = [xforms.GetLocalToWorldTransform(obelisk).Transform(Gf.Vec3d(*point))
                      for point in UsdGeom.Mesh(obelisk).GetPointsAttr().Get()]
    overview = cameras["siteOverview"]
    overview_bounds = {
        "courage": screen_bounds(points, overview, 402 / 640),
        "obelisk": screen_bounds(obelisk_points, overview, 402 / 640),
    }
    for edges in overview_bounds.values():
        assert all(0.005 <= edge <= 0.995 for edge in edges), edges

    photo_profile = cameras["profileDetail"]
    eye = Gf.Vec3d(*photo_profile["eye"])
    direction = Gf.Vec3d(*photo_profile["target"]) - eye
    visible_obelisk = [point for point in obelisk_points if Gf.Dot(point - eye, direction) > 0]
    profile_obelisk = screen_bounds(visible_obelisk, photo_profile, 402 / 620) if visible_obelisk else None
    if "courageR1" in cameras and profile_obelisk:
        horizontal_gap = max(profile_bounds[0] - profile_obelisk[2], profile_obelisk[0] - profile_bounds[2])
        vertical_gap = max(profile_bounds[1] - profile_obelisk[3], profile_obelisk[1] - profile_bounds[3])
        assert max(horizontal_gap, vertical_gap) > 0.01, (profile_bounds, profile_obelisk)

    front, side = (cameras[key]["eye"] for key in ("courage", "courageSide"))
    anchor_x, _, anchor_z = anchors[-1]["xyz"]
    angle = math.degrees(math.atan2(side[2] - anchor_z, side[0] - anchor_x)
                         - math.atan2(front[2] - anchor_z, front[0] - anchor_x))
    separation = abs((angle + 180) % 360 - 180)
    assert separation > 25
    return {
        "retainedMeshes": len(retained),
        "changedBaseMeshes": changed,
        "sculptureMeshes": [prim.GetPath().pathString for prim in meshes],
        "sculptureBoundsXYZ": [list(bounds.GetMin()), list(bounds.GetMax())],
        "frontToSideAzimuthSeparationDegrees": separation,
        "focusScreenBoundsNormalized": framing,
        "frontFaceScreenBoundsNormalized": front_bounds,
        "profileFaceScreenBoundsNormalized": profile_bounds,
        "profileObeliskScreenBoundsNormalized": profile_obelisk,
        "publicOverviewScreenBoundsNormalized": overview_bounds,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=BUILD / "integration-check.json")
    args = parser.parse_args()
    ready_file = SOURCE / "READY.json"
    ready = load(ready_file)
    assert ready["status"] == "ready" and ready["targetBuild"] == 64
    published = published_files(ready)
    base = load(BASE / "READY.json")
    assert base["revision"] == "63-atlas-brest-bayonet-r2"
    base_model = BASE / base["artifact"] / "Atlas-06-fortress-local.usdz"
    assert sha(base_model) == base["localUSDZSHA256"]

    contract_file = ready["contract"]
    contract = load(SOURCE / contract_file)
    cameras = contract["cameras"]
    for name, camera in base["cameras"].items():
        assert cameras[name] == camera, name
    for pose in ("courage", "courageSide", "profileDetail"):
        camera = cameras[pose]
        assert math.dist(camera["eye"], camera["target"]) >= 10
        assert 20 <= camera["horizontalFOVDegrees"] <= 75
    courage = contract["courageAnchor"]
    assert math.dist(courage["xyz"], load(SOURCE / "map.json")["xyz"]) < 0.02
    gate = contract["gateAnchor"]
    obelisk = contract["obeliskAnchor"]
    assert gate == base["gateAnchor"] and obelisk == base["obeliskAnchor"]
    mesh = SOURCE / ready["artifact"]
    assert contract["baseLocalSHA256"] == base["localUSDZSHA256"]
    assert contract["anchor"] == base["atlasAnchor"]
    assert contract["baseAtlasSHA256"] == base["atlasSHA256"]
    assert published[mesh.name] == ready["sha256"] == contract["local"]["sha256"]
    verify = load(SOURCE / ready["verification"])
    assert verify["usdcheckerARKitStrict"] is True and verify["sha256"] == ready["sha256"]
    geometry = check_geometry(mesh, base_model, [gate, obelisk, courage], cameras)

    local = RESOURCE / "Atlas-07-fortress-local.usdz"
    manifest = RESOURCE / "Atlas-07-courage.json"
    shutil.copyfile(mesh, local)
    write_json(manifest, {
        "anchorName": courage["name"],
        "anchorXYZ": courage["xyz"],
        "camera": cameras["courage"],
        "sideCamera": cameras["courageSide"],
        "profileCamera": cameras["profileDetail"],
    })
    outputs = {}
    for file in (local, manifest):
        outputs[file.name] = sha(file)
        digest = file.with_suffix(".sha256")
        digest.write_text(outputs[file.name] + "\n")
        outputs[digest.name] = sha(digest)
    write_json(args.report, {
        "sourceRevision": ready["version"],
        "sourceReadySHA256": sha(ready_file),
        "sourceManifestSHA256": published[contract_file],
        "baseLocalUSDZSHA256": sha(base_model),
        "resourcesSHA256": outputs,
        "gateAnchor": gate,
        "obeliskAnchor": obelisk,
        "courageAnchor": courage,
        "cameras": cameras,
        "geometry": geometry,
    })


if __name__ == "__main__":
    main()
