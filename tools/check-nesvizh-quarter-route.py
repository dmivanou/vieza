"""Run the existing Blender walk probes against the combined base and yard USDZs."""

import argparse
import hashlib
from pathlib import Path
import sys


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("destination", type=Path)
parser.add_argument("--overlay", type=Path)
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])

root = Path(__file__).resolve().parents[1]
base = root / "App/Resources/Nesvizh.10.usdz"
overlay = args.overlay.resolve() if args.overlay else root / "App/Resources/NesvizhYards.usdz"
route = root / "App/Resources/nesvizh.walk.10.json"
anchors = root / "App/Resources/Nesvizh.anchors.json"
source = root / "blender/nesvizh-08/check.py"
destination = args.destination.resolve()
destination.mkdir(parents=True, exist_ok=True)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


script = source.read_text()
substitutions = {
    "scene=out.parent/'nesvizh-07/Nesvizh.usdz'": f"scene=Path({str(base)!r})",
    "5af684f9d41ce9f7d05cab06ba51e4d421defb148a1a1272aa7b4efca2155262": sha(base),
    "scene.parent/'anchors.json'": f"Path({str(anchors)!r})",
    "for prim in stage.Traverse():": (
        f"overlay_stage=Usd.Stage.Open({str(overlay)!r})\n"
        "from itertools import chain\n"
        "for prim in chain(stage.Traverse(), overlay_stage.Traverse()):"
    ),
    "routeSHA256=digest(args.route),": f"routeSHA256=digest(args.route),overlaySHA256={sha(overlay)!r},",
}
for original, replacement in substitutions.items():
    if script.count(original) != 1:
        raise RuntimeError(f"The original route probe changed: {original}")
    script = script.replace(original, replacement)

sys.argv = [str(source), "--", str(route), "bundle"]
exec(compile(script, str(source), "exec"), {"__file__": str(destination / source.name), "__name__": "__main__"})
