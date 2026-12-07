"""Bake six soft light pools onto the existing Nesvizh causeway paving."""
import ast
import hashlib
import math
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zipfile
import zlib

RESOURCES = Path(__file__).resolve().parents[1] / "App" / "Resources"
# Plafond centres from NesvizhLights.10 / Details / Bulb (east, south).
# The signed offset aims from each existing lamp toward the paving centre.
FIXTURES = [
    (-263.94, 94.22, -1.75),
    (-279.20, 105.96, -1.55),
    (-293.62, 113.94, 1.55),
    (-306.88, 128.44, -1.75),
    (-324.66, 142.28, -1.75),
    (-342.26, 156.33, -1.75),
]
ALONG = (0.787, -0.617)
ACROSS = (0.617, 0.787)
HALF_LENGTH, HALF_WIDTH = 6.0, 2.25


def field(text, key):
    return ast.literal_eval(re.search(rf"\b{key} = (\[.*\])", text)[1])


def paving(directory):
    with zipfile.ZipFile(RESOURCES / "Nesvizh.10.usdz") as archive:
        layer = archive.extract(next(name for name in archive.namelist() if name.endswith(".usdc")), directory)
    scene = directory / "base.usda"
    subprocess.run(["usdcat", layer, "-o", scene], check=True)
    mesh = scene.read_text().split('def Mesh "M055"')[1].split("def Mesh")[0]
    assert 'displayName = "Park gravel"' in mesh
    points = field(mesh, "points")
    counts = field(mesh, "faceVertexCounts")
    indices = field(mesh, "faceVertexIndices")
    start = 0
    for count in counts:
        face = [points[i] for i in indices[start:start + count]]
        start += count
        if (max(p[0] for p in face) >= -351 and min(p[0] for p in face) <= -251
                and max(p[2] for p in face) >= 83 and min(p[2] for p in face) <= 167):
            yield face


def clip(polygon, axis, boundary, direction):
    result = []
    for before, after in zip(polygon[-1:] + polygon[:-1], polygon):
        start = direction * (before[axis] - boundary)
        end = direction * (after[axis] - boundary)
        if (start >= 0) != (end >= 0):
            t = start / (start - end)
            result.append(tuple(a + t * (b - a) for a, b in zip(before, after)))
        if end >= 0:
            result.append(after)
    return result


def light_mesh(road):
    points, faces, uv = [], [], []
    for east, south, inward in FIXTURES:
        cx = east + ACROSS[0] * inward
        cz = south + ACROSS[1] * inward
        count_before = len(faces)
        for face in road:
            polygon = [
                (0.5 + ((x - cx) * ALONG[0] + (z - cz) * ALONG[1]) / (2 * HALF_LENGTH),
                 0.5 + ((x - cx) * ACROSS[0] + (z - cz) * ACROSS[1]) / (2 * HALF_WIDTH),
                 x, y, z)
                for x, y, z in face
            ]
            for axis in range(2):
                polygon = clip(clip(polygon, axis, 0, 1), axis, 1, -1)
            if len(polygon) < 3:
                continue
            index = len(points)
            points.extend((round(x, 5), round(y + 0.031, 5), round(z, 5)) for _, _, x, y, z in polygon)
            uv.extend((round(u, 6), round(v, 6)) for u, v, *_ in polygon)
            faces.extend((index, index + j, index + j + 1) for j in range(1, len(polygon) - 1))
        assert len(faces) > count_before, (east, south)
    return points, faces, uv


def falloff(path):
    size = 64

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            radius = math.hypot(2 * x / (size - 1) - 1, 2 * y / (size - 1) - 1)
            t = min(1, radius)
            alpha = round(231 * (1 - t * t * (3 - 2 * t)) ** 1.5)
            row.extend((255, 255, 255, alpha))
        rows.append(bytes(row))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(b"".join(rows), level=9)) + chunk(b"IEND", b""))


def main():
    with tempfile.TemporaryDirectory(prefix="vieza-causeway-") as scratch:
        directory = Path(scratch)
        points, faces, uv = light_mesh(list(paving(directory)))
        falloff(directory / "causeway-falloff.png")
        path = "/CausewayLights/PoolMaterial"
        source = directory / "causeway.usda"
        source.write_text(f"""#usda 1.0
(
    defaultPrim = "CausewayLights"
    metersPerUnit = 1
    upAxis = "Y"
)

def Xform "CausewayLights"
{{
    def Mesh "LightPools" (prepend apiSchemas = ["MaterialBindingAPI"])
    {{
        uniform bool doubleSided = 1
        uniform token subdivisionScheme = "none"
        int[] faceVertexCounts = {[3] * len(faces)}
        int[] faceVertexIndices = {[index for face in faces for index in face]}
        point3f[] points = {points}
        texCoord2f[] primvars:st = {uv} (interpolation = "vertex")
        rel material:binding = <{path}>
    }}

    def Material "PoolMaterial"
    {{
        token outputs:surface.connect = <{path}/Surface.outputs:surface>
        def Shader "Surface"
        {{
            uniform token info:id = "UsdPreviewSurface"
            color3f inputs:diffuseColor = (0.025, 0.014, 0.007)
            color3f inputs:emissiveColor = (0.48, 0.25, 0.095)
            float inputs:opacity.connect = <{path}/Falloff.outputs:a>
            float inputs:roughness = 0.84
            token outputs:surface
        }}
        def Shader "UV"
        {{
            uniform token info:id = "UsdPrimvarReader_float2"
            string inputs:varname = "st"
            float2 outputs:result
        }}
        def Shader "Falloff"
        {{
            uniform token info:id = "UsdUVTexture"
            asset inputs:file = @causeway-falloff.png@
            token inputs:sourceColorSpace = "raw"
            float2 inputs:st.connect = <{path}/UV.outputs:result>
            token inputs:wrapS = "clamp"
            token inputs:wrapT = "clamp"
            float outputs:a
        }}
    }}
}}
""")
        subprocess.run(["usdcat", source, "-o", directory / "causeway.usdc"], check=True)
        output = RESOURCES / "Nesvizh-causeway-lights-41.usdz"
        subprocess.run(["usdzip", output, "causeway.usdc", "causeway-falloff.png"], cwd=directory, check=True)
        output.chmod(0o644)
        with output.open("rb") as handle:
            output.with_suffix(".sha256").write_text(hashlib.file_digest(handle, "sha256").hexdigest() + "\n")
        print(f"{len(FIXTURES)} fixtures, {len(faces)} paving triangles, {output.name}")


if __name__ == "__main__":
    main()
