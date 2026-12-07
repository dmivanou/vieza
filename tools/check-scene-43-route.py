"""Repair and verify the grade of the Mir route near the west approach."""
from copy import deepcopy
import importlib.util
import json
from pathlib import Path
import sys

import numpy as np

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('scene42', Path(__file__).with_name('check-scene-42-routes.py'))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

WIDTHS = np.array([-.48, -.31, 0, .31, .48])
LANES = ('outlineLeft', 'fillLeft', 'center', 'fillRight', 'outlineRight')
FLOOR_TAGS = ('paving', 'gravel', 'edging', 'meadow_muted_sage')
REPAIR = [(i, 4) for i in (466, 467, 468)] + [(i, 0) for i in (622, 623, 624)]
COURTYARD = base.camera([9.5, 10.1, -1.5], [-7.0, 1.7, -16.5], 70)


def profiles(route):
    samples = np.array([base.local(p['position'], base.MIR_ORIGIN) for p in route['points']])
    indices = np.arange(len(samples))
    chord = samples[np.minimum(indices+1, len(samples)-1)] - samples[np.maximum(indices-1, 0)]
    for i in np.flatnonzero(np.linalg.norm(chord, axis=1) < .01):
        chord[i] = samples[i]-samples[i-1]
    normal = chord[:, [1, 0]] * [-1, 1] / np.linalg.norm(chord, axis=1)[:, None]
    tracks = samples[:, None, :] + WIDTHS[None, :, None] * normal[:, None, :]
    heights = np.array([[p['height'] if lane == 'center' else p['ribbonEdges'][lane]
                         for lane in LANES] for p in route['points']])
    return samples, tracks, heights


def surface(scene, xz):
    # In this small bank section the true top exceeds the old 1.55 m ceiling.
    levels = scene.levels(xz, top=3.5, bottom=-.18)
    return next((height, name) for height, name in levels if any(tag in name for tag in FLOOR_TAGS))


def readout(xz, line, ground, mesh):
    return {'xzM': [round(float(v), 6) for v in xz], 'lineYM': round(float(line), 6),
            'groundYM': ground, 'clearanceM': round(float(line-ground), 6), 'surface': mesh}


def triangle_footprint(tracks, i, lanes):
    for left, right in zip(lanes, lanes[1:]):
        a, ar = tracks[i, [left, right]]
        b, br = tracks[i+1, [left, right]]
        for corner, first, second in [(a, ar, b), (b, ar, br)]:
            yield corner, np.linalg.inv(np.column_stack([first-corner, second-corner]))


def inside_footprint(point, triangles):
    for origin, inverse in triangles:
        u, v = inverse@(point-origin)
        if min(u, v, 1-u-v) >= -1e-7:
            return True
    return False


def cross(a, b):
    return a[0]*b[1]-a[1]*b[0]


def intersect_triangles(route, terrain):
    polygon = list(route)
    if cross(terrain[1]-terrain[0], terrain[2]-terrain[0]) < 0:
        terrain = terrain[::-1]
    for a, b in zip(terrain, np.roll(terrain, -1, axis=0)):
        clipped = []
        for p, q in zip(polygon[-1:]+polygon[:-1], polygon):
            start, end = cross(b-a, p-a), cross(b-a, q-a)
            if (start >= 0) != (end >= 0):
                clipped.append(p+(q-p)*start/(start-end))
            if end >= 0:
                clipped.append(q)
        polygon = clipped
    return polygon


