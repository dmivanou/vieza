"""Verify the Blender publication and stage the three checked atlas scene inputs."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import shutil

from pxr import Gf, Usd, UsdGeom, UsdShade

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-05"
RESOURCES = ROOT / "App/Resources"
BUILD = ROOT / "build/atlas-05"


def load(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def verified_files(source, ready):
    sums_path = source / ready.get("checksums", "SHA256SUMS")
    if "checksumsSHA256" in ready:
        assert sha(sums_path) == ready["checksumsSHA256"]
    checksums = {}
    for line in sums_path.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        relative = Path(name.removeprefix("*"))
        assert not relative.is_absolute() and ".." not in relative.parts
        assert sha(source / relative) == digest, name
        checksums[relative.as_posix()] = digest
    return checksums


def check_model(source, contract, expected_root, checksums, anchor=None):
    path = source / contract["asset"]
    assert contract["sha256"] == checksums[path.name]
    stage = Usd.Stage.Open(str(path))
    assert stage
    assert UsdGeom.GetStageUpAxis(stage) == "Y" and UsdGeom.GetStageMetersPerUnit(stage) == 1
    root = stage.GetDefaultPrim()
    assert root.GetPath().pathString == "/" + expected_root == "/" + contract["root"]
    transform = UsdGeom.XformCache()
    assert transform.GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    assert set(stage.GetUsedLayers()) <= {stage.GetRootLayer(), stage.GetSessionLayer()}
    if anchor:
        node = stage.GetPrimAtPath(anchor["path"])
        assert node and node.IsA(UsdGeom.Xform) and node.GetName() == anchor["name"]
        assert math.dist(transform.GetLocalToWorldTransform(node).ExtractTranslation(), anchor["xyz"]) < 0.001

    bounds = UsdGeom.BBoxCache(Usd.TimeCode.Default(), ["default"]).ComputeWorldBound(root).ComputeAlignedRange()
    minimum, maximum = list(bounds.GetMin()), list(bounds.GetMax())
    assert math.dist(minimum, contract["boundsMin"]) < 0.001
    assert math.dist(maximum, contract["boundsMax"]) < 0.001
    triangles = 0
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Mesh):
            assert UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0]
            faces = UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get()
            assert faces and all(count == 3 for count in faces)
            triangles += len(faces)
    assert triangles == contract["triangles"]
    radius = math.hypot(max(-minimum[0], maximum[0]), max(-minimum[2], maximum[2]))
    return {"minimum": minimum, "maximum": maximum, "triangles": triangles, "uniformDisplayScale": 13 / radius}


def check_anchor(anchor):
    assert (anchor["latitude"], anchor["longitude"]) == (52.08139, 23.65639)
    km_per_degree = 6371.0088 * math.pi / 180
    xyz = anchor["xyz"]
    east = km_per_degree * (anchor["longitude"] - 28) * math.cos(math.radians(53.5))
    south = km_per_degree * (53.5 - anchor["latitude"])
    assert math.dist([east, south], xyz[::2]) < 0.001 and math.isfinite(xyz[1])
    cities = load(RESOURCES / "Atlas-03-geography.json")["cities"]
    city = next(item for item in cities if item["id"] == "brest")
    separation = math.dist(xyz[::2], city["xyz"][::2])
    assert 3 < separation < 4
    return separation


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--report", type=Path, default=BUILD / "integration-check.json")
    args = parser.parse_args()
    source = args.source
    publication_path = source / "READY.json"
    ready = load(publication_path)
    assert ready["status"] == "ready" and ready["targetBuild"] == 62
    checksums = verified_files(source, ready)
    contract_path = source / ready["contract"]
    assert checksums[contract_path.name] == sha(contract_path)
    contract = load(contract_path)
    baseline = load(BUILD.parent / "atlas-04/READY.json")
    assert contract["baseAtlasSHA256"] == baseline["atlasSHA256"] == sha(RESOURCES / "Belarus-01.usdz")
    anchor = contract["anchor"]
    separation = check_anchor(anchor)
    local_anchor = contract["localAnchor"]
    miniature = check_model(source, contract["atlas"], "Brest", checksums)
    local = check_model(source, contract["local"], "BrestGate", checksums, local_anchor)
    for camera in contract["cameras"].values():
        assert all(math.isfinite(p) for p in camera["eye"] + camera["target"])
        assert camera["eye"][2] > camera["target"][2] and 25 <= camera["horizontalFOVDegrees"] <= 60

    preview = "views/overview.jpg"
    assert checksums[preview] and (source / preview).read_bytes().startswith(b"\xff\xd8\xff")
    resources = {}
    for origin, name in (
        (contract["atlas"]["asset"], "Atlas-05-fortress-mini.usdz"),
        (contract["local"]["asset"], "Atlas-05-fortress-local.usdz"),
        (preview, "Atlas-05-card-brestFortress.jpg"),
    ):
        shutil.copyfile(source / origin, RESOURCES / name)
        resources[name] = checksums[origin]
    manifest = RESOURCES / "Atlas-05-fortress.json"
    write_json(manifest, {
        "atlasAnchor": {key: anchor[key] for key in ("latitude", "longitude", "xyz")},
        "gateAnchorName": local_anchor["name"],
        "gateXYZ": local_anchor["xyz"],
        "overview": contract["cameras"]["overview"],
        "gate": contract["cameras"]["gate"],
    })
    resources[manifest.name] = sha(manifest)
    for name, digest in tuple(resources.items()):
        path = RESOURCES / name
        if path.suffix in {".usdz", ".json"}:
            sidecar = path.with_suffix(".sha256")
            sidecar.write_text(digest + "\n")
            resources[sidecar.name] = sha(sidecar)
    write_json(args.report, {
        "publication": str(publication_path.relative_to(ROOT) if publication_path.is_absolute() else publication_path),
        "sourceReadySHA256": sha(publication_path),
        "sourceManifestSHA256": sha(contract_path),
        "baseAtlasSHA256": baseline["atlasSHA256"],
        "resourcesSHA256": resources,
        "atlasAnchor": anchor,
        "brestCityMarkerSeparationKm": separation,
        "localAnchor": local_anchor,
        "miniature": miniature,
        "local": local,
        "cameras": contract["cameras"],
        "preview": preview,
    })


if __name__ == "__main__":
    main()
