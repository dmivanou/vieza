"""Build the terrain-conforming Mir route and audit both mobile scenes.

Run with Python 3.13 from Blender (NumPy and OpenUSD). No renderer is needed.
"""
from collections import Counter, defaultdict
from pathlib import Path
import argparse
import hashlib
import json
import math

import numpy as np
from pxr import Usd, UsdGeom

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / 'App/Resources'
MIR_ORIGIN = (53.451083, 26.472722)
NESVIZH_ORIGIN = (53.22277777777778, 26.691388888888888)
MIR_MODELS = ('Mir-park-base', 'Mir-center-day', 'Mir-streets-day', 'Mir-park',
              'Mir-square-37', 'Mir-gate-39', 'Mir-landscape-40', 'Mir-water-40')
NESVIZH_MODELS = ('Nesvizh.10', 'NesvizhYardsParking', 'Nesvizh-gate-39', 'Nesvizh-bridge-bank-40',
                  'Nesvizh-landscape-40', 'Nesvizh-water-40')
CELL = 12


def read_json(path):
    return json.loads(path.read_text())


def ecef(lat, lon):
    a, b = map(math.radians, (lat, lon))
    n = 6378137 / math.sqrt(1 - .0066943799901413165 * math.sin(a)**2)
    return np.array([n * math.cos(a) * math.cos(b), n * math.cos(a) * math.sin(b),
                     n * (1 - .0066943799901413165) * math.sin(a)])


def local(position, origin):
    a, b = map(math.radians, origin)
    basis = np.array([[-math.sin(b), math.cos(b), 0],
                      [math.sin(a) * math.cos(b), math.sin(a) * math.sin(b), -math.cos(a)]])
    return basis @ (ecef(position['lat'], position['lon']) - ecef(*origin))


def geodetic(point, origin):
    lat, lon = origin
    for _ in range(3):
        delta = point - local({'lat': lat, 'lon': lon}, origin)
        lat -= delta[1] / 111300
        lon += delta[0] / (111300 * math.cos(math.radians(lat)))
    return {'lat': round(lat, 8), 'lon': round(lon, 8)}


class Scene:
    """Index world-space triangles near a route, matching the runtime surface replacements."""

    def __init__(self, models, bounds):
        vertices, self.names, self.cells = [], [], defaultdict(list)
        model_area = np.array(bounds)
        for model in models:
            stage = Usd.Stage.Open(str(RESOURCES / (model + '.usdz')))
            assert UsdGeom.GetStageUpAxis(stage) == 'Y' and UsdGeom.GetStageMetersPerUnit(stage) == 1
            cache = UsdGeom.XformCache()
            for prim in stage.Traverse():
                if not prim.IsA(UsdGeom.Mesh):
                    continue
                name = str(prim.GetPath())
                if model == 'Nesvizh.10' and (name == '/Nesvizh/Environment/M010'
                        or prim.GetMetadata('displayName') == 'Pond and moat'):
                    continue
                if model == 'Mir-park' and 'CastlePondSurface' in name:
                    continue
                mesh = UsdGeom.Mesh(prim)
                matrix = np.asarray(cache.GetLocalToWorldTransform(prim))
                world = np.asarray(mesh.GetPointsAttr().Get()) @ matrix[:3, :3] + matrix[3, :3]
                low, high = world.min(axis=0), world.max(axis=0)
                if np.any(high[[0, 2]] < model_area[0]) or np.any(low[[0, 2]] > model_area[1]):
                    continue
                counts = np.asarray(mesh.GetFaceVertexCountsAttr().Get())
                indices = np.asarray(mesh.GetFaceVertexIndicesAttr().Get())
                if np.all(counts == 3):
                    faces = indices.reshape(-1, 3)
                else:
                    polygons = np.split(indices, np.cumsum(counts)[:-1])
                    faces = np.array([[p[0], p[i], p[i+1]] for p in polygons for i in range(1, len(p)-1)])
                triangles = world[faces]
                lower = triangles[:, :, [0, 2]].min(axis=1)
                upper = triangles[:, :, [0, 2]].max(axis=1)
                inside = np.all(upper >= model_area[0], axis=1) & np.all(lower <= model_area[1], axis=1)
                name = f"{model}:{name}:{prim.GetMetadata('displayName') or ''}"
                for triangle, a, b in zip(triangles[inside], lower[inside], upper[inside]):
                    index = len(vertices)
                    vertices.append(triangle)
                    self.names.append(name)
                    xmin, zmin = np.floor(np.maximum(a, model_area[0]) / CELL).astype(int)
                    xmax, zmax = np.floor(np.minimum(b, model_area[1]) / CELL).astype(int)
                    for x in range(xmin, xmax + 1):
                        for z in range(zmin, zmax + 1):
                            self.cells[x,z].append(index)
        self.triangles = np.array(vertices)
        self.edges = self.triangles[:, 1:] - self.triangles[:, :1]

    def hits(self, start, end):
        start, end = np.asarray(start), np.asarray(end)
        xmin, zmin = np.floor(np.minimum(start, end)[[0, 2]] / CELL).astype(int)
        xmax, zmax = np.floor(np.maximum(start, end)[[0, 2]] / CELL).astype(int)
        ids = np.array(sorted({i for x in range(xmin, xmax + 1) for z in range(zmin, zmax + 1)
                               for i in self.cells.get((x,z), [])}), dtype=int)
        direction = end - start
        a, b = self.edges[ids, 0], self.edges[ids, 1]
        p = np.cross(direction, b)
        determinant = np.sum(p * a, axis=1)
        nonzero = abs(determinant) > 1e-10
        determinant = np.where(nonzero, determinant, 1)
        offset = start - self.triangles[ids, 0]
        u = np.sum(offset * p, axis=1) / determinant
        q = np.cross(offset, a)
        v = q @ direction / determinant
        t = np.sum(b * q, axis=1) / determinant
        good = nonzero & (u >= -1e-7) & (v >= -1e-7) & (u+v <= 1.0000001) & (t >= 0) & (t <= 1)
        return sorted((float(t[i]), self.names[ids[i]]) for i in np.nonzero(good)[0])

    def levels(self, point, top=3, bottom=-3):
        x, z = point
        return [(round(top + t * (bottom-top), 4), name)
                for t, name in self.hits((x, top, z), (x, bottom, z))]


