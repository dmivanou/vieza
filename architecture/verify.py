"""Проверка локального пакета; требует jsonschema 4.x. Пример: python3 verify.py"""
import argparse
import csv
import hashlib
import json
from collections import Counter
from datetime import date
from pathlib import Path

from jsonschema import Draft202012Validator, FormatChecker, ValidationError

HERE = Path(__file__).resolve().parent
SAMPLE = HERE / "mir.example.json"
CSV_NAME = "Места рядом — 5 достопримечательностей Беларуси.csv"
SNAPSHOT_SHA = "00ead3fe0edfd9fad6fd48d037858de30628fead783bbd2d509f243b64023cb4"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def index(records, key="id"):
    result = {item[key]: item for item in records}
    require(len(result) == len(records), f"Повтор значения {key}")
    return result


def check_package(package, folder):
    schema = json.loads((HERE / "package.schema.json").read_text())
    Draft202012Validator.check_schema(schema)
    Draft202012Validator(schema, format_checker=FormatChecker()).validate(package)
    sources = index(package["sources"])
    as_of = package["asOf"]
    for source in sources.values():
        require(source["asOf"] <= as_of, f"Будущая дата у {source['id']}")
        require(source["url"].startswith("https://") or source["kind"] == "field",
                f"Некорректный адрес у {source['id']}")
    scene = package["scene"]
    public = package["edition"] == "public"
    require(scene is not None or not public, "Для публичного Мира нужна миниатюра")
    anchors = {}
    if scene:
        asset = scene["asset"]
        path = (folder / asset["path"]).resolve()
        require(folder.resolve() in path.parents and path.is_file(), "USDZ отсутствует")
        require(hashlib.sha256(path.read_bytes()).hexdigest() == asset["sha256"], "Хеш USDZ")
        anchors = index(scene["anchors"])
        index(scene["anchors"], "entity")
        controls = index(scene["controls"]).values()
        roles = Counter(control["role"] for control in controls)
        require(roles["fit"] >= 3 and roles["check"] >= 1, "Мало ориентиров")
        require(all(c["sourceId"] in sources for c in controls), "Источник ориентира отсутствует")
    cards = index(package["stories"] + package["pois"])
    for cid, card in cards.items():
        require(card["sourceId"] in sources, f"{cid}: нет основного источника")
        require(card["sceneAnchor"] is None or card["sceneAnchor"] in anchors, f"{cid}: якорь")
        if cid.startswith("poi."):
            evidence = [card["sourceId"], *card["evidenceIds"]]
            require(len(set(evidence)) == len(evidence) and set(evidence) <= sources.keys(),
                    f"{cid}: ссылки на свидетельства")
            if card["confidence"] == "corroborated":
                require(len(evidence) >= 2, f"{cid}: нужна независимая сверка")
            if card["confidence"] == "field_checked":
                require(any(sources[k]["kind"] == "field" for k in evidence), f"{cid}: нет акта осмотра")
            if public:
                require(card["confidence"] != "single_source", f"{cid}: место не подтверждено")
                require(card["access"] not in {"private", "no"}, f"{cid}: доступ ограничен")
        else:
            require(card["checkedOn"] <= as_of, f"{cid}: дата проверки истории")
        for fact in index(card["facts"], "key").values():
            require(set(fact["sourceIds"]) <= sources.keys(), f"{cid}: источник факта")
            if fact["checkedOn"] is not None:
                require(fact["checkedOn"] <= as_of, f"{cid}: дата проверки в будущем")
            if fact["reviewBy"] is not None:
                require(fact["checkedOn"] is not None and fact["checkedOn"] <= fact["reviewBy"],
                        f"{cid}: порядок дат")
        route = card["route"]
        if route is not None:
            source = sources.get(route["sourceId"])
            require(source and source["kind"] in {"operator", "field"}, f"{cid}: источник входа")
            require(source["asOf"] <= route["verifiedOn"] <= as_of <= route["reviewBy"],
                    f"{cid}: срок проверки входа на дату пакета")
            if cid.startswith("poi."):
                require(card["access"] not in {"no", "private"}, f"{cid}: закрытый вход")


def check_snapshot(package, path):
    require(hashlib.sha256(path.read_bytes()).hexdigest() == SNAPSHOT_SHA, "Другой снимок CSV")
    with path.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter=";"))
    mir = [r for r in rows if r["Достопримечательность (радиус 600 м)"] == "Мирский замок"]
    require(len(rows) == 767 and len(mir) == 28, "Размер выборки")
    by_url = index(mir, "Карточка OpenStreetMap")
    sources = index(package["sources"])
    categories = {"Кафе": "cafe", "Туалет": "toilet", "Парковка": "parking"}
    expected = {"poi.mir.001": "node/5302311091", "poi.mir.002": "node/8503947484",
                "poi.mir.003": "way/549028648"}
    require(set(index(package["pois"])) == expected.keys(), "Состав примера")
    for poi in package["pois"]:
        key = poi["id"]
        source = sources[poi["sourceId"]]
        require(source["url"].endswith("/" + expected[key]), f"{key}: ID в снимке")
        r = by_url[source["url"]]
        require(source["asOf"] == r["Дата выгрузки Geofabrik"], key)
        require(source["attribution"] == r["Источник"], key)
        require(poi["position"] == {"lat": float(r["Широта (точка или центр контура)"]),
                                     "lon": float(r["Долгота"])}, key)
        require(poi["category"] == categories[r["Категория"]], key)
        require(poi["name"] == (r["Название в OSM"] or r["Категория"]), key)
        require(poi["geometry"] == ("node" if "/node/" in source["url"] else "outline_center"), key)
        for field, column in (("access", "Доступ"), ("fee", "Оплата"),
                              ("wheelchair", "Доступность на коляске")):
            require(poi[field] == (r[column + " (как в OSM)"] or "unknown"), key)
        require(poi["openingHoursRaw"] == (r["Часы (как в OSM)"] or None), key)
    print("Снимок совпал: 767 строк, 28 по Миру; 3 примера POI совпали с исходными строками.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path, nargs="?", default=SAMPLE)
    parser.add_argument("--csv", type=Path, default=HERE.parent / "references" / CSV_NAME)
    args = parser.parse_args()
    try:
        target = args.package.resolve()
        data = json.loads(target.read_text())
        check_package(data, target.parent)
        if target == SAMPLE:
            check_snapshot(data, args.csv)
    except (ValueError, OSError, KeyError, ValidationError) as error:
        parser.exit(1, f"Отклонено: {error}\n")
    print(f"Техническая проверка пройдена. Пакет {data['packageId']}, "
          f"ревизия {data['revision']}, профиль {data['edition']}.")
    print("Допуск к публикации редактор оформляет отдельно по реестру прав.")
