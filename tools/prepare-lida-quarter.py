"""Stage the published Lida quarter and verified design catalogue for build 49."""
import argparse
import hashlib
import json
import math
import shutil
from pathlib import Path
from urllib.parse import urlsplit

from pxr import Usd, UsdGeom


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "blender/lida-12"
DESIGN = ROOT / "design/lida-12"
RESOURCES = ROOT / "App/Resources"
OUTPUT = ROOT / "build/lida-12"

CATEGORIES = {
    "coffee_shop": "cafe", "fast_food_cafe": "cafe", "grill_bar": "restaurant", "museum": "attraction",
    "surface_parking": "parking", "street_side_parking": "parking",
}
ACCURACY = {
    "poi_node": "Точка места на карте.",
    "building_center": "Точка внутри контура здания.",
    "building_interior": "Точка внутри контура здания.",
    "inside_parking_polygon": "Точка внутри площадки парковки.",
}
ENTRANCES = {
    "mapped_main_node_and_photo": "Вход по карте и фотографии",
    "photo_side_approximate_facade_midpoint": "Примерное положение входа по фотографии",
}
REFERENCE_TITLES = {
    "openstreetmap.org": "OpenStreetMap", "yandex.by": "Яндекс Карты", "yandex.com": "Яндекс Карты",
    "spadchyna.info": "Спадчына", "citymix.by": "CityMix", "photos.app.goo.gl": "Google Фото",
    "avatars.mds.yandex.net": "Фото из Яндекс Карт",
}
# Eyes from the Blender review views. The app targets the verified map point.
FACADE_EYES = {
    "hygge": [-62, 6.7, 35], "big_smak": [-62, 6.7, 35],
    "tavlai": [-79, 7.8, 80], "grill1323": [-72, 6, 87],
    "parking_south": [-112, 39, 86],
}


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_text())


def publish_json(path, data):
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    temp.replace(path)


def reference(url):
    bits = urlsplit(url)
    assert bits.scheme == "https" and bits.hostname and not bits.username
    domain = bits.hostname.removeprefix("www.")
    return {"title": REFERENCE_TITLES.get(domain, domain), "url": url}


def expected_xz(point):
    latitude = math.radians(53.8872)
    w = math.sqrt(1 - .00669437999 * math.sin(latitude) ** 2)
    return (
        math.radians(point["lon"] - 25.30296) * 6378137 * math.cos(latitude) / w,
        -math.radians(point["lat"] - 53.8872) * 6378137 * (1 - .00669437999) / w**3,
    )


def catalogue_place(point, world):
    category = CATEGORIES[point["type"]]
    accuracy = ACCURACY[point["positionStatus"]]
    sources = list(point["sources"])
    entrance = None
    pedestrian = point.get("pedestrianEntrance")
    if pedestrian and pedestrian["status"] in ENTRANCES:
        entrance = {
            "title": ENTRANCES[pedestrian["status"]],
            "coordinate": {key: pedestrian[key] for key in ("lat", "lon")},
        }
        sources.append(pedestrian["source"])
    if category == "parking" and not point.get("vehicleEntrance"):
        accuracy += " " + point["vehicleEntranceStatus"]
    elif category in {"cafe", "restaurant"} and entrance is None:
        accuracy += " Вход не подтверждён."
    assert sources and len(world) == 3 and all(math.isfinite(value) for value in world)
    x, z = expected_xz(point)
    assert math.hypot(world[0] - x, world[2] - z) < 0.05, point["id"]
    return {
        "id": point["id"], "title": point["name"], "address": point.get("address"),
        "category": category, "coordinate": {key: point[key] for key in ("lat", "lon")},
        "accuracy": accuracy, "entrance": entrance, "world": world,
        "facadeEye": FACADE_EYES.get(point["id"]),
        "references": [reference(url) for url in dict.fromkeys(sources)],
    }


