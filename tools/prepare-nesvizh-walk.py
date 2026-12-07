#!/usr/bin/env python3
"""Package the editorial route using the sampled pedestrian surface in the accepted scene."""
import argparse
import csv
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLEARANCE_METRES = 0.12


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def with_surface(plan, samples):
    points = plan["points"]
    step_indices = {}
    elevated = []
    for row in samples:
        edge = int(row["edge"])
        fraction = float(row["t"])
        start, end = points[edge:edge + 2]
        if fraction == 0:
            step_indices[edge] = len(elevated)
        if fraction == 1 and edge == len(points) - 2:
            step_indices[edge + 1] = len(elevated)
        elevated.append({
            axis: round(start[axis] + fraction * (end[axis] - start[axis]), 10)
            for axis in ("lat", "lon")
        })
        elevated[-1]["height"] = round(float(row["supportY"]) + CLEARANCE_METRES, 4)
    assert list(step_indices) == list(range(len(points))), "Missing a surveyed route vertex"
    return {
        "cafeID": plan.get("cafeID"),
        "wayIDs": plan["wayIDs"],
        "points": elevated,
        "steps": [
            {**step, "pointIndex": step_indices[step["pointIndex"]]}
            for step in plan["steps"]
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("route", type=Path)
    parser.add_argument("samples", type=Path)
    parser.add_argument("audit", type=Path)
    args = parser.parse_args()
    audit = json.loads(args.audit.read_text())
    assert sha256(args.route) == audit["routeSHA256"], "Survey used different route geometry"
    resources = ROOT / "App/Resources"
    assert sha256(resources / "Nesvizh.07.usdz") == audit["sceneSHA256"], "Survey used a different scene"
    route = json.loads(args.route.read_text())
    samples = {index: [] for index in range(len(route["plans"]))}
    with args.samples.open() as measurements:
        for row in csv.DictReader(measurements):
            samples[int(row["plan"])].append(row)
    assert len(samples) == len(audit["plans"])
    for index, report in enumerate(audit["plans"]):
        assert len(samples[index]) == report["samples"], (index, len(samples[index]), report["samples"])
        assert not report["missingGround"], (index, "Missing support", report["missingGround"])
        assert not report["lowObjects"], (index, "Low obstruction on the route", report["lowObjects"])
        for sample in samples[index]:
            if sample["waterY"]:
                assert float(sample["supportY"]) > float(sample["waterY"]) + 0.1, (index, "Water crossing", sample)
    package = {
        "sourceRouteSHA256": audit["routeSHA256"],
        "sceneSHA256": audit["sceneSHA256"],
        "bridges": [
            {
                "id": bridge["wayID"],
                "title": bridge["name"] + " мост",
                "start": dict(zip(("lat", "lon"), bridge["startWGS84"])),
                "end": dict(zip(("lat", "lon"), bridge["endWGS84"])),
            }
            for bridge in audit["bridges"]
        ],
        "plans": [
            with_surface(plan, samples[index])
            for index, plan in enumerate(route["plans"])
        ],
    }
    output = resources / "nesvizh.walk.08.json"
    output.write_text(json.dumps(package, ensure_ascii=False, separators=(",", ":")) + "\n")
    output.with_suffix(".sha256").write_text(sha256(output) + "\n")
    for report in audit["plans"]:
        print(report["plan"], report["cafeID"] or "основной", report["lengthM"], "м", report["samples"], "точек")


if __name__ == "__main__":
    main()
