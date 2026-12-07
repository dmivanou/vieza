#!/usr/bin/env python3
"""Verify and stage the additive Mir 37 Blender assets without replacing the city base."""

import argparse
import hashlib
import json
import os
import tempfile
from pathlib import Path
from zipfile import ZipFile


RESOURCES = Path(__file__).resolve().parents[1] / "App/Resources"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    release = (args.export / "release.json").read_bytes()
    manifest = json.loads(release)
    if manifest["originWGS84"] != [53.451083, 26.472722]:
        raise SystemExit("Blender origin differs from Mir")
    for name, expected in manifest["baseFiles"].items():
        if digest((RESOURCES / name).read_bytes()) != expected:
            raise SystemExit(f"Blender used a different Mir base resource: {name}")

    def checked(name):
        data = (args.export / name).read_bytes()
        details = manifest["files"][name]
        if len(data) != details["bytes"] or digest(data) != details["sha256"]:
            raise SystemExit(f"Blender release hash or size mismatch: {name}")
        if name.endswith(".usdz"):
            with ZipFile(args.export / name) as archive:
                if archive.testzip() is not None or not any(
                    path.endswith((".usda", ".usdc", ".usd")) for path in archive.namelist()
                ):
                    raise SystemExit(f"Invalid USDZ: {name}")
        return data

    camera = checked("camera.json")
    reviewed_assets = {name: checked(name) for name in ("Mir-square-37-night.usdz", "Mir-square-37.usdz")}
    with tempfile.TemporaryDirectory(dir=RESOURCES.parent) as temporary:
        for name, data in reviewed_assets.items():
            path = Path(temporary) / name
            checksum = path.with_suffix(".sha256")
            path.write_bytes(data)
            checksum.write_text(digest(data) + "\n")
            os.replace(checksum, RESOURCES / checksum.name)
            os.replace(path, RESOURCES / name)
            print(digest(data), name)

    args.evidence.mkdir(parents=True, exist_ok=True)
    (args.evidence / "blender-release.json").write_bytes(release)
    (args.evidence / "blender-camera.json").write_bytes(camera)


if __name__ == "__main__":
    main()
