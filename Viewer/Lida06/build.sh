#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="${LIDA_BUILD_DIR:-$root/build/lida-06}"
src="$root/blender/lida-06"
stage="$out/work/Resources"
mkdir -p "$stage" "$out/simulator"

if [[ ! -f "$src/READY.json" ]]; then
  echo "Waiting for blender/lida-06/READY.json" >&2
  exit 2
fi
python3 - "$src" <<'PYVERIFY'
import hashlib
import json
import sys
from pathlib import Path
src = Path(sys.argv[1])
ready = json.loads((src / "READY.json").read_text())
assert ready["status"] == "ready"
for file, expected in (("Lida-06.usdz", ready["sha256"]), ("SHA256SUMS", ready["checksumsSHA256"])):
    assert hashlib.sha256((src / file).read_bytes()).hexdigest() == expected, file
PYVERIFY
(cd "$src" && shasum -a 256 -c SHA256SUMS)
cp "$src/Lida-06.usdz" "$src/coordinates.json" "$src/domains.json" "$stage/"
cp "$src/textures/"Lake{Color,Normal,Roughness,Exposure}.png "$stage/"
cp "$here/Water.metal.txt" "$stage/"
usd_python="${LIDA_USD_PYTHON:-/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13}"
"$usd_python" "$here/prepare-reflection.py" "$stage/Lida-06.usdz" "$stage/CastleReflection.bin"
ruby "$here/project.rb" "$out/work/LidaViewer.xcodeproj" "$stage"
xcodebuild -project "$out/work/LidaViewer.xcodeproj" -scheme LidaViewer -configuration Debug -derivedDataPath "$out/work/DerivedData" \
  -sdk iphonesimulator ARCHS="$(uname -m)" SYMROOT="$out/work/products" OBJROOT="$out/work/objects" CLANG_MODULE_CACHE_PATH="$out/work/modules" build
ditto "$out/work/products/Debug-iphonesimulator/LidaViewer.app" "$out/simulator/LidaViewer.app"
cmp "$src/Lida-06.usdz" "$out/simulator/LidaViewer.app/Lida-06.usdz"
