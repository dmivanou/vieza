"""Verify the published local Atlas 03 labels and stage the app data and camera references."""

import hashlib
import json
import math
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/atlas-03"
APP = ROOT / "App/Resources"
BUILD = ROOT / "build/atlas-03"
CITIES = {
    "minsk": "Минск", "brest": "Брест", "vitebsk": "Витебск", "gomel": "Гомель",
    "grodno": "Гродно", "mogilev": "Могилёв",
}
RIVERS = {
    "dnieper": "Днепр", "pripyat": "Припять", "daugava": "Западная Двина",
    "neman": "Неман", "berezina": "Березина", "sozh": "Сож",
}


def load(path):
    return json.loads(path.read_text())


def sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def main():
    publication = load(SOURCE / "READY.json")
    baseline = load(ROOT / "build/atlas-02/READY.json")
    assert publication["status"] == "ready" and publication["targetBuild"] == 60
    assert publication["baseRevision"] == baseline["revision"] == "59-atlas-miniatures-r2"
    assert not publication["geometryChanged"]
    assert publication["baseAtlasSHA256"] == baseline["atlasSHA256"] == sha(APP / "Belarus-01.usdz")
    sums = SOURCE / publication["checksums"]
    assert sha(sums) == publication["checksumsSHA256"]
    for key, expected in publication["files"].items():
        assert Path(key).name == key and sha(SOURCE / key) == expected
    geography = load(SOURCE / publication["geography"])
    assert geography["version"] == 1 and geography["baseAtlasSHA256"] == baseline["atlasSHA256"]
    assert sha(SOURCE / publication["geography"]) == publication["sha256"]
    for key, names in [("cities", CITIES), ("rivers", RIVERS)]:
        features = geography[key]
        assert len(features) == len(names) and {f["id"]: f["name"] for f in features} == names
        for feature in features:
            east = 6371.0088 * math.cos(math.radians(53.5)) * math.radians(feature["longitude"] - 28)
            south = 6371.0088 * math.radians(53.5 - feature["latitude"])
            assert math.dist((east, south), feature["xyz"][::2]) < 0.03, feature["id"]
            points = feature.get("segments", [])
            if key == "rivers":
                assert points and all(len(line) >= 3 for line in points)
                assert any(math.dist(feature["xyz"], point) < 0.001 for line in points for point in line)
            for point in [feature["xyz"], *(p for line in points for p in line)]:
                assert len(point) == 3 and all(math.isfinite(axis) for axis in point)

    poses = load(SOURCE / publication["qaPoses"])
    assert poses["overviewZoomPercent"] == 100 and poses["riverZoomPercent"] == 246
    assert poses["azimuthsDegrees"] == [0, 90, 180, 270] and poses["pitchDegrees"] == 55
    assert poses["riverTargetsXYZ"] == {r["id"]: r["xyz"] for r in geography["rivers"]}
    resources = {}
    for field, stem in [("geography", "Atlas-03-geography"), ("qaPoses", "Atlas-03-qa-poses")]:
        name = publication[field]
        digest = publication["files"][name]
        shutil.copyfile(SOURCE / name, APP / (stem + ".json"))
        (APP / (stem + ".sha256")).write_text(digest + "\n")
        resources[stem + ".json"] = digest
    report = {
        "sourceSHA256": sha(SOURCE / "READY.json"),
        "baseRevision": baseline["revision"],
        "baseAtlasSHA256": baseline["atlasSHA256"],
        "resourcesSHA256": resources,
        "cityCount": len(CITIES),
        "riverCount": len(RIVERS),
        "riverSamples": {river["id"]: sum(map(len, river["segments"])) for river in geography["rivers"]},
        "poses": poses,
    }
    (BUILD / "integration-check.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
