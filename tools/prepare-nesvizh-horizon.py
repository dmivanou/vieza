#!/usr/bin/env python3
"""Validate the external landscape against the released city outline and stage it for 38."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "App/Resources"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    manifest_bytes = (args.export / "manifest.json").read_bytes()
    metrics_bytes = (args.export / "verification.json").read_bytes()
    manifest, metrics = json.loads(manifest_bytes), json.loads(metrics_bytes)
    layout = json.loads((args.export / "layout.json").read_bytes())
    boundary = json.loads((RESOURCES / "Nesvizh.10.boundary.json").read_bytes())
    geometry = args.export / "Nesvizh-horizon.usdz"
    data = geometry.read_bytes()
    sha = hashlib.sha256(data).hexdigest()
    require(sha == manifest["sha256"] and len(data) == manifest["bytes"], "Landscape hash or size differs from Blender")
    require(manifest["originWGS84"] == boundary["originWGS84"], "Landscape and local city origins differ")
    require(metrics["upAxis"] == "Y" and metrics["metresPerUnit"] == 1, "Unexpected landscape scale or axes")
    ring = {(round(x, 3), round(-z, 3)) for x, _, z in boundary["rim"]}
    source = {(round(x, 3), round(y, 3)) for x, y in layout["sourceOutline"]["coordinates"][0]}
    require(ring == source, "Landscape was clipped to another version of the city outline")
    clearance = metrics["clearanceFromBaseMetres"]
    overlap = metrics["interiorOverlapSquareMetres"]
    require(set(clearance) == set(overlap) == set(manifest["triangles"])
            and min(clearance.values()) > 0 and max(overlap.values()) == 0,
            "Landscape overlaps the protected city footprint")
    with ZipFile(geometry) as archive:
        require(archive.testzip() is None and any(n.endswith((".usda", ".usdc")) for n in archive.namelist()),
                "Invalid landscape USDZ")

    with tempfile.TemporaryDirectory(dir=RESOURCES.parent) as temporary:
        usd = Path(temporary) / geometry.name
        checksum = usd.with_suffix(".sha256")
        usd.write_bytes(data)
        checksum.write_text(sha + "\n")
        os.replace(checksum, RESOURCES / checksum.name)
        os.replace(usd, RESOURCES / usd.name)
    args.evidence.mkdir(parents=True, exist_ok=True)
    (args.evidence / "blender-manifest.json").write_bytes(manifest_bytes)
    (args.evidence / "geometry-verification.json").write_bytes(metrics_bytes)
    print(sha, geometry.name)


if __name__ == "__main__":
    main()
