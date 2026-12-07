"""Stage the reviewed pond mesh and its registered maps for build 23."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/iteration-4/water-23"
RESOURCES = ROOT / "App/Resources"


def main():
    manifest = json.loads((SOURCE / "manifest.json").read_text())
    names = ("Mir-pond.usdz", "pond-color.png", "pond-zones.png", "pond-roughness.png")
    staged = {}
    for name in names:
        data = (SOURCE / name).read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        expected = manifest[name]
        if (digest, len(data)) != (expected["sha256"], expected["bytes"]):
            raise ValueError(f"{name} differs from the reviewed Blender package")
        target = RESOURCES / name if name == "Mir-pond.usdz" else RESOURCES / "Mir-pond-maps" / name
        staged[target] = data
    staged[RESOURCES / "Mir-pond-geometry.json"] = (SOURCE / "geometry.json").read_bytes()
    for target, data in staged.items():
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    (RESOURCES / "Mir-pond.sha256").write_text(manifest["Mir-pond.usdz"]["sha256"] + "\n")


if __name__ == "__main__":
    main()
