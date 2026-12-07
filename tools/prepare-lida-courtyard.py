"""Stage the checksum-verified Lida 14 layer and its two reference cameras."""
import hashlib
import json
import math
import shutil
from pathlib import Path

from pxr import Gf, Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-14"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-14"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_text())


def main():
    release = read(SOURCE / "READY.json")
    previous = read(ROOT / "build/lida-13/READY.json")
    assert release["status"] == "ready" and release["baseRevision"] == previous["revision"]
    assert release["base08SHA256"] == previous["assetSHA256"] == sha(BUNDLE / "LidaAtlas.usdz")
    assert release["artifact"] == "Lida-14-court.usdz"
    asset = SOURCE / release["artifact"]
    cameras_file = SOURCE / "cameras.json"
    manifest = SOURCE / "SHA256SUMS"
    assert sha(asset) == release["sha256"] and sha(manifest) == release["checksumsSHA256"]
    checksums = {}
    for line in manifest.read_text().splitlines():
        if not line.strip():
            continue
        digest, name = line.split(maxsplit=1)
        item = Path(name.removeprefix("*"))
        assert not item.is_absolute() and ".." not in item.parts
        assert sha(SOURCE / item) == digest, name
        checksums[str(item)] = digest
    assert checksums[asset.name] == release["sha256"]
    assert checksums[cameras_file.name] == release["camerasSHA256"] == sha(cameras_file)

    stage = Usd.Stage.Open(str(asset))
    prim = stage.GetDefaultPrim()
    assert prim and UsdGeom.GetStageUpAxis(stage) == "Y" and UsdGeom.GetStageMetersPerUnit(stage) == 1
    assert UsdGeom.XformCache().GetLocalToWorldTransform(prim) == Gf.Matrix4d(1)
    meshes = [UsdGeom.Mesh(obj) for obj in Usd.PrimRange(prim) if obj.IsA(UsdGeom.Mesh)]
    assert meshes
    geometry = read(SOURCE / release["geometryCheck"])
    assert geometry["cameraSHA256"] == release["camerasSHA256"]
    assert geometry["base"]["minWidthM"] == geometry["withCourt"]["minWidthM"]
    camera_contract = read(cameras_file)
    cameras = camera_contract["cameras"]
    photo_source = ROOT / "design/lida-14/photo-camera.json"
    photo = read(photo_source)
    assert camera_contract["phase"] == "day"
    assert [camera["id"] for camera in cameras] == ["from_entry", "back_to_gate"]
    assert camera_contract["defaultViewpoint"] == "back_to_gate"
    assert camera_contract["displayOrder"] == ["back_to_gate", "from_entry"]
    assert photo["id"] == "court_photo" and photo["phase"] == "day"
    for camera in [*cameras, photo]:
        assert all(len(camera[name]) == 3 and all(math.isfinite(value) for value in camera[name])
                   for name in ("eye", "target"))
        assert 10 <= camera["horizontalFOVDegrees"] <= 110 and math.dist(camera["eye"], camera["target"]) > 1

    model = BUNDLE / asset.name
    descriptor = BUNDLE / "Lida-14-courtyard.json"
    shutil.copyfile(asset, model)
    descriptor.write_text(json.dumps({
        "asset": asset.stem, "cameras": cameras,
        "photoCamera": {key: photo[key] for key in ("id", "eye", "target", "horizontalFOVDegrees")},
    }, indent=2) + "\n")
    for item in (model, descriptor):
        item.with_suffix(".sha256").write_text(sha(item) + "\n")
    (BUILD / "integration-check.json").write_text(json.dumps({
        "layerSHA256": sha(model), "camerasSourceSHA256": checksums[cameras_file.name],
        "courtyardContractSHA256": sha(descriptor), "baselineRevision": previous["revision"],
        "meshCount": len(meshes),
        "faceCount": sum(len(mesh.GetFaceVertexCountsAttr().Get()) for mesh in meshes),
        "cameras": cameras, "photoCamera": photo, "photoCameraSourceSHA256": sha(photo_source),
    }, indent=2) + "\n")


if __name__ == "__main__":
    main()
