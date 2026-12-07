"""Собирает ревизию 2 из дворцового пакета и сверенных контуров центра Несвижа."""

import argparse
import gzip
import hashlib
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from jsonschema import ValidationError

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from verify import check_package, index, require

BASE = HERE.parent / "nesvizh-01" / "nesvizh.review.json"
BASE_SHA = "a22e8745daf57200217b5d9f74df6767256bc63b4500f06193136038e3eca1db"
OSM = HERE / "landmarks.osm"
OSM_SHA = "36c7e873422709cf0e4cb0f248a24e71bb6966deaba656ff1ea3a9fdab2609d3"
WAY_IDS = {128273247, 128273254, 275688503, 112500236}
OUTPUT = HERE / "nesvizh.center.review.json"
DAY = "2026-11-19"


def read_ways(path):
    if path.suffix == ".gz":
        with gzip.open(path, "rb") as stream:
            root = ET.parse(stream).getroot()
    else:
        root = ET.parse(path).getroot()
    ways = {int(w.attrib["id"]): w for w in root.findall("way") if int(w.attrib["id"]) in WAY_IDS}
    require(ways.keys() == WAY_IDS, f"Нет всех четырёх OSM-контуров в {path}")
    nodes = {n.attrib["id"]: (n.attrib["lat"], n.attrib["lon"]) for n in root.findall("node")}
    result = {}
    for way_id, way in ways.items():
        ring = [(node.attrib["ref"], *nodes[node.attrib["ref"]]) for node in way.findall("nd")]
        require(len(ring) >= 4 and ring[0] == ring[-1], f"Незамкнутый OSM way/{way_id}")
        result[way_id] = ring
    return result


def check_blender_controls(path, landmarks, ways):
    controls = json.loads(path.read_text())["points"]
    for item in landmarks:
        for way, name in zip(item["osmWays"], item["blenderObjects"], strict=True):
            control = controls[str(way)]
            require(name == f"POI · {control['name']}", f"Имя Blender для way/{way}")
            lat, lon = control["outlineWGS84"]
            require(any(node == control["outlineNode"] and (float(y), float(x)) == (lat, lon)
                        for node, y, x in ways[way]), f"Опорный узел Blender для way/{way}")


def centroid(ring):
    points = [(float(lat), float(lon)) for _, lat, lon in ring]
    lat0, lon0 = points[0]
    shifted = [(lat - lat0, lon - lon0) for lat, lon in points]
    area = latitude = longitude = 0.0
    for (y1, x1), (y2, x2) in zip(shifted, shifted[1:]):
        cross = x1 * y2 - x2 * y1
        area += cross
        latitude += (y1 + y2) * cross
        longitude += (x1 + x2) * cross
    require(area != 0, "У контура нет площади")
    return {"lat": round(lat0 + latitude / (3 * area), 7), "lon": round(lon0 + longitude / (3 * area), 7)}


def inside(position, ring):
    lat, lon = position["lat"], position["lon"]
    points = [(float(y), float(x)) for _, y, x in ring]
    crossings = 0
    for (y1, x1), (y2, x2) in zip(points, points[1:]):
        if (y1 > lat) != (y2 > lat) and lon < x1 + (lat - y1) * (x2 - x1) / (y2 - y1):
            crossings += 1
    return crossings % 2 == 1


def review_package(base, metadata, ways):
    landmarks = metadata["landmarks"]
    require(len(landmarks) == 3, "Ожидалось три новые истории")
    for key in ("storyId", "anchorId", "entity"):
        index(landmarks, key)
    listed_ways = [way for item in landmarks for way in item["osmWays"]]
    require(len(listed_ways) == 4 and set(listed_ways) == WAY_IDS, "Состав привязок OSM")
    sources = index(base["sources"] + metadata["sources"])
    stories = list(base["stories"])
    for item in landmarks:
        ring = ways[item["osmWays"][0]]
        position = item["position"]
        require(position == centroid(ring) and inside(position, ring), f"Координата {item['storyId']}")
        require(re.fullmatch(r"anchor\.nesvizh\.[a-z-]+", item["anchorId"]) and
                re.fullmatch(r"anchor_nesvizh_[a-z_]+", item["entity"]), f"Имя якоря {item['storyId']}")
        require(all(source_id in sources for source_id in item["sourceIds"]), f"Источники {item['storyId']}")
        source = sources[item["sourceIds"][0]]
        stories.append({
            "id": item["storyId"], "title": item["title"], "text": item["text"],
            "sourceId": source["id"], "checkedOn": DAY, "rights": source["rights"],
            "position": position, "confidence": "corroborated",
            "sceneAnchor": None, "route": None, "facts": [],
        })
    for way in sorted(ways):
        sources[f"src.nesvizh.osm.way.{way}"] = {
            "id": f"src.nesvizh.osm.way.{way}", "url": f"https://www.openstreetmap.org/way/{way}",
            "kind": "osm", "asOf": DAY,
            "rights": "ODbL 1.0 https://opendatacommons.org/licenses/odbl/1-0/",
            "attribution": "© OpenStreetMap contributors",
        }
    return {**base, "revision": 2, "asOf": DAY, "sources": list(sources.values()), "stories": stories}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="Пересобрать JSON ревизии 2")
    parser.add_argument("--compare-osm", type=Path, help="Сверить те же контуры в снимке Дизайна или Blender")
    parser.add_argument("--blender-controls", type=Path, help="Сверить имена и опоры из макета Blender")
    args = parser.parse_args()
    try:
        base_bytes = BASE.read_bytes()
        require(hashlib.sha256(base_bytes).hexdigest() == BASE_SHA, "Изменилась дворцовая ревизия")
        require(hashlib.sha256(OSM.read_bytes()).hexdigest() == OSM_SHA, "Изменился исходный OSM-срез")
        base = json.loads(base_bytes)
        metadata = json.loads((HERE / "landmarks.json").read_text())
        ways = read_ways(OSM)
        if args.compare_osm:
            require(ways == read_ways(args.compare_osm), "Контуры во втором снимке расходятся")
        if args.blender_controls:
            check_blender_controls(args.blender_controls, metadata["landmarks"], ways)
        package = review_package(base, metadata, ways)
        check_package(package, HERE)
        expected = (json.dumps(package, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        if args.write:
            OUTPUT.write_bytes(expected)
        else:
            require(OUTPUT.read_bytes() == expected, "Пакет отличается от воспроизводимой ревизии 2")
    except (OSError, ValueError, KeyError, IndexError, ET.ParseError, ValidationError) as error:
        parser.exit(1, f"Отклонено: {error}\n")
    print("by.nesvizh / review / 2: 4 истории, 21 прежний POI, 4 сверенных OSM-контура, пустые route.")
    if args.compare_osm:
        print(f"Четыре контура совпали с {args.compare_osm}.")
    if args.blender_controls:
        print(f"Четыре объекта и опорные узлы совпали с {args.blender_controls}.")


if __name__ == "__main__":
    main()