def legacy_controls():
    return read_json(RESOURCES / 'mir.walk.json')


def camera(eye, target, fov):
    return {'eye': eye, 'target': target, 'horizontalFOV': fov}


def mir_floor(scene, xz):
    levels = scene.levels(xz, top=1.55, bottom=-0.18)
    for height, name in levels:
        if any(label in name for label in ('paving', 'gravel', 'asphalt', 'cobbles', 'edging',
                                           'meadow_muted_sage', 'StoneEdge', 'Gravel')):
            return height, name
    raise ValueError(f'No Mir walking surface under {xz}: {levels}')


def mir_controls(data):
    old = [local(point['position'], MIR_ORIGIN) for point in data['points']]
    legacy_steps = {step['pointIndex']: dict(step) for step in data['steps']}
    detours = {
        # On paved plaza, pass south of the decorative model post.
        15: [(-110.8, -62.6), (-102.7, -61.4), (-97.0, -65.0)],
        # Follow the near line of the approach paving on the bank.
        18: [(-50.0, -35.0), (-48.7, -29.0)],
    }
    corridor, steps, old_index = [], {}, {}
    for i, point in enumerate(old):
        corridor.extend(detours.get(i, ()))
        old_index[i] = len(corridor)
        corridor.append(point)
        if i in legacy_steps:
            steps[old_index[i]] = legacy_steps[i]
    steps[old_index[20]].update(title='Под сводом западной башни',
                                instruction='Пройдите под западной башней по мощению во двор.',
                                camera=camera([-26.5, 1.93, -21.5], [-14.8, 0.88, -18.25], 74))
    # Surveyed passage axis, then the open end of the paved walk in the courtyard.
    passage = [[-19.1, -19.43], [-13.13, -17.76]]
    coordinates = corridor + passage + [[-10.7, -17.15]]
    steps[len(coordinates) - 1] = {
        'title': 'Двор Мирского замка',
        'instruction': 'Остановитесь во дворе. К кафе возвращайтесь через ту же западную арку.',
        'camera': camera([-7.5, 3.65, -13.8], [-22.5, 1.25, -20.4], 68),
    }
    coordinates.extend(reversed(passage))
    steps[len(coordinates)] = {
        'title': 'От замка к Красноармейской',
        'instruction': 'Вернитесь по площадке и дорожкам к отмеченному переходу через Красноармейскую.',
        'camera': camera([-91, 89, 25], [-104, 0, -49], 67),
    }
    coordinates.extend(reversed(corridor[old_index[4]:]))
    # Use the same mapped crossing on the return. Then follow the south
    # sidewalk and the mapped service approach to the lower steps.
    steps[len(coordinates) - 1] = {
        'title': 'Ко двору «Мирума»',
        'instruction': 'После перехода идите по тротуару до въезда во двор. Следуйте к нижним ступеням галереи.',
        'camera': camera([-210.0, 14.5, -1.0], [-201.7, 0.3, -9.2], 66),
    }
    coordinates.extend([[-197.7, -10.46], [-200.5, -12.44], [-202.65, -11.15],
                        [-205.3, -9.85], [-207.6, -7.9], [-207.9, -5.7], [-206.57, -4.15]])
    steps[len(coordinates) - 1] = {
        'title': 'Галерея «Мирума»',
        'instruction': 'Маршрут заканчивается у нижних ступеней кафе на Красноармейской, 1А.',
    }
    return np.asarray(coordinates), steps


