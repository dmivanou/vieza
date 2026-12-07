"""Stage the Lida 15 layer, exact mesh replacements, and full reflection geometry."""
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import shutil
import struct

from pxr import Gf, Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-15"
DESIGN = ROOT / "design/lida-15"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-15"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_text())


def triangle_key(points):
    # Compare topology regardless of winding, material, or float packing.
    return tuple(sorted(tuple(round(value * 10_000) for value in point[:3]) for point in points))


def triangles(prim, cache):
    mesh = UsdGeom.Mesh(prim)
    matrix = cache.GetLocalToWorldTransform(prim)
    vertices = [tuple(matrix.Transform(point)) for point in mesh.GetPointsAttr().Get()]
    indices = mesh.GetFaceVertexIndicesAttr().Get()
    start = 0
    for count in mesh.GetFaceVertexCountsAttr().Get():
        face = indices[start:start + count]
        start += count
        for i in range(1, count - 1):
            yield (vertices[face[0]], vertices[face[i]], vertices[face[i + 1]])


def reflection_triangles(path):
    data = path.read_bytes()
    assert len(data) > 0 and len(data) % 96 == 0
    result = Counter()
    for triangle in struct.iter_unpack("<24f", data):
        assert all(math.isfinite(value) for value in triangle)
        assert triangle[3] == triangle[11] == triangle[19] == 1
        result[triangle_key((triangle[:3], triangle[8:11], triangle[16:19]))] += 1
    return result


def check_replacements(base, court, replacement):
    disabled = []
    for path, stage, prefix in (
        *((path, base, "/Lida/Geometry/Castle/") for path in replacement["disableBasePrims"]),
        *((path, court, "/LidaCourt14/") for path in replacement["disableCourtyardPrims"]),
    ):
        assert path.startswith(prefix)
        prim = stage.GetPrimAtPath(path)
        assert prim.IsA(UsdGeom.Mesh), path
        matches = [other for other in stage.Traverse()
                   if str(other.GetPath()).startswith(prefix) and other.GetName() == prim.GetName()
                   and other.IsA(UsdGeom.Mesh)]
        assert len(matches) == 1, path
        disabled.append((prim, UsdGeom.XformCache()))
    assert disabled and len({str(prim.GetPath()) for prim, _ in disabled}) == len(disabled)
    return disabled