def check_geometry(archive, base, replacements):
    quarter = Usd.Stage.Open(str(archive))
    assert quarter and str(quarter.GetDefaultPrim().GetPath()) == "/LidaQuarter12"
    assert UsdGeom.GetStageUpAxis(quarter) == "Y"
    assert UsdGeom.GetStageMetersPerUnit(quarter) == 1
    retained = quarter.GetPrimAtPath("/LidaQuarter12/Retained")
    assert retained
    retained_meshes = sorted(prim.GetName() for prim in Usd.PrimRange(retained) if prim.IsA(UsdGeom.Mesh))
    assert retained_meshes and len(set(retained_meshes)) == len(retained_meshes)
    base_stage = Usd.Stage.Open(str(base))
    assert replacements and len(set(replacements)) == len(replacements)
    for path in replacements:
        assert path.startswith("/Lida/Geometry/") and base_stage.GetPrimAtPath(path).IsA(UsdGeom.Mesh), path
    cache = UsdGeom.BBoxCache(Usd.TimeCode.Default(), [UsdGeom.Tokens.default_])
    facades = []
    for name in ("Tavlai7", "Grill1323", "Commercial5", "Hygge3"):
        prim = quarter.GetPrimAtPath(f"/LidaQuarter12/{name}")
        assert prim
        box = cache.ComputeWorldBound(prim).ComputeAlignedRange()
        assert not box.IsEmpty()
        facades.append({"minimum": list(box.GetMin()), "maximum": list(box.GetMax())})
    return retained_meshes, facades


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    release = read(args.source / "READY.json")
    assert release["status"] == "ready" and release["artifact"] == "Lida-12-quarter.usdz"
    archive = args.source / release["artifact"]
    assert sha(archive) == release["sha256"]
    sums = args.source / "SHA256SUMS"
    assert sha(sums) == release["checksumsSHA256"]
    checksums = {}
    for line in sums.read_text().splitlines():
        if line.strip():
            digest, name = line.split(maxsplit=1)
            name = name.removeprefix("*")
            item = Path(name)
            assert not item.is_absolute() and ".." not in item.parts and sha(args.source / item) == digest, name
            checksums[name] = digest
    assert checksums[archive.name] == release["sha256"] and "coordinates.json" in checksums
    contract = read(args.source / "coordinates.json")
    base = RESOURCES / "LidaAtlas.usdz"
    previous = read(ROOT / "build/lida-11/READY.json")
    assert release["baseRevision"] == previous["revision"] and release["base11SHA256"] == previous["westSHA256"]
    assert sha(base) == previous["assetSHA256"] == release["base08SHA256"]
    replacements = contract["disableBasePrims"]
    retained_meshes, facades = check_geometry(archive, base, replacements)

    places_path = DESIGN / "places.json"
    places_data = places_path.read_bytes()
    publication = json.loads(places_data)
    assert publication["crs"] == "WGS84" and publication["status"] == "verified_sources"
    places = publication["points"]
    assert {"hygge", "big_smak", "grill1323", "tavlai", "parking_south", "parking_west"} <= {p["id"] for p in places}
    assert all(p["existenceStatus"] in {"mapped_and_recent_public_listing",
                                        "mapped_current_and_visually_corroborated"} for p in places)
    anchors = {anchor["id"]: anchor for anchor in contract["places"]}
    entries = []
    for point in places:
        anchor = anchors[point["id"]]
        assert point["positionStatus"] == anchor["sourcePositionStatus"], point["id"]
        entrance = point.get("pedestrianEntrance")
        if entrance:
            door, = contract["entrances"][point["id"]]
            x, z = expected_xz(entrance)
            assert door["status"] == entrance["status"] and door["source"] == entrance["source"]
            assert math.hypot(door["xyz"][0] - x, door["xyz"][2] - z) < 0.05
        entries.append(catalogue_place(point, anchor["xyz"]))
    assert len({entry["id"] for entry in entries}) == len(entries)
    catalogue = RESOURCES / "Lida-12-catalogue.json"
    publish_json(catalogue, {
        "camera": contract["camera"], "disableBasePrims": replacements,
        "retainedMeshes": retained_meshes, "facadeBounds": facades, "places": entries,
    })
    model = RESOURCES / archive.name
    shutil.copyfile(archive, model)
    for path in (model, catalogue):
        path.with_suffix(".sha256").write_text(sha(path) + "\n")
    args.output.mkdir(parents=True, exist_ok=True)
    publish_json(args.output / "integration-check.json", {
        "quarterSHA256": sha(model),
        "coordinatesSHA256": checksums["coordinates.json"],
        "placesSourceSHA256": hashlib.sha256(places_data).hexdigest(),
        "catalogueSHA256": sha(catalogue),
        "camera": contract["camera"],
        "disableBasePrims": replacements,
        "facadeBounds": facades,
        "places": [{"id": item["id"], "coordinate": item["coordinate"], "world": item["world"]}
                   for item in entries],
    })


if __name__ == "__main__":
    main()
