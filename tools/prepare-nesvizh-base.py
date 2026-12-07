#!/usr/bin/env python3
"""Bundle the checked Nesvizh 10 export and bind the preserved walk to its hash."""
import argparse
import hashlib
import json
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "App/Resources"


def read(path):
    return json.loads(path.read_text())


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_resource(name, value):
    destination = RESOURCES / name
    destination.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n")
    destination.with_suffix(".sha256").write_text(digest(destination) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("audit", type=Path, help="Route surface verification against the new USDZ")
    args = parser.parse_args()
    source = args.export
    scene = source / "Nesvizh.usdz"
    lights = source / "NesvizhLights.usdz"
    verification = read(source / "verification.json")
    assert verification["openShellEdges"] == 0 and verification["pairedShellEdges"] > 0
    assert max(verification["roofErrorsM"].values()) < 0.025
    release = verification["packages"]
    scene_hash = digest(scene)
    lights_hash = digest(lights)
    assert scene_hash == release[scene.name]["sha256"], "Scene hash differs from the export manifest"
    assert lights_hash == release[lights.name]["sha256"], "Lights hash differs from the export manifest"
    assert scene_hash != digest(RESOURCES / "Nesvizh.07.usdz"), "New scene required"

    walk_source = RESOURCES / "nesvizh.walk.08.json"
    walk = read(walk_source)
    audit = read(args.audit)
    assert audit["sceneSHA256"] == scene_hash and audit["routeSHA256"] == digest(walk_source)
    assert len(audit["plans"]) == len(walk["plans"]) == 3
    assert all(
        not (plan["missingGround"] or plan["belowSurface"] or plan["obstacleIntersections"])
        for plan in audit["plans"]
    ), "The preserved route must clear the new scene"

    footprint = read(source / "footprint.json")
    camera = read(source / "camera.json")
    outline = footprint["outerXZ"]
    low, high = footprint["fitHeightRangeM"]
    assert len(outline) >= 12 and outline[0] == outline[-1] and low < high
    assert footprint["axes"] == "RealityKit X east, Y up, Z south; metres"
    assert len(footprint["cardMarginM"]) == 37 and min(footprint["cardMarginM"].values()) > 0
    assert set(footprint["crossedBuildingWays"]).issubset(footprint["omittedBuildingWays"])
    assert footprint["minWalkMarginM"] > 0
    anchors = read(RESOURCES / "Nesvizh.anchors.json")
    upper = [[x, high, z] for x, z in outline]
    lower = [[x, low, z] for x, z in outline]
    boundary = {
        "sceneSHA256": scene_hash,
        "originWGS84": anchors["originWGS84"],
        "footprintSHA256": digest(source / "footprint.json"),
        "cameraTarget": camera["targetUSD"],
        "horizontalFOVDegrees": camera["horizontalFOV"],
        "pitchDegrees": camera["pitch"],
        "rim": upper,
        "underside": lower,
    }

    for input_file, name, sha in [(scene, "Nesvizh.10.usdz", scene_hash), (lights, "NesvizhLights.10.usdz", lights_hash)]:
        destination = RESOURCES / name
        shutil.copyfile(input_file, destination)
        destination.with_suffix(".sha256").write_text(sha + "\n")
    write_resource("Nesvizh.10.boundary.json", boundary)
    write_resource("nesvizh.walk.10.json", {**walk, "sceneSHA256": scene_hash})
    print("Scene", scene_hash)
    print("Light layer", lights_hash)
    print("Outer contour", len(outline), "vertices at each height")
    print("Walk", digest(RESOURCES / "nesvizh.walk.10.json"))


if __name__ == "__main__":
    main()
