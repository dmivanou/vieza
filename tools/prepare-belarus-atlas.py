"""Validate a published Blender atlas and stage its offline iOS resources."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import shutil

from pxr import Gf, Usd, UsdGeom, UsdShade

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-01"
BUILD = ROOT / "build/atlas-01"
BUNDLE = ROOT / "App/Resources"
COORDINATES = {
    "mir": (53.451083, 26.472722),
    "nesvizh": (53.222778, 26.691389),
    "lida": (53.88720, 25.30296),
}


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--build", type=Path, default=BUILD)
    options = parser.parse_args()
    source_dir = options.source
    build_dir = options.build
    publication = read(source_dir / "READY.json")
    assert publication["status"] == "ready" and publication["targetBuild"] == 58
    resource = source_dir / publication["artifact"]
    anchors_file = source_dir / publication["anchors"]
    # The publisher's manifest and checksum file are verified independently of the app sidecars.
    sums = source_dir / publication.get("checksums", "SHA256SUMS")
    assert sha(sums) == publication["checksumsSHA256"]
    verified = {}
    for line in sums.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        path = Path(name.removeprefix("*"))
        assert not path.is_absolute() and ".." not in path.parts
        assert sha(source_dir / path) == digest, path
        verified[path.as_posix()] = digest
    assert verified[resource.name] == publication["sha256"]
    assert verified[anchors_file.name] == publication["anchorsSHA256"]
    assert resource.stat().st_size == publication["bytes"]

    contract = read(anchors_file)
    assert contract["asset"] == "Belarus-01.usdz" and contract["root"] == "Belarus"
    assert contract["projection"] == {
        "name": "Equirectangular", "radiusKm": 6371.0088, "standardParallel": 53.5,
        "centralMeridian": 28, "latitudeOrigin": 53.5,
    }
    stage = Usd.Stage.Open(str(resource))
    root = stage.GetDefaultPrim()
    transforms = UsdGeom.XformCache()
    assert str(root.GetPath()) == "/Belarus"
    assert transforms.GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    assert UsdGeom.GetStageUpAxis(stage) == "Y" and UsdGeom.GetStageMetersPerUnit(stage) == 1
    assert set(stage.GetUsedLayers()) <= {stage.GetRootLayer(), stage.GetSessionLayer()}
    triangles = 0
    for prim in stage.Traverse():
        assert not prim.HasAuthoredReferences() and not prim.HasAuthoredPayloads(), prim.GetPath()
        if prim.IsA(UsdGeom.Mesh):
            face_counts = UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get()
            assert face_counts and all(count == 3 for count in face_counts)
            assert UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0]
            triangles += len(face_counts)
    assert triangles > 0

    minimum_x, minimum_z, maximum_x, maximum_z = contract["boundsXZ"]
    assert minimum_x < maximum_x and minimum_z < maximum_z
    assert contract["anchors"].keys() == COORDINATES.keys()
    anchors = {}
    for city, (latitude, longitude) in COORDINATES.items():
        anchor = contract["anchors"][city]
        assert abs(anchor["latitude"] - latitude) < 0.000001
        assert abs(anchor["longitude"] - longitude) < 0.000001
        prim = root.GetChild(anchor["name"])
        assert prim and prim.IsA(UsdGeom.Xform), city
        point = transforms.GetLocalToWorldTransform(prim).ExtractTranslation()
        projected_x = 6371.0088 * math.cos(math.radians(53.5)) * math.radians(longitude - 28)
        projected_z = -6371.0088 * math.radians(latitude - 53.5)
        offset = math.hypot(point[0] - projected_x, point[2] - projected_z)
        assert offset < 0.001 and math.dist(point, anchor["xyz"]) < 0.0001, city
        assert minimum_x < point[0] < maximum_x and minimum_z < point[2] < maximum_z
        anchors[city] = {**anchor, "wgs84DeviationMetres": round(offset * 1000, 3)}

    bundled = {}
    for source, name in ((resource, "Belarus-01.usdz"), (anchors_file, "Belarus-01-anchors.json")):
        shutil.copyfile(source, BUNDLE / name)
        digest = verified[source.name]
        (BUNDLE / name).with_suffix(".sha256").write_text(f"{digest}\n")
        bundled[name] = digest
    sources = source_dir / publication["sources"]
    attribution = "Belarus-01-sources.md"
    shutil.copyfile(sources, BUNDLE / attribution)
    bundled[attribution] = verified[sources.name]
    report = {
        "sourceReadySHA256": sha(source_dir / "READY.json"),
        "resourcesSHA256": bundled,
        "triangleCount": triangles,
        "boundsXZ": contract["boundsXZ"],
        "anchors": anchors,
        "mirNesvizhSeparationKm": round(math.dist(
            anchors["mir"]["xyz"][::2], anchors["nesvizh"]["xyz"][::2]), 3),
    }
    (build_dir / "integration-check.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
