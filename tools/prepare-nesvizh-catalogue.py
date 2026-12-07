"""Build the checked Nesvizh 06 catalogue from the reviewed 05 package and OSM snapshot."""

import gzip
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "App/Resources"
CATEGORIES = {"attraction", "cafe", "restaurant", "parking", "shop", "toilet"}


def osm_geometry(path):
    with gzip.open(path, "rb") as stream:
        root = ET.parse(stream).getroot()
    nodes = {int(row.attrib["id"]): (float(row.attrib["lat"]), float(row.attrib["lon"])) for row in root.iter("node")}
    ways = {int(row.attrib["id"]): [nodes[int(ref.attrib["ref"])] for ref in row.findall("nd")
                                  if int(ref.attrib["ref"]) in nodes] for row in root.iter("way")}
    relations = {int(row.attrib["id"]): [point for member in row.findall("member")
                                       if member.attrib["type"] == "way" and member.attrib["role"] != "inner"
                                       for point in ways.get(int(member.attrib["ref"]), ())]
                 for row in root.iter("relation")}
    return {"node": nodes, "way": ways, "relation": relations}


def check_position(position, kind, number, geometry):
    lat, lon = position["lat"], position["lon"]
    assert 53.17 < lat < 53.27 and 26.62 < lon < 26.76, (kind, number, position)
    if kind == "node":
        nlat, nlon = geometry[kind][number]
        assert abs(lat - nlat) <= 0.000001 and abs(lon - nlon) <= 0.000001, (kind, number, position)
    else:
        latitudes, longitudes = zip(*geometry[kind][number])
        assert min(latitudes) - 1e-6 <= lat <= max(latitudes) + 1e-6, (kind, number, position)
        assert min(longitudes) - 1e-6 <= lon <= max(longitudes) + 1e-6, (kind, number, position)


def source(id_, url, date, osm):
    assert url.startswith("https://")
    return {
        "id": id_, "url": url, "kind": "osm" if osm else "directory", "asOf": date,
        "rights": "ODbL 1.0 https://opendatacommons.org/licenses/odbl/1-0/" if osm else
                  "Публичная страница для сверки фактов. Изображения и текст страницы не включены.",
        "attribution": "© OpenStreetMap contributors" if osm else "Источник подтверждения объекта",
    }


def main():
    base = json.loads((RESOURCES / "nesvizh.center.review.json").read_text())
    design = json.loads((ROOT / "design/nesvizh-06/places.json").read_text())
    geometry = osm_geometry(ROOT / design["coordinateSource"]["path"])
    day = design["asOf"]
    sources = {row["id"]: row for row in base["sources"]}
    pois = {row["id"]: row for row in base["pois"]}
    assert set(pois) == {row["id"] for row in design["baseline"]["catalogPOIIndex"]}
    assert set(row["id"] for row in base["stories"]) == set(design["baseline"]["alreadyMappedStoryIds"])
    reviewed = set()

    for place in base["pois"]:
        kind, number = place["id"].split(".")[-2:]
        check_position(place["position"], kind, int(number), geometry)

    for place in base["stories"] + base["pois"]:
        place["facts"] = [fact for fact in place["facts"]
                          if fact["key"] != "opening_hours" or fact["state"] == "verified"]
        if place["route"] and sources[place["route"]["sourceId"]]["kind"] not in ("operator", "field"):
            place["route"] = None
        if place.get("category") == "parking" and place.get("name") == "Платная":
            place["name"] = "Парковка"

    for row in design["places"]:
        id_ = row["id"]
        osm = row["osm"]
        osm_kind, osm_number = osm["type"], int(osm["id"])
        assert osm_kind in geometry
        assert id_ == f"poi.nesvizh.osm.{osm_kind}.{osm_number}" and id_ not in reviewed, id_
        reviewed.add(id_)
        assert row["category"] in CATEGORIES
        assert osm["url"] == f"https://www.openstreetmap.org/{osm_kind}/{osm_number}"
        check_position(row["position"], osm_kind, osm_number, geometry)
        existing = row["status"] == "existing_catalog_first_map"
        assert row["status"] in ("existing_catalog_first_map", "new_catalog_and_map")
        assert existing == (id_ in pois), id_
        osm_id = f"src.nesvizh.osm.{osm_kind}.{osm_number}"
        check_id = f"src.nesvizh.review.{osm_kind}.{osm_number}"
        sources[osm_id] = source(osm_id, osm["url"], "2026-11-20", osm=True)
        sources[check_id] = source(check_id, row["url"], day, osm=False)
        if not existing:
            pois[id_] = {"id": id_, "facts": [], "route": None}
        place = pois[id_]
        description = row.get("description")
        if address := row.get("address"):
            description = "\n\n".join(filter(None, (description, address)))
        place.update(name=row["name"], category=row["category"], position=row["position"],
                     text=description, sourceId=osm_id)
        place["facts"].append({
            "key": "identification", "state": "verified", "value": row["corroboration"],
            "sourceIds": [check_id], "checkedOn": day, "reviewBy": None,
        })
        if row.get("access") == "public":
            place["facts"].append({
                "key": "access", "state": "verified", "value": "Стоянка с публичным доступом",
                "sourceIds": [osm_id, check_id], "checkedOn": day, "reviewBy": None,
            })
        if row.get("access") == "unknown":
            place["facts"].append({
                "key": "access", "state": "unknown", "value": "Условия доступа к стоянке требуют уточнения",
                "sourceIds": [osm_id, check_id], "checkedOn": None, "reviewBy": None,
            })

    base.update(asOf=day, revision=base["revision"] + 1, sources=list(sources.values()), pois=list(pois.values()))
    data = (json.dumps(base, ensure_ascii=False, indent=2) + "\n").encode()
    (RESOURCES / "nesvizh.catalogue.06.json").write_bytes(data)
    (RESOURCES / "nesvizh.catalogue.06.sha256").write_text(hashlib.sha256(data).hexdigest() + "\n")
    for category in sorted(CATEGORIES):
        print(f"{category}: {sum(row['category'] == category for row in pois.values())}")
    print(f"Stories: {len(base['stories'])}; POIs: {len(pois)}; extra: {len(pois) - len(design['baseline']['catalogPOIIndex'])}")


if __name__ == "__main__":
    main()
