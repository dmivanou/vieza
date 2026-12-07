#!/usr/bin/env python3
"""Connect reviewed Nesvizh walking contacts along the recorded OSM network."""
import argparse
from collections import defaultdict
import gzip
import heapq
import itertools
import json
import math
from pathlib import Path
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
SQUARE_EDGE = 4271958547
CROSSING = 3881052503
PALACE_GATE = 2337894751
SIDEWALK_TYPES = {"both", "left", "right", "yes", "separate"}
PEDESTRIAN_TYPES = {"footway", "path", "pedestrian", "living_street", "steps"}
DENIED = {"private", "no", "customers", "permit", "destination", "delivery"}


def xy(point):
    return ((point[0] - 53.22) * 111290, (point[1] - 26.682) * 66790)


def distance(a, b):
    return math.dist(xy(a), xy(b))


def projection(point, a, b):
    p, q, r = xy(a), xy(b), xy(point)
    axis = (q[0] - p[0], q[1] - p[1])
    t = sum((r[i] - p[i]) * axis[i] for i in range(2)) / sum(v * v for v in axis)
    assert 0 < t < 1, (point, a, b)
    return tuple(a[i] + t * (b[i] - a[i]) for i in range(2))


def tags(element):
    return {tag.get("k"): tag.get("v") for tag in element.findall("tag")}


def contains(point, ring):
    lat, lon = point
    inside = False
    for (a, b), (c, d) in itertools.pairwise(ring):
        if (b > lon) != (d > lon) and lat < (c - a) * (lon - b) / (d - b) + a:
            inside = not inside
    return inside


