"""Stage the verified Blender park layers for the Park build."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/iteration-4/park-22"
RESOURCES = ROOT / "App/Resources"


def main():
    manifest = json.loads((SOURCE / "manifest.json").read_text())
    verified = {}
    resources = {"day": "Mir-park.usdz", "night": "Mir-park-night.usdz", "base": "Mir-park-base.usdz"}
    for layer, name in resources.items():
        info = manifest[layer]
        data = (SOURCE / info["file"]).read_bytes()
        checksum = hashlib.sha256(data).hexdigest()
        if (checksum, len(data)) != (info["sha256"], info["bytes"]):
            raise ValueError(f"{name} differs from the Blender manifest")
        verified[name] = (data, checksum)
    for name, (data, checksum) in verified.items():
        resource = RESOURCES / name
        resource.write_bytes(data)
        resource.with_suffix(".sha256").write_text(checksum + "\n")
        print(checksum, len(data), name)


if __name__ == "__main__":
    main()
