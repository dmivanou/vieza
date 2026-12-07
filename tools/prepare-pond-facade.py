"""Bake the accepted south-facade light map into an elevation for water reflections.

Run with Blender in background mode. The elevation spans E −48…76 and U 0…27
metres. The runtime samples the map by intersecting the reflected ray with
the approximate south wall plane.
"""
from pathlib import Path

import bpy
import numpy as np
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[1]
LIGHTING = ROOT / "blender/iteration-3/night-lighting"
OUTPUT = ROOT / "App/Resources/Mir-pond-maps/pond-facade.png"

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=str(LIGHTING / "Mir-night-overlay.usdz"), import_materials=False)
source = next(
    entity for entity in bpy.context.scene.objects
    if entity.type == "MESH" and entity.name.startswith("FacadeWash")
)
mesh = source.data
mesh.calc_loop_triangles()
uv = mesh.uv_layers.active.data
vertices = [source.matrix_world @ vertex.co for vertex in mesh.vertices]
triangles = [tuple(triangle.vertices) for triangle in mesh.loop_triangles]
coordinates = [tuple(uv[i].uv.copy() for i in triangle.loops) for triangle in mesh.loop_triangles]
tree = BVHTree.FromPolygons(vertices, triangles, all_triangles=True)

atlas = bpy.data.images.load(str(LIGHTING / "facade-wash.png"))
pixels = np.empty(len(atlas.pixels), np.float32)
atlas.pixels.foreach_get(pixels)
texture = pixels.reshape(atlas.size[1], atlas.size[0], 4)
width, height = 512, 128
elevation = np.zeros((height, width, 4), dtype=np.float32)
elevation[:, :, 3] = 1

for row in range(height):
    up = (row + 0.5) * 27 / height
    for column in range(width):
        east = (column + 0.5) * 124 / width - 48
        hit, normal, index, _ = tree.ray_cast((east, -80, up), (0, 1, 0), 150)
        if hit is None or normal.y > -0.16:
            continue
        a, b, c = (vertices[i] for i in triangles[index])
        first, second, offset = b - a, c - a, hit - a
        ff, fs, ss = first.dot(first), first.dot(second), second.dot(second)
        determinant = ff * ss - fs * fs
        if determinant <= 1e-10:
            continue
        t = (offset.dot(first) * ss - offset.dot(second) * fs) / determinant
        s = (offset.dot(second) * ff - offset.dot(first) * fs) / determinant
        a, b, c = coordinates[index]
        st = a * (1 - t - s) + b * t + c * s
        u = min(atlas.size[0] - 1, max(0, int(st.x * atlas.size[0])))
        v = min(atlas.size[1] - 1, max(0, int(st.y * atlas.size[1])))
        sample = texture[v, u]
        elevation[row, column, :3] = sample[:3] * sample[3]

assert np.count_nonzero(np.max(elevation[:, :, :3], axis=2) > 0.03) > 10_000
OUTPUT.parent.mkdir(parents=True, exist_ok=True)
result = bpy.data.images.new("Mir-pond-facade", width=width, height=height, alpha=False)
result.pixels.foreach_set(elevation.ravel())
result.filepath_raw = str(OUTPUT)
result.file_format = "PNG"
result.save()
print(f"Baked {OUTPUT.name} ({width} × {height})")
