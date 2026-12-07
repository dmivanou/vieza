"""Verify the published package and stage the resources used by the 07 viewer."""
import hashlib
import json
import shutil
import sys
from pathlib import Path, PurePosixPath
from zipfile import ZipFile

from pxr import Gf, Usd, UsdGeom, UsdShade

source, previous, stage, report = map(Path, sys.argv[1:])
ready = json.loads((source / "READY.json").read_text())
assert ready["status"] == "ready", ready
filename = "Lida-07.usdz"
assert ready.get("artifact", filename) == filename, ready

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

archive = source / filename
assert digest(archive) == ready["sha256"], filename
manifest = source / "SHA256SUMS"
if ready.get("checksumsSHA256"):
    assert digest(manifest) == ready["checksumsSHA256"], manifest
if manifest.is_file():
    for line in manifest.read_text().splitlines():
        if line.strip():
            expected, name = line.split(maxsplit=1)
            assert digest(source / name.removeprefix("*")) == expected, name

old = json.loads((previous / "coordinates.json").read_text())
current_path = source / "coordinates.json"
current = json.loads(current_path.read_text()) if current_path.is_file() else old
assert current["originWGS84"] == old["originWGS84"]
assert set(current["anchors"]) == set(old["anchors"])
current["cameras"] = old["cameras"]
domains_path = source / "domains.json"
domains = json.loads((domains_path if domains_path.is_file() else previous / "domains.json").read_text())

stage.mkdir(parents=True, exist_ok=True)
scene_file = stage / filename
shutil.copyfile(archive, scene_file)
assert digest(scene_file) == ready["sha256"]
scene = Usd.Stage.Open(str(scene_file))
assert scene and UsdGeom.GetStageUpAxis(scene) == "Y"
assert UsdGeom.GetStageMetersPerUnit(scene) == 1.0
assert str(scene.GetDefaultPrim().GetPath()) == "/Lida"
cache = UsdGeom.XformCache()
assert Gf.IsClose(cache.GetLocalToWorldTransform(scene.GetDefaultPrim()), Gf.Matrix4d(1), 1e-6)

anchor_errors = {}
anchor_displacements = {}
for key, anchor in current["anchors"].items():
    prim = scene.GetPrimAtPath(anchor["prim"])
    assert prim and prim.GetName() == key, key
    xyz = cache.GetLocalToWorldTransform(prim).ExtractTranslation()
    anchor_errors[key] = (xyz - Gf.Vec3d(*anchor["xyz"])).GetLength()
    anchor_displacements[key] = (xyz - Gf.Vec3d(*old["anchors"][key]["xyz"])).GetLength()
assert max(anchor_errors.values()) < 0.005, anchor_errors
assert max(anchor_displacements.values()) < 0.005, anchor_displacements

water_path = "/Lida/Geometry/WaterSurface"
mesh = UsdGeom.Mesh.Get(scene, water_path)
assert mesh
material, _ = UsdShade.MaterialBindingAPI(mesh).ComputeBoundMaterial()
assert material
shader, _, _ = material.ComputeSurfaceSource()
assert shader
for channel, expected in (("diffuseColor", "LakeColor.png"), ("normal", "LakeNormal.png"),
                          ("roughness", "LakeRoughness.png")):
    connected = shader.GetInput(channel).GetConnectedSource()
    assert connected and PurePosixPath(connected[0].GetInput("file").Get().path).name == expected, channel

transform = cache.GetLocalToWorldTransform(mesh.GetPrim())
points = [transform.Transform(point) for point in mesh.GetPointsAttr().Get()]
height_error = max(abs(point[1] - domains["waterHeight"]) for point in points)
assert height_error < 0.005, height_error
uv = UsdGeom.PrimvarsAPI(mesh).FindPrimvarWithInheritance("st")
uvs = uv.ComputeFlattened()
if uv.GetInterpolation() == "faceVarying":
    points = [points[index] for index in mesh.GetFaceVertexIndicesAttr().Get()]
else:
    assert uv.GetInterpolation() in ("varying", "vertex"), uv.GetInterpolation()
assert len(uvs) == len(points)
west, south, east, north = domains["lake"]
uv_error = max(max(abs((point[0] - west) / (east - west) - st[0]),
                   abs((-point[2] - south) / (north - south) - st[1])) for point, st in zip(points, uvs))
assert uv_error < 0.001, uv_error

with ZipFile(scene_file) as package:
    names = {PurePosixPath(path).name: path for path in package.namelist()}
    textures = {}
    for label in ("LakeColor", "LakeNormal", "LakeRoughness", "LakeExposure"):
        name = f"{label}.png"
        assert name in names, name
        (stage / name).write_bytes(package.read(names[name]))
        textures[name] = digest(stage / name)

with ZipFile(previous / "Lida-06.usdz") as package:
    names = {PurePosixPath(path).name: path for path in package.namelist()}
    matching_textures = {name: hashlib.sha256(package.read(names[name])).hexdigest() == checksum
                         for name, checksum in textures.items()}

(stage / "coordinates.json").write_text(json.dumps(current, ensure_ascii=False, indent=2) + "\n")
(stage / "domains.json").write_text(json.dumps(domains, indent=2) + "\n")
report.write_text(json.dumps({
    "assetSHA256": ready["sha256"], "metersPerUnit": 1, "up": "Y",
    "anchorErrorM": anchor_errors, "anchorDisplacementFrom06M": anchor_displacements,
    "cameraContract": "blender/lida-06/coordinates.json",
    "coordinatesSource": str(current_path if current_path.is_file() else previous / "coordinates.json"),
    "waterDomainSource": str(domains_path if domains_path.is_file() else previous / "domains.json"),
    "water": {"prim": water_path, "maxHeightErrorM": height_error, "maxUVError": uv_error, "texturesSHA256": textures, "texturesSameAs06": matching_textures},
}, indent=2) + "\n")
