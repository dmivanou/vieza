"""Verify the authored Lida 13 layer and stage it with the confirmed footways."""
import hashlib
import json
import math
import shutil
from pathlib import Path

from pxr import Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "blender/lida-13"
DESIGN = ROOT / "design/lida-13/route.json"
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-13"
LEG_IDS = ("parking_to_gate", "gate_to_grill")


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_text())


def write(path, value):
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    temporary.replace(path)


def xz(point):
    return point[0], point[2]


def point_on_segment(point, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    length = dx * dx + dz * dz
    t = ((point[0] - a[0]) * dx + (point[1] - a[1]) * dz) / length if length else 0
    return min(1, max(0, t))


def distance_to_segment(point, a, b):
    t = point_on_segment(point, a, b)
    return math.dist(point, tuple(start + (end - start) * t for start, end in zip(a, b)))


def approved_edges(leg):
    for section in leg["sections"]:
        if not section["draw"]:
            continue
        points = [point["xzMeters"] for point in section["points"]]
        yield from zip(points, points[1:])


def split_leg(leg):
    points = leg["points"]
    breaks = leg.get("breaksAfter", [])
    assert sorted(set(breaks)) == breaks and all(0 <= cut < len(points) - 1 for cut in breaks)
    splits = [0, *(cut + 1 for cut in breaks), len(points)]
    return [points[a:b] for a, b in zip(splits, splits[1:]) if b - a >= 2]


def verify_leg(leg, verified):
    edges = list(approved_edges(verified))
    sections = split_leg(leg)
    assert sections, leg["id"]
    deviation = 0
    for section in sections:
        for start, end in zip(section, section[1:]):
            assert all(len(point) == 3 and all(math.isfinite(value) for value in point) for point in (start, end))
            steps = max(1, math.ceil(math.dist(xz(start), xz(end)) / 0.25))
            assert math.dist(xz(start), xz(end)) > 0.01
            for step in range(steps + 1):
                sampled = tuple(a + (b - a) * step / steps for a, b in zip(xz(start), xz(end)))
                deviation = max(deviation, min(distance_to_segment(sampled, a, b) for a, b in edges))
    assert deviation < 0.05, (leg["id"], deviation)
    return sections, deviation


def camera(eye, target, field):
    return {"eye": eye, "target": target, "horizontalFOVDegrees": field}


def main():
    release = read(ASSETS / "READY.json")
    previous = read(ROOT / "build/lida-12/READY.json")
    assert release["status"] == "ready" and release["baseRevision"] == previous["revision"]
    assert release["baseQuarterSHA256"] == previous["quarterSHA256"]
    archive = ASSETS / "Lida-13-path.usdz"
    sums = ASSETS / "SHA256SUMS"
    assert sha(archive) == release["sha256"] and sha(sums) == release["checksumsSHA256"]
    hashes = {}
    for line in sums.read_text().splitlines():
        if line.strip():
            digest, name = line.split(maxsplit=1)
            name = name.removeprefix("*")
            item = Path(name)
            assert not item.is_absolute() and ".." not in item.parts and sha(ASSETS / item) == digest
            hashes[name] = digest
    assert hashes[archive.name] == release["sha256"] and "route.json" in hashes
    surface = read(ASSETS / release["surfaceCheck"])
    assert surface["routeSHA256"] == release["designRouteSHA256"]
    asset = Usd.Stage.Open(str(archive))
    assert asset.GetDefaultPrim() and UsdGeom.GetStageUpAxis(asset) == "Y" and UsdGeom.GetStageMetersPerUnit(asset) == 1
    assert any(prim.IsA(UsdGeom.Mesh) for prim in asset.Traverse())
    assert sha(BUNDLE / "Lida-12-quarter.usdz") == previous["quarterSHA256"]
    assert sha(BUNDLE / "Lida-12-catalogue.json") == previous["catalogueSHA256"]

    design_data = DESIGN.read_bytes()
    design = json.loads(design_data)
    assert design["crs"] == "WGS84" and design["order"] == ["parking_south", "west_gate", "grill1323"]
    assert design["parking"]["pedestrianExit"] is None and not design["parking"]["drawLinkFromFocus"]
    assert design["gate"]["focus"]["osmNode"] == 3900296032 and not design["grill"]["drawLinkToDoor"]
    authored = read(ASSETS / "route.json")
    assert authored["designRouteSHA256"] == release["designRouteSHA256"] == hashlib.sha256(design_data).hexdigest()
    assert tuple(leg["id"] for leg in authored["legs"]) == LEG_IDS
    for leg in authored["legs"]:
        verified = design["legs"][leg["id"]]
        assert leg["osmWays"] == [part["osmWay"] for part in verified["sections"] if part["draw"]]
    first, second = [verify_leg(leg, design["legs"][leg["id"]]) for leg in authored["legs"]]
    service_gap, = [part for part in design["legs"]["parking_to_gate"]["sections"] if not part["draw"]]
    assert len(first[0]) == 2 and len(second[0]) == 1
    assert math.dist(xz(first[0][0][-1]), service_gap["points"][0]["xzMeters"]) < 0.3
    assert math.dist(xz(first[0][1][0]), service_gap["points"][-1]["xzMeters"]) < 0.3
    parking, parking_begin = design["parking"]["focus"], design["parking"]["lineStarts"]
    gate, grill_end = design["gate"]["focus"], design["grill"]["lineEnds"]
    assert math.dist(xz(first[0][0][0]), parking_begin["xzMeters"]) < 0.6
    assert math.dist(xz(second[0][-1][-1]), grill_end["xzMeters"]) < 0.6
    assert math.dist(xz(first[0][-1][-1]), gate["xzMeters"]) < 2.3
    assert math.dist(first[0][-1][-1], second[0][0][0]) < 0.1
    assert math.dist(parking["xzMeters"], xz(first[0][0][0])) > 15
    assert math.dist(design["grill"]["door"]["xzMeters"], xz(second[0][-1][-1])) > 3
    fork = next(section["startIndex"] for section in authored["legs"][1]["sections"]
                if section["osmWay"] == 369504686)
    assert second[0][0][:fork + 1] == first[0][-1][::-1]
    spans = first[0] + [second[0][0][fork:]]
    quarter = read(BUNDLE / "Lida-12-catalogue.json")
    grill = next(place["world"] for place in quarter["places"] if place["id"] == "grill1323")
    opening = read(BUNDLE / "Lida-11-layout.json")["openingFacade"]
    portal = [sum(point[axis] for point in opening) / len(opening) for axis in range(3)]
    assert math.dist(xz(portal), gate["xzMeters"]) < 2.3
    spots = [
        {"id": "parking", "position": authored["stops"]["parking_south"],
         "camera": camera([-102.52, 52.71, 84.42], [-73, 0, 111], 63),
         "note": "Начало линии на тротуаре. Точный выход с парковки не подтверждён. У служебного проезда линия прерывается."},
        {"id": "gate", "position": portal, "camera": camera([-79, 11, 26], [-47, 3.8, 23], 53),
         "note": "Западный проём замка. К «1323» путь возвращается по тому же подъёму."},
        {"id": "grill", "position": grill, "camera": camera([-72, 6, 87], [-56, 1.3, 105], 62),
         "note": "Линия заканчивается на дорожке. Положение двери оценено по фото."},
    ]
    assert math.dist(xz(spots[0]["position"]), parking["xzMeters"]) < 0.05
    lift = authored["recommendedLineLiftM"]
    assert 0.035 <= lift <= 0.1
    assert all(surface["legs"][name]["maxSampledAboveLineM"] < lift for name in LEG_IDS)

    def lifted(sections):
        return [[[x, y + lift, z] for x, y, z in section] for section in sections]

    manifest = BUNDLE / "Lida-13-connections.json"
    write(manifest, {
        "overview": camera([-212, 101, 77], [-60, 3, 77], 51),
        "spots": spots, "segments": lifted(spans), "legs": [lifted(first[0]), lifted(second[0])],
        "guidance": "Линия показывает подтверждённые проходы. Выход с парковки и переход через служебный проезд не подтверждены.",
        "asset": archive.stem,
    })
    model = BUNDLE / archive.name
    shutil.copyfile(archive, model)
    for item in (model, manifest):
        item.with_suffix(".sha256").write_text(sha(item) + "\n")
    write(BUILD / "integration-check.json", {
        "designSHA256": hashlib.sha256(design_data).hexdigest(), "routeSHA256": hashes["route.json"],
        "assetSHA256": sha(model), "manifestSHA256": sha(manifest), "maxPlanarDeviationM": [first[1], second[1]],
        "surfaceCheckSHA256": hashes[release["surfaceCheck"]], "lineLiftM": lift,
        "start": first[0][0][0], "gate": first[0][-1][-1], "end": second[0][-1][-1],
        "parkingFocus": spots[0]["position"], "gateMarker": portal,
        "parkingUnverifiedGapM": math.dist(parking["xzMeters"], xz(first[0][0][0])),
        "serviceRoadUnverifiedGapM": math.dist(xz(first[0][0][-1]), xz(first[0][1][0])),
        "estimatedDoorGapM": math.dist(design["grill"]["door"]["xzMeters"], xz(second[0][-1][-1])),
    })


if __name__ == "__main__":
    main()
