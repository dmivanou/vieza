"""Verify and stage the final Castle Street layer for the main Vieža atlas."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil

from pxr import Gf, Usd, UsdGeom, UsdShade


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-17"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-17"


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=SOURCE / "READY.json")
    parser.add_argument("--report", type=Path, default=BUILD / "integration-check.json")
    args = parser.parse_args()
    baseline = read(ROOT / "build/lida-16/READY.json")
    published = read(args.manifest)
    assert published["status"] == "ready" and published["targetBuild"] == 54
    assert baseline["revision"] == published["baseRevision"] == "53-lida-courtyard-finish-r3"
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
    contract = read(replacement_path)
    coordinates = read(SOURCE / published["coordinates"])
    visibility = read(SOURCE / published["visibility"])
    assert checksums[asset.name] == published["sha256"] and asset.stat().st_size == published["bytes"]
    assert {replacement_path.name, published["coordinates"], published["visibility"]} <= checksums.keys()
    assert asset.stem == contract["asset"]
    for key in ("root", "requiredMeshes", "disableBasePrims", "disableQuarterPrims"):
        assert contract[key] == published[key]

    prior_quarter = BUNDLE / "Lida-12-quarter.usdz"
    assert coordinates["quarterSHA256"] == sha(prior_quarter) == baseline["quarterSHA256"]
    assert sha(BUNDLE / "Lida-12-catalogue.json") == baseline["catalogueSHA256"]
    stage = Usd.Stage.Open(str(asset))
    root = stage.GetDefaultPrim()
    assert root.GetName() == contract["root"]
    assert UsdGeom.GetStageMetersPerUnit(stage) == coordinates["metersPerUnit"] == 1
    assert UsdGeom.GetStageUpAxis(stage) == coordinates["upAxis"] == "Y"
    assert UsdGeom.XformCache().GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    meshes = [prim for prim in Usd.PrimRange(root) if prim.IsA(UsdGeom.Mesh)]
    assert sorted(prim.GetName() for prim in meshes) == sorted(contract["requiredMeshes"])
    faces = [list(UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get()) for prim in meshes]
    assert all(all(count == 3 for count in counts) for counts in faces)
    assert sum(map(len, faces)) == coordinates["triangles"]
    paving = stage.GetPrimAtPath(root.GetPath().AppendChild("Tavlai17Paving"))
    material, _ = UsdShade.MaterialBindingAPI(paving).ComputeBoundMaterial()
    texture = stage.GetPrimAtPath(material.GetPath().AppendChild("Texture")).GetAttribute("inputs:file").Get()
    assert texture.resolvedPath

    quarter = Usd.Stage.Open(str(prior_quarter))
    assert not contract["disableBasePrims"]
    assert contract["disableQuarterPrims"] and len(set(contract["disableQuarterPrims"])) == len(contract["disableQuarterPrims"])
    for path in contract["disableQuarterPrims"]:
        assert path.startswith("/LidaQuarter12/Tavlai7/") and quarter.GetPrimAtPath(path).IsA(UsdGeom.Mesh)
    assert coordinates["coveredApproach"] and coordinates["overlapWithPriorPavingM2"] < 0.001
    for angle in ("191", "254"):
        entrances = visibility[angle]["entrances"]
        assert set(entrances) == {"tavlai", "grill1323"}
        assert all(probe["rays"] and probe["blockedByNewVegetation"] == 0 for probe in entrances.values())

    bundle_asset = BUNDLE / asset.name
    bundle_contract = BUNDLE / "Lida-17-street.json"
    shutil.copyfile(asset, bundle_asset)
    shutil.copyfile(replacement_path, bundle_contract)
    for item in (bundle_asset, bundle_contract):
        item.with_suffix(".sha256").write_text(sha(item) + "\n")
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({
        "baseRevision": baseline["revision"],
        "streetSHA256": sha(bundle_asset),
        "streetContractSHA256": sha(bundle_contract),
        "replacedQuarterPrims": contract["disableQuarterPrims"],
        "meshCount": len(meshes),
        "coordinates": coordinates,
        "blenderVisibility": visibility,
    }, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
