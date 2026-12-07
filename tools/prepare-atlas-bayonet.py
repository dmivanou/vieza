"""Stage the checked, single-scene export of Brest Fortress for Vieža 63."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import shutil

from pxr import Gf, Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-06"
RESOURCES = ROOT / "App/Resources"
BUILD = ROOT / "build/atlas-06"
BASE = ROOT / "build/atlas-05"


def load(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def verify_publication(ready):
    assert ready["status"] == "ready" and ready["targetBuild"] == 63
    checksums = SOURCE / ready["checksums"]
    assert sha(checksums) == ready["checksumsSHA256"]
    files = {}
    for line in checksums.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        relative = Path(name.removeprefix("*"))
        assert not relative.is_absolute() and ".." not in relative.parts
        assert sha(SOURCE / relative) == digest, name
        files[relative.as_posix()] = digest
    return files


def camera_projection(point, camera, aspect):
    eye, target = (Gf.Vec3d(*camera[key]) for key in ("eye", "target"))
    back = (eye - target).GetNormalized()
    right = Gf.Cross(Gf.Vec3d(0, 1, 0), back).GetNormalized()
    up = Gf.Cross(back, right)
    offset = point - eye
    depth = -Gf.Dot(offset, back)
    assert depth > 0
    lens = math.tan(math.radians(camera["horizontalFOVDegrees"]) / 2) * max(1, aspect / (480 / 760))
    return [0.5 + Gf.Dot(offset, right) / (2 * depth * lens),
            0.5 - Gf.Dot(offset, up) * aspect / (2 * depth * lens)]


def check_scene(path, gate, monument, cameras, base_model):
    stage = Usd.Stage.Open(str(path))
    assert stage
    assert UsdGeom.GetStageUpAxis(stage) == "Y" and UsdGeom.GetStageMetersPerUnit(stage) == 1
    assert set(stage.GetUsedLayers()) <= {stage.GetRootLayer(), stage.GetSessionLayer()}
    assert stage.GetDefaultPrim().GetPath().pathString == "/BrestGate"
    transforms = UsdGeom.XformCache()
    assert transforms.GetLocalToWorldTransform(stage.GetDefaultPrim()) == Gf.Matrix4d(1)
    assert not stage.GetPrimAtPath("/BrestGate/DistantSteel")
    for point in (gate, monument):
        prim = stage.GetPrimAtPath(point["path"])
        assert prim and prim.IsA(UsdGeom.Xform) and prim.GetName() == point["name"]
        assert sum(p.GetName() == point["name"] for p in stage.Traverse()) == 1
        assert math.dist(transforms.GetLocalToWorldTransform(prim).ExtractTranslation(), point["xyz"]) < 0.001

    base = Usd.Stage.Open(str(base_model))
    retained_meshes = 0
    for prim in base.Traverse():
        if not prim.IsA(UsdGeom.Mesh) or prim.GetName() == "DistantSteel":
            continue
        original = UsdGeom.Mesh(prim)
        replacement = UsdGeom.Mesh(stage.GetPrimAtPath(prim.GetPath()))
        assert replacement, prim.GetPath()
        for attribute in ("points", "faceVertexCounts", "faceVertexIndices"):
            assert original.GetPrim().GetAttribute(attribute).Get() == replacement.GetPrim().GetAttribute(attribute).Get(), prim.GetPath()
        retained_meshes += 1

    anchor = stage.GetPrimAtPath(monument["path"])
    monument_meshes = [prim for prim in Usd.PrimRange(anchor) if prim.IsA(UsdGeom.Mesh)]
    assert [prim.GetPath().pathString for prim in monument_meshes] == [monument["path"] + "/Monument"]
    tip = max((transforms.GetLocalToWorldTransform(prim).Transform(Gf.Vec3d(*point))
               for prim in monument_meshes for point in UsdGeom.Mesh(prim).GetPointsAttr().Get()),
              key=lambda value: value[1])
    assert 103 < tip[1] - monument["xyz"][1] < 106.5
    focus = {}
    for width, height in ((402, 620), (320, 450), (800, 500)):
        aspect = width / height
        extremities = {
            "base": camera_projection(Gf.Vec3d(*monument["xyz"]), cameras["obelisk"], aspect),
            "tip": camera_projection(tip, cameras["obelisk"], aspect),
        }
        assert all(0.025 <= coordinate <= 0.975 for pair in extremities.values() for coordinate in pair), extremities
        focus[f"{width}x{height}"] = extremities

    bounds = UsdGeom.BBoxCache(Usd.TimeCode.Default(), ["default"])
    subjects = {
        "gateFacade": bounds.ComputeWorldBound(stage.GetPrimAtPath("/BrestGate/Red")).ComputeAlignedRange(),
        "bridgeDeck": bounds.ComputeWorldBound(stage.GetPrimAtPath("/BrestGate/Board")).ComputeAlignedRange(),
        "obelisk": bounds.ComputeWorldBound(anchor).ComputeAlignedRange(),
    }
    overview_frames = {}
    for width, height in ((402, 658), (320, 450), (800, 500)):
        framing = {}
        for subject, extent in subjects.items():
            assert not extent.IsEmpty(), subject
            projected = [
                camera_projection(Gf.Vec3d(x, y, z), cameras["siteOverview"], width / height)
                for x in (extent.GetMin()[0], extent.GetMax()[0])
                for y in (extent.GetMin()[1], extent.GetMax()[1])
                for z in (extent.GetMin()[2], extent.GetMax()[2])
            ]
            edges = [min(p[0] for p in projected), min(p[1] for p in projected),
                     max(p[0] for p in projected), max(p[1] for p in projected)]
            assert all(0.01 <= edge <= 0.99 for edge in edges), (width, height, subject, edges)
            framing[subject] = edges
        overview_frames[f"{width}x{height}"] = framing
    return {
        "retainedR2MeshesWithIdenticalTopologyAndVertices": retained_meshes,
        "obeliskMeshPaths": [p.GetPath().pathString for p in monument_meshes],
        "obeliskTipXYZ": list(tip),
        "focusProjectionNormalized": focus,
        "publicOverviewSubjectBoundsNormalized": overview_frames,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=BUILD / "integration-check.json")
    args = parser.parse_args()
    publication = SOURCE / "READY.json"
    ready = load(publication)
    files = verify_publication(ready)
    baseline = load(BASE / "READY.json")
    assert baseline["revision"] == "62-atlas-brest-fortress-r2"
    base_model = BASE / baseline["artifact"] / "Atlas-05-fortress-local.usdz"
    base_digest = baseline["usdzSHA256"][base_model.name]
    assert sha(base_model) == base_digest
    assert sha(RESOURCES / "Atlas-05-fortress-mini.usdz") == baseline["usdzSHA256"]["Atlas-05-fortress-mini.usdz"]

    contract = load(SOURCE / ready["contract"])
    assert contract["anchor"] == baseline["atlasAnchor"]
    assert contract["baseAtlasSHA256"] == baseline["atlasSHA256"]
    assert contract["baseLocalSHA256"] == base_digest
    exported = contract["local"]
    gate = contract["gateAnchor"] if "gateAnchor" in contract else contract["localAnchor"]
    monument = contract["obeliskAnchor"]
    cameras = contract["cameras"]
    assert set(cameras) == {"overview", "gate", "obelisk", "siteOverview"}
    assert gate == baseline["localAnchor"]
    for name in ("overview", "gate"):
        assert cameras[name] == baseline["cameras"][name]
    for camera in cameras.values():
        assert all(math.isfinite(v) for v in camera["eye"] + camera["target"])
        assert 20 <= camera["horizontalFOVDegrees"] <= 75
        assert math.dist(camera["eye"], camera["target"]) >= 10
    seed = load(SOURCE / "map.json")
    assert math.dist(monument["xyz"][::2], seed["obeliskXZ"]) < 0.03

    assert exported["sha256"] == files[exported["asset"]]
    mesh = SOURCE / exported["asset"]
    assessment = check_scene(mesh, gate, monument, cameras, base_model)
    verification = load(SOURCE / ready["verification"])
    assert verification["usdcheckerARKitStrict"] is True
    assert verification["sha256"] == exported["sha256"]
    assert verification["triangles"] == exported["triangles"]

    target = RESOURCES / "Atlas-06-fortress-local.usdz"
    manifest = RESOURCES / "Atlas-06-bayonet.json"
    shutil.copyfile(mesh, target)
    write_json(manifest, {
        "anchorName": monument["name"],
        "anchorXYZ": monument["xyz"],
        "camera": cameras["obelisk"],
        "siteOverview": cameras["siteOverview"],
    })
    for item in (target, manifest):
        item.with_suffix(".sha256").write_text(sha(item) + "\n")
    resources = [target, target.with_suffix(".sha256"), manifest, manifest.with_suffix(".sha256")]
    write_json(args.report, {
        "sourceReadySHA256": sha(publication),
        "sourceRevision": ready["version"],
        "sourceManifestSHA256": files[ready["contract"]],
        "previousLocalUSDZSHA256": base_digest,
        "resourcesSHA256": {item.name: sha(item) for item in resources},
        "gateAnchor": gate,
        "obeliskAnchor": monument,
        "cameras": cameras,
        "geometry": assessment,
    })


if __name__ == "__main__":
    main()
