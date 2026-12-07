"""Extend the frozen Nesvizh 06 catalogue with the Budny monument."""

import gzip
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "App/Resources"
OSM_ID = "974408122"
PLACE_ID = f"poi.nesvizh.osm.node.{OSM_ID}"
registry = json.loads((ROOT / "design/nesvizh-07/landmarks.json").read_text())
landmark = next(row for row in registry["landmarks"] if row["id"] == PLACE_ID)
DAY = registry["checkedOn"]

with gzip.open(ROOT / "blender/nesvizh-05/source/outer.osm.gz", "rb") as snapshot:
    node = ET.parse(snapshot).getroot().find(f"./node[@id='{OSM_ID}']")
assert node is not None
position = {axis: float(node.attrib[axis]) for axis in ("lat", "lon")}
assert position == landmark["position"], position
tags = {tag.attrib["k"]: tag.attrib["v"] for tag in node.findall("tag")}
assert "Будн" in (tags.get("name:ru") or tags.get("name", "")), tags

catalogue = json.loads((RESOURCES / "nesvizh.catalogue.06.json").read_text())
assert not any(place["id"] == PLACE_ID for place in catalogue["pois"])
existing = {place["id"]: place for place in catalogue["pois"]}
for row in registry["landmarks"]:
    if row["inBuild30"]:
        assert existing[row["id"]]["position"] == row["position"], row["id"]
osm_source = f"src.nesvizh.osm.node.{OSM_ID}"
photo_source = "src.nesvizh.budny.photo"
map_source = "src.nesvizh.budny.yandex"
catalogue["sources"].extend([
    {"id": osm_source, "kind": "osm", "url": f"https://www.openstreetmap.org/node/{OSM_ID}", "asOf": DAY,
     "rights": "ODbL 1.0 https://opendatacommons.org/licenses/odbl/1-0/",
     "attribution": "© OpenStreetMap contributors"},
    {"id": photo_source, "kind": "photograph",
     "url": landmark["referenceUrl"], "asOf": DAY,
     "rights": "Фотография использована для сверки. В приложение не включена.",
     "attribution": "Wikimedia Commons"},
    {"id": map_source, "kind": "directory",
     "url": landmark["nameConfirmationUrl"], "asOf": DAY,
     "rights": "Карточка использована для сверки. Снимки и тексты не включены.",
     "attribution": "Яндекс Карты"},
])
catalogue["pois"].append({
    "id": PLACE_ID, "name": landmark["name"], "category": landmark["category"],
    "searchAliases": landmark["searchAliases"],
    "position": position, "sourceId": osm_source, "route": landmark["route"],
    "text": landmark["description"],
    "facts": [{"key": "identification", "state": "verified",
               "value": "Памятник Сымону Будному. Скульптор Светлана Горбунова, 1982 год.",
               "sourceIds": [photo_source, map_source], "checkedOn": DAY, "reviewBy": None}],
})
catalogue.update(asOf=DAY, revision=catalogue["revision"] + 1)
data = (json.dumps(catalogue, ensure_ascii=False, indent=2) + "\n").encode()
(RESOURCES / "nesvizh.catalogue.07.json").write_bytes(data)
(RESOURCES / "nesvizh.catalogue.07.sha256").write_text(hashlib.sha256(data).hexdigest() + "\n")
print(f"Stories: {len(catalogue['stories'])}; POIs: {len(catalogue['pois'])}; added: {PLACE_ID}")
