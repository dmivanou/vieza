"""Воспроизводит и проверяет первый вход Несвижа по закреплённому снимку CSV."""

import argparse
import csv
import hashlib
import io
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

from jsonschema import ValidationError

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from verify import CSV_NAME, SNAPSHOT_SHA, check_package, require

CSV = HERE.parents[1] / "references" / CSV_NAME
CATEGORIES = {
    "Кафе": "cafe", "Ресторан": "restaurant", "Магазин": "shop",
    "Парковка": "parking", "Туалет": "toilet",
}
EXPECTED = {"cafe": 5, "restaurant": 1, "shop": 6, "parking": 9, "toilet": 3}
KREDENS = {"5790012860", "5790012865"}


def read_registry():
    require(hashlib.sha256(CSV.read_bytes()).hexdigest() == SNAPSHOT_SHA, "Изменился исходный CSV")
    with CSV.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter=";"))
    candidates = []
    for row in rows:
        if row["Достопримечательность (радиус 600 м)"] != "Несвижский замок":
            continue
        url = row["Карточка OpenStreetMap"]
        match = re.fullmatch(r"https://www\.openstreetmap\.org/(node|way|relation)/([1-9][0-9]*)", url)
        require(match is not None, f"Неизвестный OSM ID: {url}")
        kind, osm_id = match.groups()
        lat, lon = row["Широта (точка или центр контура)"], row["Долгота"]
        require(math.isfinite(float(lat)) and -90 <= float(lat) <= 90, f"Широта: {url}")
        require(math.isfinite(float(lon)) and -180 <= float(lon) <= 180, f"Долгота: {url}")
        distance = int(row["По прямой, м"])
        require(0 <= distance <= 600, f"Радиус исходной выборки: {url}")
        decision, note, related = "review_candidate", "Проверить место и условия посещения.", ""
        if row["Тип магазина"] == "ticket":
            decision, note = "visitor_service_reference", "Кандидат в справку о кассах. Сверить с музеем."
        elif osm_id in KREDENS and kind == "node":
            other = next(iter(KREDENS - {osm_id}))
            decision, note = "check_identity", "Сверить с оператором, две точки одноимённых магазинов."
            related = f"poi.nesvizh.osm.node.{other}"
        candidates.append({
            "place_id": f"poi.nesvizh.osm.{kind}.{osm_id}", "osm_type": kind, "osm_id": osm_id,
            "category": CATEGORIES[row["Категория"]], "name_osm": row["Название в OSM"],
            "shop_osm": row["Тип магазина"], "distance_m": row["По прямой, м"],
            "lat": lat, "lon": lon, "geometry": "node" if kind == "node" else "outline_center",
            "access_osm": row["Доступ (как в OSM)"], "fee_osm": row["Оплата (как в OSM)"],
            "hours_osm": row["Часы (как в OSM)"], "wheelchair_osm": row["Доступность на коляске (как в OSM)"],
            "website_osm": row["Сайт по данным OSM"], "osm_url": url,
            "geofabrik_date": row["Дата выгрузки Geofabrik"], "credit": row["Источник"], "rights": row["Лицензия данных"],
            "decision": decision, "editorial_note": note, "related_place_id": related,
            "entrance_status": "unknown", "entrance_lat": "", "entrance_lon": "",
        })
    require(len(rows) == 767 and len(candidates) == 24, "Размер снимка или выборки Несвижа")
    require(Counter(row["category"] for row in candidates) == EXPECTED, "Состав категорий")
    ids = {row["place_id"] for row in candidates}
    require(len(ids) == 24, "Повтор OSM type/id")
    require(all(not row["related_place_id"] or row["related_place_id"] in ids for row in candidates),
            "Не найдена вторая точка для проверки")
    return candidates


def review_package(registry):
    as_of = "2026-11-19"
    unesco = {
        "id": "src.nesvizh.unesco1196",
        "url": "https://whc.unesco.org/en/list/1196/",
        "kind": "heritage",
        "asOf": as_of,
        "rights": "Фактическая справка в авторском пересказе. Фото и карты ЮНЕСКО не включены.",
        "attribution": "UNESCO World Heritage Centre, объект 1196",
    }
    story = {
        "id": "story.nesvizh.castle", "title": "Несвижский замок",
        "text": "Несвижский замок был резиденцией Радзивиллов. В 2005 году ансамбль Радзивиллов в Несвиже вошёл в Список всемирного наследия ЮНЕСКО.",
        "sourceId": unesco["id"], "checkedOn": as_of, "rights": unesco["rights"],
        # Координата объекта ЮНЕСКО в десятичных градусах.
        "position": {"lat": 53.22278, "lon": 26.69139},
        "confidence": "single_source", "sceneAnchor": None, "route": None, "facts": [],
    }
    sources = [unesco]
    pois = []
    category_names = {value: key for key, value in CATEGORIES.items()}
    for row in registry:
        if row["decision"] == "visitor_service_reference":
            continue
        source_id = f"src.nesvizh.osm.{row['osm_type']}.{row['osm_id']}"
        sources.append({
            "id": source_id, "url": row["osm_url"], "kind": "osm",
            "asOf": row["geofabrik_date"], "rights": row["rights"], "attribution": row["credit"],
        })
        hours = row["hours_osm"] or None
        facts = []
        if hours:
            facts.append({
                "key": "opening_hours", "state": "reported", "value": hours, "sourceIds": [source_id],
                "checkedOn": None, "reviewBy": None,
            })
        pois.append({
            "id": row["place_id"], "name": row["name_osm"] or category_names[row["category"]],
            "category": row["category"], "sourceId": source_id,
            "position": {"lat": float(row["lat"]), "lon": float(row["lon"])},
            "geometry": row["geometry"], "confidence": "single_source", "evidenceIds": [],
            "access": row["access_osm"] or "unknown", "fee": row["fee_osm"] or "unknown",
            "wheelchair": row["wheelchair_osm"] or "unknown", "openingHoursRaw": hours,
            "sceneAnchor": None, "route": None, "facts": facts,
        })
    require(len(pois) == 21, "Состав чернового пакета без трёх касс")
    return {
        "schemaVersion": "1.0.0", "packageId": "by.nesvizh", "revision": 1,
        "edition": "review", "asOf": as_of, "locale": "ru", "title": "Несвиж",
        "sources": sources, "stories": [story], "pois": pois, "scene": None,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="Пересоздать реестр и черновой пакет")
    args = parser.parse_args()
    try:
        registry = read_registry()
        package = review_package(registry)
        check_package(package, HERE)
        csv_text = io.StringIO(newline="")
        writer = csv.DictWriter(csv_text, fieldnames=list(registry[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(registry)
        files = {
            "places.csv": csv_text.getvalue().encode("utf-8-sig"),
            "nesvizh.review.json": (json.dumps(package, ensure_ascii=False, indent=2) + "\n").encode("utf-8"),
        }
        for name, expected in files.items():
            target = HERE / name
            if args.write:
                target.write_bytes(expected)
            else:
                require(target.read_bytes() == expected, f"Расходится с исходным снимком: {name}")
    except (OSError, ValueError, KeyError, ValidationError) as error:
        parser.exit(1, f"Отклонено: {error}\n")
    print("767 строк исходника, 24 кандидата Несвижа с уникальными ID. Входы неизвестны у всех.")
    print("Схема 1.0.0 приняла by.nesvizh / review / 1: 1 история, 21 POI, 3 кассы только в реестре.")


if __name__ == "__main__":
    main()
