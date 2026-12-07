"""Stage the Blender context layer for the Horizon build."""
import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = root / "blender/iteration-4/horizon-24"
target = root / "App/Resources/Mir-horizon.usdz"
manifest = json.loads((source / "manifest.json").read_text())
data = (source / target.name).read_bytes()
checksum = hashlib.sha256(data).hexdigest()
if (checksum, len(data)) != (manifest["sha256"], manifest["bytes"]):
    raise ValueError("Mir-horizon.usdz differs from the reviewed Blender file")
target.write_bytes(data)
target.with_suffix(".sha256").write_text(checksum + "\n")
