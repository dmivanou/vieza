#!/usr/bin/env python3
"""Bundle the published Nesvizh 11 overlay beside its verified Nesvizh 10 base."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "App/Resources"
YARDS = "NesvizhYards.usdz"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("evidence", type=Path)
    parser.add_argument("--build", type=int, choices=[35, 36], default=35)
    args = parser.parse_args()

    release_bytes = (args.export / "release.json").read_bytes()
    release = json.loads(release_bytes)
    base = sha((RESOURCES / "Nesvizh.10.usdz").read_bytes())
    require(base == (RESOURCES / "Nesvizh.10.sha256").read_text().strip() == release["baseSHA256"],
            "The overlay was authored against a different base")

    overlay = args.export / YARDS
    yards = overlay.read_bytes()
    camera = (args.export / "camera.json").read_bytes()
    if args.build == 36:
        previous = RESOURCES / YARDS
        require(not previous.is_file() or sha(previous.read_bytes()) != sha(yards),
                "Build 36 requires the revised parking export")
    for name, data in [(YARDS, yards), ("camera.json", camera)]:
        expected = release["files"][name]
        require(sha(data) == expected["sha256"] and len(data) == expected["bytes"], f"Release hash or size mismatch: {name}")
    with ZipFile(overlay) as archive:
        require(any(name.endswith((".usda", ".usdc", ".usd")) for name in archive.namelist()),
                "The overlay does not contain a USD layer")
        require(archive.testzip() is None, "Corrupt overlay USDZ")

    with tempfile.TemporaryDirectory(dir=RESOURCES.parent) as temporary:
        resource_name = "NesvizhYardsParking.usdz" if args.build == 36 else YARDS
        staged = Path(temporary) / resource_name
        sidecar = staged.with_suffix(".sha256")
        staged.write_bytes(yards)
        sidecar.write_text(sha(yards) + "\n")
        os.replace(sidecar, RESOURCES / sidecar.name)
        os.replace(staged, RESOURCES / staged.name)

    args.evidence.mkdir(parents=True, exist_ok=True)
    (args.evidence / "blender-release.json").write_bytes(release_bytes)
    (args.evidence / "blender-camera.json").write_bytes(camera)
    print(sha(yards), resource_name)


if __name__ == "__main__":
    main()
