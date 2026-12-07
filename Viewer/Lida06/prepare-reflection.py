"""Extract castle triangles and linear material colours from the delivered USDZ."""
import argparse
import struct
from pathlib import Path

from pxr import Usd, UsdGeom, UsdShade

parser = argparse.ArgumentParser()
parser.add_argument("scene")
parser.add_argument("out", type=Path)
args = parser.parse_args()
stage = Usd.Stage.Open(args.scene)
assert stage and UsdGeom.GetStageUpAxis(stage) == "Y"
cache = UsdGeom.XformCache()
data = bytearray()
for prim in stage.Traverse():
    if not prim.IsA(UsdGeom.Mesh) or prim.GetName() == "WaterSurface":
        continue
    mesh = UsdGeom.Mesh(prim)
    transform = cache.GetLocalToWorldTransform(prim)
    vertices = [transform.Transform(p) for p in mesh.GetPointsAttr().Get()]
    material, _ = UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()
    colour = (0.32, 0.27, 0.19)
    if material:
        shader, _, _ = material.ComputeSurfaceSource()
        if shader:
            diffuse = shader.GetInput("diffuseColor")
            if diffuse and diffuse.Get() is not None:
                colour = diffuse.Get()
    start = 0
    indices = mesh.GetFaceVertexIndicesAttr().Get()
    for count in mesh.GetFaceVertexCountsAttr().Get():
        face = indices[start:start + count]
        start += count
        for i in range(1, count - 1):
            triangle = [vertices[j] for j in (face[0], face[i], face[i + 1])]
            x, y, z = (sum(v[k] for v in triangle) / 3 for k in range(3))
            if -59 < x < 51 and -51 < z < 53 and y > 2.6:
                normal = (triangle[1] - triangle[0]).GetCross(triangle[2] - triangle[0]).GetNormalized()
                light = 0.62 + 0.38 * abs(normal[1])
                for vertex in triangle:
                    data.extend(struct.pack("<8f", *vertex, 1, *(c * light for c in colour), 1))
assert data
args.out.write_bytes(data)
print(f"Castle reflection: {len(data) // 96} triangles")
