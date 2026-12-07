"""Verify and stage Blender's Church Square layer and reference camera."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import shutil

from pxr import Gf, Usd, UsdGeom, UsdShade


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-18"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-18"


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def points(stage, path, z_window=None):
    prim = stage.GetPrimAtPath(path)
    assert prim.IsA(UsdGeom.Mesh), path
    mesh = UsdGeom.Mesh(prim)
    transform = UsdGeom.XformCache().GetLocalToWorldTransform(prim)
    vertices = [list(transform.Transform(Gf.Vec3d(p))) for p in mesh.GetPointsAttr().Get()]
    if z_window:
        vertices = [p for p in vertices if z_window[0] <= p[2] <= z_window[1]]
    assert vertices, path
    return vertices


def bounds(vertices):
    return {"minimum": [min(c) for c in zip(*vertices)], "maximum": [max(c) for c in zip(*vertices)]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=BUILD / "integration-check.json")
    args = parser.parse_args()
    baseline = read(ROOT / "build/lida-17/READY.json")
    published = read(SOURCE / "READY.json")
    assert published["status"] == "ready" and published["targetBuild"] == 55
    assert baseline["revision"] == published["baseRevision"] == "54-lida-castle-street-r2"
    checksum_file = SOURCE / published["checksums"]
    assert sha(checksum_file) == published["checksumsSHA256"]
    checksums = {}
    for line in checksum_file.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        item = Path(name.removeprefix("*"))
        assert not item.is_absolute() and ".." not in item.parts
        assert sha(SOURCE / item) == digest, item
        checksums[item.as_posix()] = digest
    asset = SOURCE / published["artifact"]
    replacement_path = SOURCE / published["replacement"]
    replacement = read(replacement_path)
    assert checksums[asset.name] == published["sha256"] and asset.stat().st_size == published["bytes"]
    assert replacement_path.name in checksums
    assert asset.stem == replacement["asset"]
    for key in ("root", "requiredMeshes", "disableBasePrims"):
        if key in published:
            assert replacement[key] == published[key]

    base_asset = BUNDLE / "LidaAtlas.usdz"
    baseline_app = ROOT / "build/lida-17" / baseline["artifact"]
    assert sha(base_asset) == sha(baseline_app / base_asset.name)
    assert sha(BUNDLE / "Lida-17-tavlai.usdz") == baseline["streetSHA256"]
    base = Usd.Stage.Open(str(base_asset))
    disabled = replacement["disableBasePrims"]
    assert disabled and len(disabled) == len(set(disabled))
    previously_disabled = {
        path
        for name in ("Lida-12-catalogue", "Lida-14-courtyard", "Lida-15-castle", "Lida-16-finish", "Lida-17-street")
        for path in read(BUNDLE / (name + ".json")).get("disableBasePrims", [])
    }
    for path in disabled:
        assert (path.startswith("/Lida/Geometry/") and path not in previously_disabled
                and base.GetPrimAtPath(path).IsA(UsdGeom.Mesh)), path

    stage = Usd.Stage.Open(str(asset))
    root = stage.GetDefaultPrim()
    assert root.GetName() == replacement["root"]
    assert UsdGeom.GetStageMetersPerUnit(stage) == 1 and UsdGeom.GetStageUpAxis(stage) == "Y"
    assert UsdGeom.XformCache().GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    meshes = [prim for prim in Usd.PrimRange(root) if prim.IsA(UsdGeom.Mesh)]
    names = [prim.GetName() for prim in meshes]
    assert len(names) == len(set(names)) and set(names) == set(replacement["requiredMeshes"])
    faces = [list(UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get()) for prim in meshes]
    assert all(all(count == 3 for count in counts) for counts in faces)
    for prim in meshes:
        assert UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0], prim.GetPath()
    texture_assets = [
        prim.GetAttribute("inputs:file").Get() for prim in Usd.PrimRange(root)
        if prim.GetAttribute("inputs:file")
    ]
    assert texture_assets and all(texture and texture.resolvedPath for texture in texture_assets)

    camera = replacement["churchFocus"]
    assert all(len(camera[key]) == 3 and all(map(math.isfinite, camera[key])) for key in ("eye", "target"))
    assert math.dist(camera["eye"], camera["target"]) > 1 and 10 <= camera["horizontalFOVDegrees"] <= 110
    coordinates_path = SOURCE / published["coordinates"]
    assert coordinates_path.name in checksums
    coordinates = read(coordinates_path)
    anchors = read(BUNDLE / "LidaAtlas.coordinates.json")["anchors"]
    assert coordinates["churchFocus"] == camera
    assert coordinates["baseSHA256"] == baseline["assetSHA256"] == sha(base_asset)
    for coordinate, anchor in (("churchEntrance", "ChurchEntrance"), ("gediminas", "Gediminas")):
        assert math.dist(coordinates[coordinate], anchors[anchor]["xyz"]) < 0.01
    verification_path = SOURCE / published["verification"]
    assert verification_path.name in checksums
    verification = read(verification_path)
    assert verification["sha256"] == published["sha256"] and verification["camera"] == camera
    assert verification["triangles"] == sum(map(len, faces))
    assert verification["resolvedTextures"] == len(texture_assets)
    assert verification["portalRays"] > 0 and verification["portalBlockedByLayer"] == 0
    # Some atlas batches also include the monument or adjacent buildings. Use
    # only the church and statue vertices from those batches.
    church_parts = ("M032", "M033", "M037", "M038", "M041", "M048")
    new_church_parts = ("ChurchSquareRoof", "ChurchSquareLimestone", "ChurchSquareWarmWhite",
                        "ChurchSquareOak", "ChurchSquareWoodLight", "ChurchSquareBurnished",
                        "ChurchSquareGlass", "ChurchSquareSash", "ChurchSquareIcon")
    church = [p for name in church_parts for p in points(base, f"/Lida/Geometry/TownNE/{name}", (-250, -215))]
    church += points(base, "/Lida/Geometry/TownNW/M062")
    church += [p for name in new_church_parts
               for p in points(stage, f"{root.GetPath()}/{name}", (-250, -215))]
    memorial = [p for name in ("M037", "M039", "M042")
                for p in points(base, f"/Lida/Geometry/TownNE/{name}", (-145, -120))]
    memorial += [p for name in ("ChurchSquareSquare", "ChurchSquareFieldstone")
                 for p in points(stage, f"{root.GetPath()}/{name}")]
    marker_bounds = {"church": bounds(church), "gediminas": bounds(memorial)}
    for place, coordinate in (("church", "churchEntrance"), ("gediminas", "gediminas")):
        region = marker_bounds[place]
        assert all(lo - 0.01 <= value <= hi + 0.01 for lo, value, hi
                   in zip(region["minimum"], coordinates[coordinate], region["maximum"]))
    bundle_asset = BUNDLE / asset.name
    bundle_contract = BUNDLE / "Lida-18-church-square.json"
    shutil.copyfile(asset, bundle_asset)
    bundle_contract.write_text(json.dumps({
        **replacement, "markerBounds": marker_bounds,
    }, ensure_ascii=False, indent=2) + "\n")
    for item in (bundle_asset, bundle_contract):
        item.with_suffix(".sha256").write_text(sha(item) + "\n")
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({
        "baseRevision": baseline["revision"],
        "baseStreetSHA256": baseline["streetSHA256"],
        "asset": asset.stem,
        "churchSHA256": sha(bundle_asset),
        "churchContractSHA256": sha(bundle_contract),
        "churchFocus": camera,
        "coordinates": coordinates,
        "replacedBasePrims": disabled,
        "meshCount": len(meshes),
        "triangleCount": sum(map(len, faces)),
        "blenderVerification": verification,
        "markerBounds": marker_bounds,
    }, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