def load_contacts(path):
    contacts = json.loads(path.read_text())
    assert contacts["sequence"] == ["parking", "square", "optionalCafe", "church", "palace"]
    source = (path.parent / contacts["coordinateSource"]).resolve()
    with gzip.open(source, "rb") as stream:
        osm = ElementTree.parse(stream)
    return contacts["contacts"], osm


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    contacts_path = ROOT / "design/nesvizh-08/walk-contacts.json"
    contacts, osm = load_contacts(contacts_path)
    nodes = {int(n.get("id")): (float(n.get("lat")), float(n.get("lon"))) for n in osm.findall("node")}
    node_tags = {int(n.get("id")): tags(n) for n in osm.findall("node") if n.find("tag") is not None}
    ways = {int(w.get("id")): [int(n.get("ref")) for n in w.findall("nd")] for w in osm.findall("way")}
    way_tags = {int(w.get("id")): tags(w) for w in osm.findall("way")}
    assert node_tags[CROSSING]["highway"] == "crossing" and node_tags[CROSSING]["crossing"] == "marked"
    assert node_tags[PALACE_GATE]["access"] == "yes"
    registry = dict((c["role"], c) for c in contacts if c["role"] != "cafe")
    cafes = [c for c in contacts if c["role"] == "cafe"]
    parking_access = registry["parking"]["osm"]["ways"][0]
    square_outline = registry["square"]["osm"]["outerWay"]
    square_area = registry["square"]["osm"]["areaRelation"]
    relation = osm.find(f".//relation[@id='{square_area}']")
    assert relation is not None and any(
        m.get("ref") == str(square_outline) and m.get("role") == "outer" for m in relation.findall("member")
    )
    splits = defaultdict(list)
    stop_nodes = {}
    square = "square"
    for contact in contacts:
        point = tuple(contact["walkingContact"][axis] for axis in ("lat", "lon"))
        source = contact["osm"]
        if "contactNode" in source:
            key = source["contactNode"]
            assert nodes[key] == point
        else:
            key = contact["role"] if contact["role"] == "square" else contact["placeId"]
            nodes[key] = point
            if "contactWay" in source:
                a, b = source["segmentNodes"]
                assert distance(point, projection(point, nodes[a], nodes[b])) < 0.15
                splits[(source["contactWay"], frozenset((a, b)))].append(key)
        stop_nodes[contact["placeId"]] = key
    assert contains(nodes[square], [nodes[node] for node in ways[square_outline]])
    assert SQUARE_EDGE in ways[square_outline]
    skarbnitsa = next(c for c in cafes if c["osm"].get("markedCrossingNode") == CROSSING)
    sidewalk = skarbnitsa["osm"]["contactWay"]
    a, b = skarbnitsa["osm"]["segmentNodes"]
    north_crossing = "crossing-north-sidewalk"
    nodes[north_crossing] = projection(nodes[CROSSING], nodes[a], nodes[b])
    assert distance(nodes[north_crossing], nodes[CROSSING]) < 13
    splits[(sidewalk, frozenset((a, b)))].append(north_crossing)

    graph = defaultdict(list)

    def add(a, b, source, penalty):
        weight = max(0.01, distance(nodes[a], nodes[b])) * penalty
        graph[a].append((b, source, weight))
        graph[b].append((a, source, weight))

    for way, refs in ways.items():
        labels = way_tags[way]
        highway = labels.get("highway")
        if (way == 649550040 or labels.get("foot") in DENIED or labels.get("access") in DENIED
                or labels.get("area") == "yes" or labels.get("indoor") == "yes"):
            continue
        pedestrian = highway in PEDESTRIAN_TYPES
        sidewalk_on_road = any(labels.get(key) in SIDEWALK_TYPES for key in ("sidewalk", "sidewalk:left", "sidewalk:right"))
        explicitly_allowed = pedestrian or way == parking_access or sidewalk_on_road or labels.get("foot") in {"yes", "designated"}
        if not highway or not explicitly_allowed:
            continue
        penalty = 1 if pedestrian else 2.4
        for a, b in itertools.pairwise(refs):
            if a not in nodes or b not in nodes:
                continue
            restricted = any(
                node_tags.get(n, {}).get("foot") in DENIED or node_tags.get(n, {}).get("access") in DENIED
                for n in (a, b)
            )
            if restricted:
                continue
            intermediate = splits.get((way, frozenset((a, b))), [])
            ordered = [a, *sorted(intermediate, key=lambda n: distance(nodes[a], nodes[n])), b]
            for start, end in itertools.pairwise(ordered):
                source = {"wayID": way}
                if not pedestrian and sidewalk_on_road:
                    source["alignment"] = "street_with_sidewalk"
                add(start, end, source, penalty)

    # These connectors are the surveyed open square and the marked crossing.
    # The square contact lies on the pedestrian plaza, whose eastern edge joins a mapped footway.
    add(square, SQUARE_EDGE, {"areaRelation": square_area}, 1)
    add(square, CROSSING, {"areaRelation": square_area, "crossingNode": CROSSING}, 1)
    add(CROSSING, north_crossing, {"crossingNode": CROSSING}, 1)

    def route(start, stop):
        best = {start: 0}
        via = {}
        serial = itertools.count()
        queue = [(0, next(serial), start)]
        while queue:
            cost, _, node = heapq.heappop(queue)
            if node == stop:
                break
            if cost != best[node]:
                continue
            for dest, source, weight in graph[node]:
                total = cost + weight
                if total < best.get(dest, math.inf):
                    best[dest] = total
                    via[dest] = node, source
                    heapq.heappush(queue, (total, next(serial), dest))
        assert stop in best, f"No reviewed path from {start} to {stop}"
        chain = []
        while stop != start:
            preceding, source = via[stop]
            chain.append((stop, source))
            stop = preceding
        return chain[::-1]

    def build_plan(cafe):
        order = [registry["parking"], registry["square"], *([cafe] if cafe else []),
                 registry["church"], registry["palace"]]
        chain = [stop_nodes[order[0]["placeId"]]]
        edge_sources = []
        steps = []
        for contact in order:
            stop = stop_nodes[contact["placeId"]]
            via = [stop]
            if contact == skarbnitsa:
                via.insert(0, CROSSING)
            if contact["role"] == "palace":
                via.insert(0, PALACE_GATE)
            for node in via:
                for dest, source in route(chain[-1], node):
                    chain.append(dest)
                    edge_sources.append(source)
            instruction = contact["instruction"]
            if contact["role"] == "parking":
                instruction += " К костёлу вернётесь после ратуши."
            if contact["role"] == "church":
                instruction += " Дальше идите по тротуару улиц Мицкевича и Гейсика до ворот. От ворот путь идёт через Бернардинский и Замковый мосты."
            if contact["role"] == "palace":
                instruction = "Вы у портала на Замковом мосту. Экспозиция дворца доступна по билету в часы музея."
            steps.append({
                "role": contact["role"], "pointIndex": len(chain) - 1, "placeID": contact["placeId"],
                "title": contact["title"], "instruction": instruction, "accessNote": contact["access"],
                "officialSource": contact["sourceUrls"][0],
            })
        way_ids = list(dict.fromkeys(edge["wayID"] for edge in edge_sources if "wayID" in edge))
        assert {649550038, 385423664, 385423663, 112500238}.issubset(way_ids)
        return {
            "cafeID": cafe["placeId"] if cafe else None, "steps": steps, "wayIDs": way_ids,
            "nodeIDs": chain, "edgeSources": edge_sources,
            "points": [dict(zip(("lat", "lon"), nodes[node])) for node in chain],
        }

    plans = [build_plan(cafe) for cafe in [None, *cafes]]
    args.output.write_text(json.dumps({"plans": plans}, ensure_ascii=False, indent=2) + "\n")
    for plan in plans:
        print(plan["cafeID"], len(plan["points"]),
              round(sum(distance(x, y) for x, y in itertools.pairwise([tuple(p.values()) for p in plan["points"]]))),
              plan["wayIDs"])


if __name__ == "__main__":
    main()
