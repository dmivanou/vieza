"""Stage the checked Blender centre layers and reviewed places for Vieža Center."""
import hashlib
import json
import math
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "App/Resources"
DESIGN = ROOT / "design/iteration-4/center-20/mir-center-food.json"
BLENDER = ROOT / "blender/iteration-4/center-20"


def read_json(path):
    return json.loads(path.read_text())


def scene_en(lat, lon):
    lat, lon, origin_lat, origin_lon = map(math.radians, (lat, lon, 53.451083, 26.472722))

    def ecef(a, b):
        e2 = 0.0066943799901413165
        radius = 6378137 / math.sqrt(1 - e2 * math.sin(a) ** 2)
        return radius * math.cos(a) * math.cos(b), radius * math.cos(a) * math.sin(b), radius * (1 - e2) * math.sin(a)

    x, y, z = [a - b for a, b in zip(ecef(lat, lon), ecef(origin_lat, origin_lon))]
    east = -math.sin(origin_lon) * x + math.cos(origin_lon) * y
    north = -math.sin(origin_lat) * (math.cos(origin_lon) * x + math.sin(origin_lon) * y) + math.cos(origin_lat) * z
    return east, north


def point_in_ring(point, ring):
    x, y = point
    return sum(
        (ay > y) != (by > y) and x < ax + (y - ay) * (bx - ax) / (by - ay)
        for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1])
    ) % 2 == 1


def catalogue(design):
    result = read_json(ROOT / "architecture/iteration-4/mir.review.json")
    result.update(revision=result["revision"] + 1, asOf=design["asOf"])
    sources = {source["url"]: source["id"] for source in result["sources"]}

    def source_ids(place):
        keys = []
        for i, reference in enumerate(place["sources"], start=1):
            url = reference["url"]
            key = sources.get(url)
            if key is None:
                key = f'src.center.{place["id"]}.{i}'
                domain = urlparse(url).hostname or ""
                osm = domain.endswith("openstreetmap.org")
                operator = domain in ("mirposadhotel.by", "www.mirposadhotel.by")
                sources[url] = key
                result["sources"].append({
                    "id": key, "url": url, "kind": "osm" if osm else "operator" if operator else "directory",
                    "asOf": design["osmPointSnapshot"].split(", ")[-1] if osm else design["asOf"],
                    "rights": ("ODbL-1.0 • " + design["osmLicense"]) if osm else
                    "Ссылка для сверки. Текст и изображения источника в пакет не включены.",
                    "attribution": design["osmAttribution"] + " · " + reference["label"] if osm else reference["label"],
                })
            keys.append(key)
        return keys

    for place in design["places"]:
        if place["mapAction"] != "add" or place["status"] != "operating_public_evidence":
            continue
        coords = {key: place["position"][key] for key in ("lat", "lon")}
        point = scene_en(**coords)
        rings = place["osmBuilding"]["coordinatesENU"]
        if not point_in_ring(point, rings[0]) or any(point_in_ring(point, ring) for ring in rings[1:]):
            raise ValueError(f'{place["id"]} lies outside its reviewed building footprint')
        keys = source_ids(place)
        geometry = "Точка OpenStreetMap внутри здания" if place["osmNode"] else "Метка в центре контура здания OpenStreetMap"
        result["pois"].append({
            "id": "poi.mir.center." + place["id"], "name": place["name"], "category": place["category"],
            "sourceId": keys[0], "position": coords, "evidenceIds": keys[1:],
            "geometry": "node" if place["osmNode"] else "outline_center", "confidence": "corroborated",
            "access": "unknown", "fee": "unknown", "wheelchair": "unknown",
            "openingHoursRaw": None, "route": None, "sceneAnchor": None,
            "facts": [
                {"key": "access", "state": "reported", "value": " · ".join((place["address"], geometry)),
                 "sourceIds": keys[:4], "checkedOn": design["asOf"], "reviewBy": None},
                {"key": "opening_hours", "state": "conflict", "value": None,
                 "sourceIds": keys[1:], "checkedOn": design["asOf"], "reviewBy": None},
            ],
        })
    return result


def center_fixtures(manifest):
    # Reproduce the published positions of the six wall lights from model.py's front frames.
    # The target is the corresponding wall wash, inside the same authored y-up coordinate frame.
    presets = {
        264436829: ("ragneda", 1.32, 1.42),
        264435588: ("likhtarik", .50, 2.34),
        551467663: ("posad", .50, 2.34),
    }
    fixtures = []
    for site in manifest["sites"].values():
        way = site["osmWay"]
        if way not in presets:
            continue
        key, depth, height = presets[way]
        base_e, base_n, base_y = site["originENU"]
        normal_e, normal_n = site["normalEN"]
        width = site["width"]
        spacing = width * .31 * .46 if way == 264436829 else min(min(width * .80, 13) * .32, 2.3)

        def at(x, depth, height):
            return [round(base_e - normal_n * x + normal_e * depth, 5),
                    round(base_y + height, 5),
                    round(-base_n - normal_e * x - normal_n * depth, 5)]

        for side in (-1, 1):
            offset = side * spacing
            fixtures.append({
                "id": f"center.{key}.{side}",
                "position": at(offset, depth + .04, height),
                "target": at(offset, depth - .45, max(.15, height - 1.55)),
                "colorSRGB": [1, .76, .49], "intensityLumens": 710,
                "radiusMetres": 8, "innerAngleDegrees": 31, "outerAngleDegrees": 67,
            })
    return {"lights": fixtures}


def encode(data):
    return (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode()


def main():
    manifest = read_json(BLENDER / "manifest.json")
    design = read_json(DESIGN)
    payloads = {
        "mir.center.json": encode(catalogue(design)),
        "Mir-center-lights.json": encode(center_fixtures(manifest)),
    }
    entries = {
        "Mir-center-day.usdz": manifest["day"],
        "Mir-center-night.usdz": manifest["night"],
    }
    for name, recorded in entries.items():
        data = (BLENDER / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != recorded["sha256"] or len(data) != recorded["bytes"]:
            raise ValueError(f"{name} does not match the Blender manifest")
        payloads[name] = data
    for name, data in payloads.items():
        path = RESOURCES / name
        path.write_bytes(data)
        digest = hashlib.sha256(data).hexdigest()
        path.with_suffix(".sha256").write_text(digest + "\n")
        print(digest, len(data), name)


if __name__ == "__main__":
    main()
