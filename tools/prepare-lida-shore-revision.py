"""Verify the authored folded shore against the accepted water and stage its overlay."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import shutil

import numpy as np
from pxr import Gf, Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-19"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-19"


def read(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def triangles(prim):
    assert prim.IsA(UsdGeom.Mesh), prim.GetPath()
    mesh = UsdGeom.Mesh(prim)
    assert all(count == 3 for count in mesh.GetFaceVertexCountsAttr().Get()), prim.GetPath()
    transform = UsdGeom.XformCache().GetLocalToWorldTransform(prim)
    points = np.asarray([transform.Transform(Gf.Vec3d(p)) for p in mesh.GetPointsAttr().Get()])
    return points[np.asarray(mesh.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)]


def verify_join(water, damp, level, expected_segments):
    below, above = Counter(), Counter()
    for triangle in damp:
        on_plane = np.isclose(triangle[:, 1], level, rtol=0, atol=1e-6)
        if on_plane.sum() != 2:
            continue
        edge = tuple(sorted(tuple(p[[0, 2]]) for p in triangle[on_plane]))
        (below if triangle[~on_plane, 1][0] < level else above)[edge] += 1
    assert below == above and sum(below.values()) == expected_segments
    floor = water[:, :, [0, 2]]
    a = floor[:, 0]
    u, v = floor[:, 1] - a, floor[:, 2] - a
    det = u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]
    regular = abs(det) > 1e-8
    a, u, v, det = a[regular], u[regular], v[regular], det[regular]
    samples = []
    for edge in below:
        left, right = map(np.asarray, edge)
        for t in (.1, .5, .9):
            samples.append(left * (1 - t) + right * t)
    max_gap = 0.0
    for p in samples:
        d = p - a
        x = (d[:, 0] * v[:, 1] - d[:, 1] * v[:, 0]) / det
        y = (u[:, 0] * d[:, 1] - u[:, 1] * d[:, 0]) / det
        if ((x >= -1e-8) & (y >= -1e-8) & (x + y <= 1 + 1e-8)).any():
            continue
        edges = floor.reshape(-1, 2)
        directions = (np.roll(floor, -1, axis=1) - floor).reshape(-1, 2)
        length_squared = (directions * directions).sum(1)
        numerators = ((p - edges) * directions).sum(1)
        projection = np.clip(np.divide(numerators, length_squared, out=np.zeros_like(numerators),
                                       where=length_squared > 1e-12), 0, 1)
        gap = np.linalg.norm(p - (edges + directions * projection[:, None]), axis=1).min()
        max_gap = max(max_gap, float(gap))
    assert max_gap < 0.003, max_gap
    return {"shoreSegments": expected_segments, "waterContactProbes": len(samples),
            "maxDistanceOutsideWaterXZMetres": max_gap, "waterHeightMetres": level}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=BUILD / "shore-integration-check.json")
    args = parser.parse_args()
    baseline = read(ROOT / "build/lida-18/READY.json")
    release = read(SOURCE / "READY.json")
    assert release["status"] == "ready" and release["targetBuild"] == 56
    assert release["baseRevision"] == baseline["revision"] == "55-lida-church-square-r2"
    sums = SOURCE / release["checksums"]
    assert sha(sums) == release["checksumsSHA256"]
    verified = {}
    for line in sums.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        path = Path(name.removeprefix("*"))
        assert not path.is_absolute() and ".." not in path.parts and sha(SOURCE / path) == digest
        verified[path.as_posix()] = digest
    artifact = SOURCE / release["artifact"]
    replacement = SOURCE / release["replacement"]
    policy = read(replacement)
    coordinates = read(SOURCE / release["coordinates"])
    assert verified[artifact.name] == release["sha256"] and artifact.stat().st_size == release["bytes"]
    assert {replacement.name, release["coordinates"]} <= verified.keys()
    assert artifact.stem == policy["asset"]
    for field in ("root", "requiredMeshes", "disableBasePrims"):
        if field in release:
            assert policy[field] == release[field]

    base = BUNDLE / "LidaAtlas.usdz"
    assert sha(base) == coordinates["baseSHA256"] == baseline["assetSHA256"]
    base_stage = Usd.Stage.Open(str(base))
    stage = Usd.Stage.Open(str(artifact))
    root = stage.GetDefaultPrim()
    assert root.GetName() == policy["root"]
    assert UsdGeom.GetStageMetersPerUnit(stage) == coordinates["metersPerUnit"] == 1
    assert UsdGeom.GetStageUpAxis(stage) == coordinates["upAxis"] == "Y"
    assert UsdGeom.XformCache().GetLocalToWorldTransform(root) == Gf.Matrix4d(1)
    meshes = {prim.GetName(): prim for prim in Usd.PrimRange(root) if prim.IsA(UsdGeom.Mesh)}
    assert set(meshes) == set(policy["requiredMeshes"]) and "WaterSurface" not in meshes
    disabled = policy["disableBasePrims"]
    assert len(disabled) == len(set(disabled)) and coordinates["waterPrim"] not in disabled
    assert all(path.startswith("/Lida/Geometry/") and base_stage.GetPrimAtPath(path).IsA(UsdGeom.Mesh)
               for path in disabled)
    water = triangles(base_stage.GetPrimAtPath(coordinates["waterPrim"]))
    level = coordinates["waterHeightMeters"]
    assert np.max(abs(water[:, :, 1] - level)) < 1e-6
    assert abs(read(BUNDLE / "domains.json")["waterHeight"] - level) < 1e-6
    shore = verify_join(water, triangles(meshes["Shore19Damp"]), level, coordinates["bankSegments"])
    verification_path = SOURCE / release["verification"]
    assert verification_path.name in verified
    verification = read(verification_path)
    assert verification["sha256"] == release["sha256"] and verification["meshes"] == len(meshes)

    artefact = BUNDLE / artifact.name
    manifest = BUNDLE / "Lida-19-shore-layout.json"
    shutil.copyfile(artifact, artefact)
    shutil.copyfile(replacement, manifest)
    for file in (artefact, manifest):
        file.with_suffix(".sha256").write_text(sha(file) + "\n")
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({
        "baseRevision": baseline["revision"], "shoreSHA256": sha(artefact), "shoreContractSHA256": sha(manifest),
        "meshCount": len(meshes), "disabled": disabled, "shoreContact": shore,
        "referenceCameras": coordinates["referenceCameras"],
        "blenderVerification": verification,
    }, indent=2) + "\n")


if __name__ == "__main__":
    main()