def main():
    release = read(SOURCE / "READY.json")
    previous = read(ROOT / "build/lida-14/READY.json")
    assert release["status"] == "ready" and release["baseRevision"] == previous["revision"]
    asset = SOURCE / "Lida-15-gallery.usdz"
    replacement_file = SOURCE / "replacement.json"
    mirror = SOURCE / "Lida-15-reflection.bin"
    checksums_file = SOURCE / "SHA256SUMS"
    assert sha(checksums_file) == release["checksumsSHA256"]
    sums = {}
    for line in checksums_file.read_text().splitlines():
        if line.strip():
            digest, name = line.split(maxsplit=1)
            item = Path(name.removeprefix("*"))
            assert not item.is_absolute() and ".." not in item.parts and sha(SOURCE / item) == digest
            sums[item.as_posix()] = digest
    assert release["artifact"] == asset.name and sums[asset.name] == release["sha256"]
    assert release["replacement"] == replacement_file.name and sums[replacement_file.name] == release["replacementSHA256"]
    assert release["reflection"] == mirror.name and sums[mirror.name] == release["reflectionSHA256"]

    base_file = BUNDLE / "LidaAtlas.usdz"
    court_file = BUNDLE / "Lida-14-court.usdz"
    assert sha(base_file) == previous["assetSHA256"] and sha(court_file) == previous["layerSHA256"]
    replacement = read(replacement_file)
    base = Usd.Stage.Open(str(base_file))
    court = Usd.Stage.Open(str(court_file))
    layer = Usd.Stage.Open(str(asset))
    layer_prim = layer.GetDefaultPrim()
    assert layer_prim and UsdGeom.GetStageUpAxis(layer) == "Y" and UsdGeom.GetStageMetersPerUnit(layer) == 1
    assert str(layer_prim.GetPath()) == replacement["root"]
    assert UsdGeom.XformCache().GetLocalToWorldTransform(layer_prim) == Gf.Matrix4d(1)
    disabled = check_replacements(base, court, replacement)
    old_reflection = reflection_triangles(BUNDLE / "CastleReflection.bin")
    new_reflection = reflection_triangles(mirror)
    cache = UsdGeom.XformCache()
    mesh_triangles = {
        str(obj.GetPath()): Counter(triangle_key(t) for t in triangles(obj, cache))
        for obj in Usd.PrimRange(layer_prim) if obj.IsA(UsdGeom.Mesh)
    }
    layer_triangles = Counter()
    for records in mesh_triangles.values():
        layer_triangles.update(records)
    changed_reflection = new_reflection - old_reflection
    retired_reflection = old_reflection - new_reflection
    new_layer_in_reflection = changed_reflection & layer_triangles
    assert new_layer_in_reflection and retired_reflection, "Reflection should include new surfaces and remove retired ones"
    disabled_triangles = Counter(triangle_key(t) for prim, cache in disabled for t in triangles(prim, cache))
    introduced_faces = (disabled_triangles & new_reflection) - layer_triangles
    assert not introduced_faces, f"{sum(introduced_faces.values())} replaced source triangles survive in reflection"
    missing_unchanged = (old_reflection - disabled_triangles) - new_reflection
    assert not missing_unchanged, f"{sum(missing_unchanged.values())} unrelated triangles are missing from reflection"

    gallery_file = DESIGN / "gallery-camera.json"
    gallery = read(gallery_file)
    assert gallery["id"] == "gallery_detail" and gallery["phase"] == "day"
    assert all(len(gallery[name]) == 3 and all(math.isfinite(value) for value in gallery[name])
               for name in ("eye", "target"))
    assert 10 <= gallery["horizontalFOVDegrees"] <= 110 and math.dist(gallery["eye"], gallery["target"]) > 1

    layer_resource = BUNDLE / asset.name
    reflection_resource = BUNDLE / mirror.name
    descriptor = BUNDLE / "Lida-15-castle.json"
    shutil.copyfile(asset, layer_resource)
    shutil.copyfile(mirror, reflection_resource)
    descriptor.write_text(json.dumps({
        "asset": asset.stem, "reflection": mirror.stem,
        "disableBasePrims": replacement["disableBasePrims"],
        "disableCourtyardPrims": replacement["disableCourtyardPrims"],
        "gallery": {key: gallery[key] for key in ("eye", "target", "horizontalFOVDegrees")},
    }, indent=2) + "\n")
    for file in (layer_resource, reflection_resource, descriptor):
        file.with_suffix(".sha256").write_text(sha(file) + "\n")
    (BUILD / "integration-check.json").write_text(json.dumps({
        "baseRevision": previous["revision"],
        "galleryLayerSHA256": sha(layer_resource), "replacementSourceSHA256": sums[replacement_file.name],
        "reflectionSHA256": sha(reflection_resource), "baselineReflectionSHA256": sha(BUNDLE / "CastleReflection.bin"),
        "castleContractSHA256": sha(descriptor), "galleryCameraSourceSHA256": sha(gallery_file),
        "galleryCamera": gallery,
        "stageMeshes": len(mesh_triangles), "disabledPrims": [str(prim.GetPath()) for prim, _ in disabled],
        "reflectionTriangles": {"baseline": sum(old_reflection.values()), "final": sum(new_reflection.values()),
                                "addedLayerGeometry": sum(new_layer_in_reflection.values()),
                                "removed": sum(retired_reflection.values()),
                                "addedGeometryByMesh": {mesh: sum((records & changed_reflection).values())
                                                        for mesh, records in mesh_triangles.items()}},
    }, indent=2, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