def exact_surface_clearance(scene, tracks, old, new, segments):
    """For overlapping planes the vertical gap is linear on the clipped polygon."""
    patch = tracks[sorted({i for j in segments for i in (j,j+1)})].reshape(-1,2)
    low, high = patch.min(axis=0), patch.max(axis=0)
    floor = []
    for tri, name in zip(scene.triangles, scene.names):
        if not any(tag in name for tag in FLOOR_TAGS):
            continue
        xz = tri[:,[0,2]]
        if np.any(xz.max(axis=0) < low) or np.any(xz.min(axis=0) > high):
            continue
        coords = np.c_[xz,np.ones(3)]
        if abs(np.linalg.det(coords)) > 1e-7:
            floor.append((xz,np.linalg.solve(coords,tri[:,1])))

    results = {}
    for label, lanes, lift in [('outline', (0,2,4), 0), ('fill', (1,2,3), .035)]:
        gaps = []
        for i in segments:
            for j, k in zip(lanes, lanes[1:]):
                corners = tracks[i:i+2,[j,k]].reshape(4,2)
                for ids in ([0,1,2], [2,1,3]):
                    plan = corners[ids]
                    coords = np.c_[plan,np.ones(3)]
                    before = np.linalg.solve(coords,old[i:i+2,[j,k]].ravel()[ids]+lift)
                    after = np.linalg.solve(coords,new[i:i+2,[j,k]].ravel()[ids]+lift)
                    for terrain, plane in floor:
                        for x, z in intersect_triangles(plan, terrain):
                            pos = np.array([x,z,1])
                            gaps.append((float(pos@(before-plane)),float(pos@(after-plane))))
        before, after = zip(*gaps)
        assert min(after) > 0, (label, min(after))
        results[label] = {'overlapVertices':len(gaps), 'beforeMinM':round(min(before),6),
                          'afterMinM':round(min(after),6)}
    return results


def check_repaired_strip(scene, tracks, old, new):
    segments = sorted({j for i, _ in REPAIR for j in (i-1, i)})
    dense = {}
    for lane, name in enumerate(LANES):
        gaps = []
        for i in segments:
            a, b = tracks[i:i+2,lane]
            count = max(1, int(np.ceil(np.linalg.norm(b-a)/.005)))
            for t in np.linspace(0, 1, count+1):
                xz = (1-t)*a+t*b
                ground, _ = surface(scene, xz)
                gaps.append((1-t)*new[i,lane]+t*new[i+1,lane]-ground)
        assert min(gaps) > .01 and max(gaps) < .13, (name, min(gaps), max(gaps))
        dense[name] = {'samples': len(gaps), 'minMaxM': [round(float(v), 6) for v in (min(gaps), max(gaps))]}

    body = {}
    exposed = []
    for label, lanes, lift in [('outline', (0,2,4), 0), ('fill', (1,2,3), .035)]:
        gaps = []
        for i in segments:
            fill_footprint = list(triangle_footprint(tracks, i, (1,2,3)))
            for k, j in zip(lanes, lanes[1:]):
                corners = tracks[i:i+2,[k,j]].reshape(4,2)
                y0, y1 = old[i:i+2,[k,j]].ravel(), new[i:i+2,[k,j]].ravel()
                for t in np.linspace(0, 1, 41):
                    for u in np.linspace(0, 1, 21):
                        w = np.array([1-t-u,u,t,0] if t+u <= 1 else [0,1-t,1-u,t+u-1])
                        xz = w@corners
                        ground, _ = surface(scene, xz)
                        pair = (float(w@y0-ground+lift), float(w@y1-ground+lift))
                        gaps.append(pair)
                        if label == 'outline' and not inside_footprint(xz, fill_footprint):
                            exposed.append(pair)
        before, after = zip(*gaps)
        assert min(after) > 0, (label, min(after))
        body[label] = {'samples': len(gaps), 'beforeMinM': round(min(before), 6),
                       'afterMinM': round(min(after), 6),
                       'belowGroundBefore': sum(gap < 0 for gap in before),
                       'belowGroundAfter': sum(gap < 0 for gap in after)}
    before, after = zip(*exposed)
    body['outlineOutsideFill'] = {'samples': len(exposed), 'beforeMinM': round(min(before), 6),
                                  'afterMinM': round(min(after), 6),
                                  'belowGroundBefore': sum(gap < 0 for gap in before),
                                  'belowGroundAfter': sum(gap < 0 for gap in after)}
    return {'maxTrackSampleSpacingM': .005, 'tracks': dense, 'triangleSurfaces': body,
            'exactTriangleOverlaps': exact_surface_clearance(scene, tracks, old, new, segments)}


