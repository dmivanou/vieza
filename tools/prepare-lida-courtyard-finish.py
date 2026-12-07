"""Stage the authored Lida 16 materials without changing 52 surface topology."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import runpy
import shutil

from pxr import Gf, Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-16"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-16"
REPLACEMENT_FIELDS = {
    "disableBasePrims": ("LidaAtlas.usdz", "/Lida/Geometry/Castle/", "assetSHA256"),
    "disableCourtyardPrims": ("Lida-14-court.usdz", "/LidaCourt14/", "layerSHA256"),
    "disableGalleryPrims": ("Lida-15-gallery.usdz", "/LidaGallery15/", "galleryLayerSHA256"),
}
SUNSET_GAIN, NIGHT_GAIN = 0.54, 0.94


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_text())


def main():
    release = read(SOURCE / "READY.json")
    prior = read(ROOT / "build/lida-15/READY.json")
    assert release["status"] == "ready" and release["baseRevision"] == prior["revision"]
    asset = SOURCE / "Lida-16-materials.usdz"
    replacement_file = SOURCE / "replacement.json"
    coverage_file = SOURCE / "material-regions.json"
    checksums_file = SOURCE / "SHA256SUMS"
    assert release["artifact"] == asset.name and sha(checksums_file) == release["checksumsSHA256"]
    sums = {}
    for line in checksums_file.read_text().splitlines():
        if not line.strip():
            continue
        digest, name = line.split(maxsplit=1)
        item = Path(name.removeprefix("*"))
        assert not item.is_absolute() and ".." not in item.parts and sha(SOURCE / item) == digest
        sums[item.as_posix()] = digest
    assert sums[asset.name] == release["sha256"]
    assert {replacement_file.name, coverage_file.name} <= sums.keys()

    wash = BUNDLE / "Lida-16-courtyard-wash.json"
    wash_check = read(BUILD / "wash-check.json")
    assert sha(wash) == wash.with_suffix(".sha256").read_text().strip() == wash_check["sha256"]
    assert wash_check["base52CourtyardSHA256"] == prior["layerSHA256"]
    assert wash_check["base52GallerySHA256"] == prior["galleryLayerSHA256"]
    assert sha(BUNDLE / "Lida-15-reflection.bin") == prior["reflectionSHA256"]

    geometry = runpy.run_path(str(ROOT / "tools/prepare-lida-castle-revision.py"))
    triangle_key, triangles = geometry["triangle_key"], geometry["triangles"]
    replacement = read(replacement_file)
    coverage = read(coverage_file)
    hidden_in_52 = set(read(BUNDLE / "Lida-15-castle.json")["disableBasePrims"])
    layer = Usd.Stage.Open(str(asset))
    root = layer.GetDefaultPrim()
    assert root and UsdGeom.GetStageUpAxis(layer) == "Y" and UsdGeom.GetStageMetersPerUnit(layer) == 1
    layer_cache = UsdGeom.XformCache()
    assert layer_cache.GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    layer_meshes = {prim.GetName(): prim for prim in Usd.PrimRange(root) if prim.IsA(UsdGeom.Mesh)}
    assert layer_meshes
    replacements = {}
    seen = set()
    for field, (filename, prefix, key) in REPLACEMENT_FIELDS.items():
        source = BUNDLE / filename
        assert sha(source) == prior[key]
        stage = Usd.Stage.Open(str(source))
        cache = UsdGeom.XformCache()
        for path in replacement[field]:
            assert path.startswith(prefix) and path not in replacements and path not in hidden_in_52
            source_prim = stage.GetPrimAtPath(path)
            assert source_prim.IsA(UsdGeom.Mesh)
            names = [prim for prim in stage.Traverse() if str(prim.GetPath()).startswith(prefix)
                     and prim.IsA(UsdGeom.Mesh) and prim.GetName() == source_prim.GetName()]
            assert len(names) == 1, path
            result = coverage[path]
            source_triangles = Counter(triangle_key(tri) for tri in triangles(source_prim, cache))
            target_triangles = Counter()
            for name in result["meshes"]:
                assert name not in seen
                seen.add(name)
                target_triangles.update(triangle_key(tri) for tri in triangles(layer_meshes[name], layer_cache))
            assert source_triangles == target_triangles, path
            assert sum(source_triangles.values()) == result["sourceTriangles"], path
            replacements[path] = result
    assert set(replacements) == set(coverage) and seen == set(layer_meshes), "Incomplete material replacement"

    model = BUNDLE / asset.name
    shutil.copyfile(asset, model)
    contract = BUNDLE / "Lida-16-finish.json"
    contract.write_text(json.dumps({
        "asset": asset.stem, **{key: replacement[key] for key in REPLACEMENT_FIELDS},
        "sunsetGain": SUNSET_GAIN, "nightGain": NIGHT_GAIN,
    }, indent=2) + "\n")
    for item in (model, contract):
        item.with_suffix(".sha256").write_text(sha(item) + "\n")
    (BUILD / "integration-check.json").write_text(json.dumps({
        "baseRevision": prior["revision"], "materialsSHA256": sha(model),
        "replacementSHA256": sums[replacement_file.name], "finishContractSHA256": sha(contract),
        "washSHA256": sha(wash), "replacements": replacements,
        "identicalTriangleCount": sum(item["sourceTriangles"] for item in replacements.values()),
        "layerMeshCount": len(layer_meshes), "reflectionSHA256": prior["reflectionSHA256"],
        "phaseGain": {"day": 0, "sunset": SUNSET_GAIN, "night": NIGHT_GAIN},
    }, indent=2, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