def dense_points(coordinates):
    points = [coordinates[0]]
    indices = [0]
    for a, b in zip(coordinates, coordinates[1:]):
        count = max(1, math.ceil(np.linalg.norm(b - a) / .55))
        points.extend(a + (b-a)*i/count for i in range(1, count+1))
        indices.append(len(points)-1)
    return np.array(points), indices


def write_checked(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':'))+'\n')
    path.with_suffix('.sha256').write_text(sha(path)+'\n')


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def audit(scene, points, half_width):
    hit_counts = Counter()
    details = []
    for index, (p, q) in enumerate(zip(points, points[1:])):
        delta = q-p
        norm = np.linalg.norm(delta[[0, 2]])
        if norm < 1e-5:
            continue
        lateral = np.array([-delta[2], 0, delta[0]]) / norm
        for width in (-half_width, 0, half_width):
            offset = lateral * width
            for height in (.29, .85, 1.45):
                lift = offset + np.array([0, height, 0])
                for _, name in scene.hits(p+lift, q+lift):
                    hit_counts[name] += 1
                    if len(details) < 36:
                        details.append([index, float(width), height, [round(float(x), 2) for x in p], name])
    return {'segments': len(points)-1, 'obstacleHits': sum(hit_counts.values()), 'hitsByMesh': dict(hit_counts),
            'halfWidthM': half_width, 'testedHeightsAboveLineM': [.29, .85, 1.45], 'examples': details}


def drape(scene, samples):
    widths = np.array([-.48, -.31, 0, .31, .48])
    chord = samples[np.minimum(np.arange(len(samples))+1, len(samples)-1)] - samples[np.maximum(np.arange(len(samples))-1, 0)]
    reversals = np.linalg.norm(chord, axis=1) < .01
    for i in np.flatnonzero(reversals):
        chord[i] = samples[i] - samples[i-1]
    normals = chord[:, [1, 0]] * [-1, 1] / np.linalg.norm(chord, axis=1)[:, None]
    tracks = samples[:, None, :] + widths[None, :, None] * normals[:, None, :]
    levels = np.array([[mir_floor(scene, point)[0] for point in row] for row in tracks])
    correction = np.zeros_like(levels)
    for i, (p, q) in enumerate(zip(tracks, tracks[1:])):
        for t in (.2, .4, .6, .8):
            terrain = np.array([mir_floor(scene, point)[0] for point in (1-t)*p+t*q])
            proposed = (1-t)*levels[i]+t*levels[i+1]
            lift = np.maximum(0, terrain-proposed-.018)
            correction[i] = np.maximum(correction[i],lift)
            correction[i+1] = np.maximum(correction[i+1],lift)
    return tracks, levels + correction + .045


def check_drape(scene, tracks, heights):
    differences = []
    surfaces = Counter()
    for i, (p, q) in enumerate(zip(tracks, tracks[1:])):
        for t in (0, .25, .5, .75):
            for xz, y in zip((1-t)*p+t*q, (1-t)*heights[i]+t*heights[i+1]):
                floor, surface = mir_floor(scene, xz)
                differences.append(y-floor)
                surfaces[surface] += 1
    return {'groundProbes':len(differences), 'groundBelowLineM':[round(float(v),4) for v in (min(differences),max(differences))],
            'surfaceCounts':dict(surfaces),
            'groundClearancePercentile95M':round(float(np.percentile(differences,95)),4),
            'clearancesAbove25cm':int(sum(v > .25 for v in differences))}