def build():
    old_path = base.RESOURCES / 'mir.walk.42.json'
    old_route = base.read_json(old_path)
    samples, tracks, old = profiles(old_route)
    scene = base.Scene(base.MIR_MODELS, [samples.min(axis=0)-7, samples.max(axis=0)+7])
    route = deepcopy(old_route)
    courtyard = next(s for s in route['steps'] if s['title'] == 'Двор Мирского замка')
    before_camera = courtyard['camera']
    courtyard['camera'] = COURTYARD

    new = old.copy()
    for i, lane in REPAIR:
        ground, _ = surface(scene, tracks[i,lane])
        # The bank rises inside the linear outline cross-section.
        margin = .075 if i in (467,468,622,623) else .045
        new[i,lane] = round(ground+margin, 4)
        route['points'][i]['ribbonEdges'][LANES[lane]] = new[i,lane]

    # Match compilation input and locate all eight spots without re-generating the path.
    outliers = []
    baseline, corrected = [], []
    for i in range(len(samples)-1):
        for t in (0, .25, .5, .75):
            for lane in range(len(LANES)):
                xz = tracks[i,lane] * (1-t) + tracks[i+1,lane] * t
                y0 = (1-t)*old[i,lane]+t*old[i+1,lane]
                y1 = (1-t)*new[i,lane]+t*new[i+1,lane]
                ground42, mesh42 = base.mir_floor(scene, xz)
                is_repaired = any((row, lane) in REPAIR for row in (i,i+1))
                ground43, mesh43 = surface(scene, xz) if is_repaired else (ground42, mesh42)
                baseline.append(y0-ground42)
                corrected.append(y1-ground43)
                if y0-ground42 > .25:
                    outliers.append({'segment42And43': i, 'fraction': t, 'track': LANES[lane],
                                     'wgs84': base.geodetic(xz, base.MIR_ORIGIN),
                                     'beforeAsMeasuredIn42': readout(xz, y0, ground42, mesh42),
                                     'beforeAgainstTopSurface': readout(xz, y0, ground43, mesh43),
                                     'after': readout(xz, y1, ground43, mesh43)})

    assert len(outliers) == 8
    strip_check = check_repaired_strip(scene, tracks, old, new)
    assert min(corrected) > 0 and max(corrected) < .25, (min(corrected), max(corrected))
    center = np.c_[samples[:,0], new[:,2], samples[:,1]]
    obstacle_check = base.audit(scene, center, .48)
    assert obstacle_check['obstacleHits'] == 0
    path = base.RESOURCES / 'mir.walk.43.json'
    base.write_checked(path, route)
    geometry = {
        'coordinateSystem': {'axes': 'east, up, south', 'unit': 'metre', 'originWGS84': base.MIR_ORIGIN},
        'camera': {'step': courtyard['title'], 'before': before_camera, 'after': COURTYARD},
        'baselineRouteSHA256': base.sha(old_path), 'routeSHA256': base.sha(path),
        'routingAnchors': {'points': len(samples), 'maxHorizontalDisplacementM': 0,
                           'stepIndices': [step['pointIndex'] for step in route['steps']]},
        'matchedProbes': outliers,
        'changedVertices': [{'pointIndex': i, 'track': LANES[lane],
                             'xzM': [round(float(v), 6) for v in tracks[i,lane]],
                             'beforeYM': float(old[i,lane]), 'afterYM': float(new[i,lane])}
                            for i,lane in REPAIR],
        'fullRouteClearance': {'samples': len(corrected),
                               'before42MinMaxM': [round(float(v), 6) for v in (min(baseline),max(baseline))],
                               'after43MinMaxM': [round(float(v), 6) for v in (min(corrected),max(corrected))],
                               'above25cmBefore': int(sum(v > .25 for v in baseline)),
                               'above25cmAfter': int(sum(v > .25 for v in corrected)),
                               'atOrBelowFloorAfter': int(sum(v <= 0 for v in corrected))},
        'denseLocalStrip': strip_check,
        'obstacles': obstacle_check,
        'assets': {name: base.sha(base.RESOURCES/(name+'.usdz')) for name in base.MIR_MODELS},
    }
    output = base.ROOT/'build/scene-43/geometry-mir.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(geometry, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps(geometry['fullRouteClearance']), json.dumps(strip_check))


if __name__ == '__main__':
    build()
