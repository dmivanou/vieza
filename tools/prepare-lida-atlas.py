"""Stage a verified Lida USDZ and its offline atlas resources."""
import argparse
import hashlib
import json
import math
import shutil
import struct
import subprocess
import sys
from pathlib import Path, PurePosixPath
from zipfile import ZipFile

from pxr import Usd, UsdGeom

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--reference-07", action="store_true", help="compile integration against the accepted temporary baseline")
lighting = parser.add_mutually_exclusive_group()
lighting.add_argument("--lighting-09", action="store_true", help="add the published fixture contract for the lighting revision")
lighting.add_argument("--lighting-10", action="store_true", help="stage the lighting and baked overlay for build 47")
lighting.add_argument("--west-11", action="store_true", help="stage the verified west approach for build 48")
args = parser.parse_args()
iteration = "07" if args.reference_07 else "08"
source = root / "blender" / f"lida-{iteration}"
previous = root / "blender/lida-07"
ready = json.loads((source / "READY.json").read_text())
assert ready["status"] == "ready" and ready["artifact"] == f"Lida-{iteration}.usdz"
archive = source / ready["artifact"]

def checksum(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

if args.west_11:
    published = root / "blender/lida-11"
    output = root / "App/Resources"
    release = json.loads((published / "READY.json").read_text())
    baseline = json.loads((root / "build/lida-10/READY.json").read_text())
    assert release["status"] == "ready" and release["artifact"] == "Lida-11-west.usdz"
    assert release["baseRevision"] == baseline["revision"] and release["additionalLights"] == 0
    assert release["base08SHA256"] == baseline["assetSHA256"]
    assert release["lightingSHA256"] == baseline["lightingSHA256"]
    assert release["baseOverlaySHA256"] == baseline["overlaySHA256"]
    manifest = published / "SHA256SUMS"
    assert checksum(manifest) == release["checksumsSHA256"]
    checksums = {}
    for line in manifest.read_text().splitlines():
        if line.strip():
            digest, name = line.split(maxsplit=1)
            name = name.removeprefix("*")
            assert checksum(published / name) == digest, name
            checksums[name] = digest
    assert checksums[release["artifact"]] == release["sha256"]
    assert checksums[release["layout"]] == release["layoutSHA256"]
    for key, name in [("assetSHA256", "LidaAtlas.usdz"), ("lightingSHA256", "Lida-10-lights.json"),
                      ("overlaySHA256", "Lida-10-overlay.usdz")]:
        assert baseline[key] == checksum(output / name)
    stage = Usd.Stage.Open(str(published / release["artifact"]))
    assert stage and stage.GetDefaultPrim()
    assert UsdGeom.GetStageMetersPerUnit(stage) == 1.0 and UsdGeom.GetStageUpAxis(stage) == "Y"
    for source_name, destination in [(release["artifact"], "Lida-11-west.usdz"), (release["layout"], release["layoutBundleName"])]:
        assert source_name in checksums
        shutil.copyfile(published / source_name, output / destination)
        (output / Path(destination).with_suffix(".sha256")).write_text(checksums[source_name] + "\n")
        print(f"{destination}: {checksums[source_name]}")
    sys.exit()

if args.lighting_10:
    published = root / "blender/lida-10"
    output = root / "App/Resources"
    release = json.loads((published / "READY.json").read_text())
    manifest = published / "SHA256SUMS"
    assert release["status"] == "ready" and checksum(manifest) == release["checksumsSHA256"]
    checksums = {}
    for line in manifest.read_text().splitlines():
        if line.strip():
            digest, name = line.split(maxsplit=1)
            name = name.removeprefix("*")
            assert checksum(published / name) == digest, name
            checksums[name] = digest

    resource_names = ("Lida-10-lights.json", "Lida-10-overlay.usdz")
    assert (release["artifact"], release["overlay"]) == resource_names
    assert checksums[resource_names[0]] == release["lightingSHA256"]
    assert checksums[resource_names[1]] == release["overlaySHA256"]
    fixtures = json.loads((published / resource_names[0]).read_text())
    assert fixtures["baseSHA256"] == release["base08SHA256"] == ready["sha256"] == checksum(output / "LidaAtlas.usdz")
    assert len(fixtures["lights"]) == release["fixtures"] and release["maxActive"] == 6
    contract = json.loads((output / "LidaAtlas.coordinates.json").read_text())
    assert contract["sourceSHA256"] == ready["sha256"] and "shore" in contract
    overlay = Usd.Stage.Open(str(published / resource_names[1]))
    assert overlay and overlay.GetDefaultPrim()
    assert UsdGeom.GetStageMetersPerUnit(overlay) == 1.0 and UsdGeom.GetStageUpAxis(overlay) == "Y"
    wash = overlay.GetDefaultPrim().GetChild("MasonryWash")
    mesh = UsdGeom.Mesh(wash)
    points = mesh.GetPointsAttr().Get()
    faces = mesh.GetFaceVertexIndicesAttr().Get()
    uv = UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st").ComputeFlattened()
    assert len(points) == len(uv) and faces and all(count == 3 for count in mesh.GetFaceVertexCountsAttr().Get())
    transform = UsdGeom.XformCache().GetLocalToWorldTransform(wash)
    mirror_vertices = b"".join(struct.pack("<8f", *transform.Transform(points[index]), 1, *uv[index], 0, 0)
                               for index in faces)
    with ZipFile(published / resource_names[1]) as package:
        # Preserve the straight-alpha atlas. Xcode converts bundled PNG files to premultiplied CgBI.
        (output / "Lida-10-masonry-atlas.dat").write_bytes(package.read("Masonry.png"))
        (output / "Lida-10-paving-atlas.dat").write_bytes(package.read("Pool.png"))
    (output / "Lida-10-masonry.bin").write_bytes(mirror_vertices)
    for name in resource_names:
        shutil.copyfile(published / name, output / name)
        (output / Path(name).with_suffix(".sha256")).write_text(checksums[name] + "\n")
        print(f"{name}: {checksums[name]}")
    sys.exit()

assert checksum(archive) == ready["sha256"]
manifest = source / "SHA256SUMS"
assert checksum(manifest) == ready["checksumsSHA256"]
for line in manifest.read_text().splitlines():
    if line.strip():
        expected, name = line.split(maxsplit=1)
        assert checksum(source / name.removeprefix("*")) == expected, name

lights_source = root / "blender/lida-09"
lights_file = lights_source / "Lida-09-lights.json"
if args.lighting_09:
    lights_ready = json.loads((lights_source / "READY.json").read_text())
    assert lights_ready["status"] == "ready"
    assert lights_ready["artifact"] == lights_file.name
    assert lights_ready["base08SHA256"] == ready["sha256"]
    assert checksum(lights_file) == lights_ready["sha256"]
    lights_manifest = lights_source / "SHA256SUMS"
    if lights_ready.get("checksumsSHA256"):
        assert checksum(lights_manifest) == lights_ready["checksumsSHA256"]
    checked = set()
    for line in lights_manifest.read_text().splitlines():
        if line.strip():
            expected, name = line.split(maxsplit=1)
            name = name.removeprefix("*")
            assert checksum(lights_source / name) == expected, name
            checked.add(name)
    assert lights_file.name in checked
    assert json.loads(lights_file.read_text())["baseSHA256"] == ready["sha256"], "lighting geometry revision"

contract = json.loads((source / "coordinates.json").read_text())
scene = Usd.Stage.Open(str(archive))
assert scene and scene.GetDefaultPrim().GetPath().pathString == "/Lida"
assert UsdGeom.GetStageMetersPerUnit(scene) == 1.0 and UsdGeom.GetStageUpAxis(scene) == "Y"
cache = UsdGeom.XformCache()
errors = {}
for name, anchor in contract["anchors"].items():
    prim = scene.GetPrimAtPath(anchor["prim"])
    assert prim and name == prim.GetName()
    point = cache.GetLocalToWorldTransform(prim).ExtractTranslation()
    errors[name] = max(abs(a - b) for a, b in zip(point, anchor["xyz"]))
assert len(errors) >= 11 and max(errors.values()) < 0.01
assert {"CastleCourt", "GediminasLabel", "ChurchLabel"} <= errors.keys()

# Structural batches only. The apron's paving and separate approach paths are outside the castle.
castle = scene.GetPrimAtPath("/Lida/Geometry/Castle")
structure_names = {"M001", "M003", "M004", "M005", "M006", "M007", "M008", "M010", "M011", "M012"}
structure = [prim for prim in castle.GetChildren() if prim.GetName() in structure_names]
assert {prim.GetName() for prim in structure} == structure_names
vertices = [
    cache.GetLocalToWorldTransform(prim).Transform(vertex)
    for prim in structure
    for vertex in UsdGeom.Mesh(prim).GetPointsAttr().Get()
]
castle_bounds = {
    "minimum": [min(point[axis] for point in vertices) for axis in range(3)],
    "maximum": [max(point[axis] for point in vertices) for axis in range(3)],
    "meshPaths": [prim.GetPath().pathString for prim in structure],
}

out = root / "App/Resources"
shutil.copyfile(archive, out / "LidaAtlas.usdz")
assert checksum(out / "LidaAtlas.usdz") == ready["sha256"]
(out / "LidaAtlas.sha256").write_text(ready["sha256"] + "\n")
record = {
    "sourceIteration": iteration, "sourceSHA256": ready["sha256"], "anchors": contract["anchors"],
    "metersPerUnit": 1, "upAxis": "Y", "anchorMaxAxisErrorsM": errors,
    "overview": contract["cameras"].get(ready.get("defaultCamera", "TownOverview")),
    "castleBounds": castle_bounds,
}
if args.lighting_09:
    shore = contract["cameras"]["LakeView"]
    record["shore"] = {
        "eye": shore["eye"], "target": shore["target"],
        "horizontalFOVDegrees": math.degrees(2 * math.atan(shore["sensorWidthMM"] / (2 * shore["lensMM"]))),
    }
    record["lightingSHA256"] = checksum(lights_file)
    shutil.copyfile(lights_file, out / lights_file.name)
    (out / "Lida-09-lights.sha256").write_text(record["lightingSHA256"] + "\n")
catalogue = out / "LidaAtlas.coordinates.json"
catalogue.write_text(json.dumps(record, indent=2, ensure_ascii=False) + "\n")
(out / "LidaAtlas.coordinates.sha256").write_text(checksum(catalogue) + "\n")
shutil.copyfile(source / "domains.json" if (source / "domains.json").is_file() else previous / "domains.json", out / "domains.json")
shutil.copyfile(root / "Viewer/Lida06/Water.metal.txt", out / "Water.metal.txt")
assert scene.GetPrimAtPath("/Lida/Geometry/WaterSurface").IsValid()
with ZipFile(archive) as package:
    resources = {PurePosixPath(path).name: path for path in package.namelist()}
    for name in ("LakeColor.png", "LakeNormal.png", "LakeRoughness.png", "LakeExposure.png"):
        (out / name).write_bytes(package.read(resources[name]))
subprocess.run([sys.executable, str(root / "Viewer/Lida06/prepare-reflection.py"), str(archive),
                str(out / "CastleReflection.bin")], check=True)
previews = [source / "views/TownOverview.jpg", source / "views/LakeView.jpg", previous / "views/LakeView.jpg"]
shutil.copyfile(next(path for path in previews if path.is_file()), out / "Destination-lida.jpg")
print(f"Atlas asset {iteration}: {ready['sha256']}")
