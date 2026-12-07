#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="${LIDA_BUILD_DIR:-$root/build/lida-07}"
src="$root/blender/lida-07"
base="$root/Viewer/Lida06"
stage="$out/work/Resources"
mkdir -p "$stage" "$out/simulator"
if [[ ! -f "$src/READY.json" ]]; then
    echo "Waiting for blender/lida-07/READY.json" >&2
    exit 2
fi
usd_python="${LIDA_USD_PYTHON:-/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13}"
"$usd_python" "$here/prepare-scene.py" "$src" "$root/blender/lida-06" "$stage" "$out/asset-verification.json"
"$usd_python" "$base/prepare-reflection.py" "$stage/Lida-07.usdz" "$stage/CastleReflection.bin"
cp "$base/Water.metal.txt" "$stage/"
python3 "$here/stage-viewer.py" "$base" "$out/work/Sources"
ruby "$out/work/Sources/project.rb" "$out/work/LidaViewer.xcodeproj" "$stage"
xcodebuild -project "$out/work/LidaViewer.xcodeproj" -scheme LidaViewer -configuration Debug -derivedDataPath "$out/work/DerivedData" \
    -sdk iphonesimulator ARCHS="$(uname -m)" SYMROOT="$out/work/products" OBJROOT="$out/work/objects" \
    CLANG_MODULE_CACHE_PATH="$out/work/modules" PRODUCT_BUNDLE_IDENTIFIER=by.dima.vieza.lida07.viewer \
    INFOPLIST_KEY_CFBundleDisplayName='Лида 07' MARKETING_VERSION=0.7 CURRENT_PROJECT_VERSION=7 build
ditto "$out/work/products/Debug-iphonesimulator/LidaViewer.app" "$out/simulator/LidaViewer.app"
cmp "$src/Lida-07.usdz" "$out/simulator/LidaViewer.app/Lida-07.usdz"
