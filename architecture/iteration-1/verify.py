"""Техническая проверка файлов итерации 1 и соответствия реестру."""
import csv
import hashlib
import importlib.util
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ARCH = HERE.parent
ROOT = ARCH.parent
spec = importlib.util.spec_from_file_location("package_validator", ARCH / "verify.py")
validator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(validator)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(name):
    return json.loads((HERE / name).read_text())


def main():
    with (ROOT / "iterations/01-places.csv").open(encoding="utf-8-sig", newline="") as stream:
        registry = list(csv.DictReader(stream))
    require(len(registry) == 28, "Ожидаются 28 строк реестра")
    records = validator.index([r for r in registry if r["place_id"]], "place_id")
    selected = {r["place_id"] for r in registry if r["decision"] == "показывать в прототипе"}
    with (ROOT / "references" / validator.CSV_NAME).open(encoding="utf-8-sig", newline="") as stream:
        snapshot = {r["Карточка OpenStreetMap"]: r for r in csv.DictReader(stream, delimiter=";")
                    if r["Достопримечательность (радиус 600 м)"] == "Мирский замок"}
    require(hashlib.sha256((ROOT / "references" / validator.CSV_NAME).read_bytes()).hexdigest()
            == validator.SNAPSHOT_SHA, "Другой исходный снимок")
    for filename, ids in [("mir.review.json", selected),
                           ("mir.candidates.json", {"poi.mir.002", "poi.mir.003"})]:
        package = read(filename)
        validator.check_package(package, HERE)
        require(package["edition"] == "review", "Ожидается review")
        require({p["id"] for p in package["pois"]} == ids, "Состав расходится с реестром")
        sources = validator.index(package["sources"])
        directory_url = records["poi.mir.001"]["additional_source"]
        require(directory_url == "https://korelichi.rajon.by/spravka/obshhestvennoe-pitanie/",
                "Пересмотреть происхождение справочных сведений")
        require(all(source["url"] != directory_url for source in sources.values()),
                "Районный справочник учитывается только в редакционном реестре")

        for card in package["stories"] + package["pois"]:
            require(card["route"] is None and card["sceneAnchor"] is None, "Непроверенный вход/якорь")
        for poi in package["pois"]:
            record = records[poi["id"]]
            require(not record["route"], "Вход появился в реестре, требуется пересмотр")
            require(sources[poi["sourceId"]]["url"] == record["osm_url"], "Не тот OSM ID")
            require(poi["position"] == {"lat": float(record["lat"]), "lon": float(record["lon"])},
                    "Координаты расходятся")
            row = snapshot[record["osm_url"]]
            require(poi["position"] == {"lat": float(row["Широта (точка или центр контура)"]),
                                       "lon": float(row["Долгота"])}, "Координаты исходника")
            require(poi["openingHoursRaw"] == (row["Часы (как в OSM)"] or None), "Часы исходника")
        print(f"{filename}: формат и ID проверены, POI {len(package['pois'])}, маршрутов 0.")
    alignment = read("alignment.json")
    controls_path = ROOT / "design/iteration-1/control-points.json"
    controls = json.loads(controls_path.read_text())
    require(hashlib.sha256(controls_path.read_bytes()).hexdigest()
            == alignment["designControlsSha256"], "Контрольные точки дизайна изменились")
    validator.index(alignment["points"])
    require([p["role"] for p in alignment["points"]].count("fit") == 3, "Три fit")
    require([p["role"] for p in alignment["points"]].count("check") == 1, "Один check")
    for control in alignment["points"]:
        source = next(p for p in controls["points"] if p["id"] == control["id"])
        require(source["wgs84"] == control["position"] and source["role"] == control["role"],
                "Координаты или роль ориентира")
        require(source["localENMetres"] == control["designEN"], "План ориентира")
        require(source["proposedModelNode"] == control["proposedModelNode"], "Имя узла")
        require(control["measuredSceneXZ"] is None, "Пересмотреть статус замера")
        e, n = control["enuMetres"]
        require(control["expectedSceneXZ"] == [e, -n], "Знаки осей")
    a, b, c = [p["designEN"] for p in alignment["points"] if p["role"] == "fit"]
    area = abs((b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]))/2
    require(area > 100, "Вырожденная опора")
    print(f"Привязка: 3 fit + 1 check, площадь треугольника {area:.1f} м².")
    print("Техническая проверка пройдена. Редакционное решение по правам требуется отдельно.")


if __name__ == "__main__":
    main()