def build_mir():
    data = legacy_controls()
    coordinates, steps = mir_controls(data)
    samples, indices = dense_points(coordinates)
    scene = Scene(MIR_MODELS, [samples.min(axis=0)-7, samples.max(axis=0)+7])
    tracks, heights = drape(scene, samples)
    points = np.c_[samples[:,0], heights[:,2], samples[:,1]]
    report = audit(scene, points, .48)
    report.update(check_drape(scene, tracks, heights))
    report['metres'] = round(float(np.linalg.norm(np.diff(samples, axis=0), axis=1).sum()), 2)
    report['controls'] = [{"title": step['title'], 'pointIndex': indices[i],
                           'pointUSD': [round(float(v), 3) for v in points[indices[i]]]} for i, step in sorted(steps.items())]
    data.update(destinationTitle='Западная парковка → замок → «Мирум»', destinationKind='cafeApproach',
                destinationPlaceID='poi.mir.001',
                destinationNote='Во двор ведёт западная арка. Вход в музейную экспозицию расположен отдельно. Прогулка завершается у галереи «Мирума».',
                accessNote='Начало на дорожке у стоянки. На пути есть ступени и обозначенный переход через Красноармейскую.',
                wayIDs=data['wayIDs']+[864483594,864483591,915500666],
                overviewCamera=camera([-117, 238, 108], [-117, 0, -27], 67),
                arrivalCamera=camera([-210.37, 2.195, -10.16], [-205.41, 1.195, -3.31], 51),
                points=[{'position': geodetic(np.array([x,z]), MIR_ORIGIN), 'height': round(float(y), 4),
                         'ribbonEdges': dict(zip(('outlineLeft','fillLeft','fillRight','outlineRight'),
                                                 [round(float(value),4) for value in edge[[0,1,3,4]]]))}
                        for (x,y,z),edge in zip(points,heights)],
                steps=[dict(step, pointIndex=indices[i]) for i,step in sorted(steps.items())])
    path = RESOURCES / 'mir.walk.42.json'
    write_checked(path, data)
    report.update(sha256=sha(path), assets={name:sha(RESOURCES/(name+'.usdz')) for name in MIR_MODELS})
    return report


def bridge_deck_check(scene, points, bridge):
    start = local(bridge['start'], NESVIZH_ORIGIN)
    direction = local(bridge['end'], NESVIZH_ORIGIN) - start
    length = np.linalg.norm(direction)
    lateral = np.array([-direction[1], direction[0]]) / length
    samples, surfaces, misses = [], Counter(), []
    width = 0.79 if bridge['id'] == 385423664 else 1.5
    for x, y, z in points:
        relative = np.array([x,z]) - start
        station = relative @ direction / length
        if not (0.6 < station < length-0.6 and abs(relative @ lateral) < 3):
            continue
        for offset in (0, -width, width):
            spot = (x,z) + lateral * offset
            hits = scene.levels(spot, top=y+0.25, bottom=y-0.6)
            if not hits:
                misses.append([round(float(v),3) for v in (x,y,z,offset)])
                continue
            deck, mesh = hits[0]
            surfaces[mesh] += 1
            samples.append(y-deck)
    return {'id':bridge['id'], 'title':bridge['title'], 'outlineHalfWidthM':width, 'samples':len(samples),
            'deckClearanceM':[round(float(v),5) for v in (min(samples),max(samples))] if samples else [],
            'surfaces':dict(surfaces), 'misses':misses[:12], 'missCount':len(misses)}


def audit_nesvizh():
    path = RESOURCES / 'nesvizh.walk.10.json'
    route = read_json(path)
    plans = []
    for plan in route['plans']:
        plans.append(np.array([[x, p['height'], z] for p in plan['points'] for x,z in [local(p,NESVIZH_ORIGIN)]]))
    all_points = np.vstack(plans)[:,[0,2]]
    scene = Scene(NESVIZH_MODELS, [all_points.min(axis=0)-8, all_points.max(axis=0)+8])
    reports = []
    for plan, points in zip(route['plans'], plans):
        report = audit(scene, points, .50)
        report['cafeID'] = plan['cafeID']
        report['bridges'] = [bridge_deck_check(scene, points, bridge) for bridge in route['bridges']]
        reports.append(report)
    return {'sha256':sha(path), 'assets':{name:sha(RESOURCES/(name+'.usdz')) for name in NESVIZH_MODELS}, 'plans':reports}


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--city', choices=['Mir', 'Nesvizh'])
    args = parser.parse_args()
    for name, run in [('Mir', build_mir), ('Nesvizh', audit_nesvizh)]:
        if args.city not in (None, name):
            continue
        report = run()
        output = ROOT / f'build/scene-42/geometry-{name.lower()}.json'
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(report, ensure_ascii=False, indent=2)+'\n')
        print(output)
        for plan in report.get('plans', [report]):
            assert plan['obstacleHits'] == 0, (name, plan['examples'])
            assert all(bridge['samples'] > 0 and bridge['missCount'] == 0
                       and 0 < bridge['deckClearanceM'][0] <= bridge['deckClearanceM'][1] < .2
                       for bridge in plan.get('bridges', [])), (name, plan.get('bridges'))
