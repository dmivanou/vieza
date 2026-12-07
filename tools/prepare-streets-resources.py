"""Copy verified mobile street layers into the app package."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/iteration-4/streets-21"
RESOURCES = ROOT / "App/Resources"


def main():
    report = json.loads((SOURCE / "placements.json").read_text())
    verified = {}
    for phase in ("day", "night"):
        name = f"Mir-streets-{phase}"
        data = (SOURCE / f"{name}.usdz").read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        expected = report[phase]
        if digest != expected["sha256"] or len(data) != expected["bytes"]:
            raise ValueError(f"{name}.usdz differs from the Blender placement report")
        verified[name] = (data, digest)
    for name, (data, digest) in verified.items():
        (RESOURCES / f"{name}.usdz").write_bytes(data)
        (RESOURCES / f"{name}.sha256").write_text(digest + "\n")
        print(digest, len(data), f"{name}.usdz")


if __name__ == "__main__":
    main()
