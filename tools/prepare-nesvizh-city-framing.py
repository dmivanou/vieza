#!/usr/bin/env python3
"""Snapshot the WGS84 controls used in the Blender overview comparison."""
import gzip
import hashlib
import json
import math
from pathlib import Path
from xml.etree import ElementTree

root = Path(__file__).resolve().parents[1]
resources = root / "App/Resources"
with gzip.open(root / "blender/nesvizh-05/source/outer.osm.gz", "rb") as stream:
    source = ElementTree.parse(stream)
ways = {item.get("id"): item for item in source.findall("way")}
relations = {item.get("id"): item for item in source.findall("relation")}
nodes = {item.get("id"): item for item in source.findall("node")}


def outline(key, height, relation=False):
    members = [
        item.get("ref") for item in relations[key].findall("member")
        if item.get("role") == "outer"
    ] if relation else [key]
    return [
        {"position": {axis: float(nodes[node.get("ref")].get(axis)) for axis in ("lat", "lon")}, "height": height}
        for way in members for node in ways[way].findall("nd")
    ]


origin_lat, origin_lon = json.loads((resources / "Nesvizh.anchors.json").read_text())["originWGS84"]


def near_moat(point):
    x = (point["position"]["lon"] - origin_lon) * 66790
    z = (origin_lat - point["position"]["lat"]) * 111290
    return math.hypot(x, z + 90) < 145


sites = {
    "palace": outline("1732915", 30, relation=True),
    "moat": outline("14560859", 0, relation=True),
    "square": outline("14921482", 0, relation=True),
    "arcades": outline("128273254", 8),
    "church": outline("112500236", 28),
    "parking": outline("128272279", 0),
    "park": [point for point in outline("14560683", 0, relation=True) if near_moat(point)],
}
assert list(map(len, sites.values())) == [102, 117, 31, 11, 36, 6, 5]
path = resources / "Nesvizh.09.footprints.json"
path.write_text(json.dumps(sites, separators=(",", ":")) + "\n")
path.with_suffix(".sha256").write_text(hashlib.sha256(path.read_bytes()).hexdigest() + "\n")
