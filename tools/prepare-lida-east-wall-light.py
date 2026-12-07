"""Bake the eastern curtain lighting once for the visible wall and reflected masonry."""

import argparse
from collections import Counter
import hashlib
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
from zipfile import ZipFile, ZipInfo

import numpy as np


ROOT = Path(__file__).resolve().parents[1]
BUNDLE = ROOT / "App/Resources"
BUILD = ROOT / "build/lida-19"
STEM = "Lida-19-east-wall"
ATLAS = "EastWall.png"
WIDTH, HEIGHT = 1024, 256


def smoothstep(low, high, value):
    x = np.clip((value - low) / (high - low), 0, 1)
    return x * x * (3 - 2 * x)


def strength(y, z):
    corner = 0.91 * smoothstep(-7, 27, z)
    corner_height = (0.70 + 0.30 * np.exp(-((y - 8.0) / 5.5) ** 2)) * (
        1 - 0.58 * smoothstep(11.5, 16.65, y)
    )
    # Broaden the pool beside the north tower along the lower stone courses.
    # Above that shallow bridge the returns from both towers stay separated.
    tower = 0.43 * smoothstep(-32, -25, z) * (1 - smoothstep(-22, -5, z))
    tower_height = smoothstep(2.2, 4.0, y) * (1 - 0.86 * smoothstep(7.0, 13.6, y))
    bridge = 0.15 * smoothstep(-27, -12, z) * (1 - smoothstep(-5, 13, z))
    bridge_height = np.exp(-((y - 5.35) / 3.05) ** 2)
    return corner * corner_height + tower * tower_height + bridge * bridge_height


def rasterize(points, mapping, old_uv, materials, textures):
    from PIL import Image, ImageFilter

    atlas = np.zeros((HEIGHT, WIDTH, 4), np.uint8)
    for triangle, uv, source, material in zip(points, mapping, old_uv, materials):
        pixel = uv * [WIDTH, -HEIGHT] + [0, HEIGHT]
        x0, y0 = np.maximum(0, np.floor(pixel.min(0) - 1).astype(int))
        x1, y1 = np.minimum([WIDTH, HEIGHT], np.ceil(pixel.max(0) + 1).astype(int))
        basis = np.column_stack((pixel[1] - pixel[0], pixel[2] - pixel[0]))
        if abs(np.linalg.det(basis)) < 1e-8:
            continue
        y, x = np.mgrid[y0:y1, x0:x1]
        weights = (np.stack([x + .5, y + .5], axis=-1) - pixel[0]) @ np.linalg.inv(basis).T
        u, v = weights.transpose(2, 0, 1)
        covered = (u >= -.003) & (v >= -.003) & (u + v <= 1.003)
        world = triangle[0] + weights @ (triangle[1:] - triangle[0])
        tex_uv = (source[0] + weights @ (source[1:] - source[0])) % 1
        original = textures[material]
        height, width = original.shape[:2]
        rgb = original[((1 - tex_uv[:, :, 1]) * height).astype(int) % height,
                       (tex_uv[:, :, 0] * width).astype(int) % width]
        grain = np.clip(rgb @ [.34, .51, .15] / (0.39 if material == "Fieldstone" else 0.32), .40, 1.28)
        color = np.array([231, 177, 106] if material == "Fieldstone" else [220, 156, 92])
        alpha = np.clip(174 * strength(world[:, :, 1], world[:, :, 2]), 0, 255)
        pixels = np.dstack([np.clip(color * grain[..., None] ** .65, 0, 255), alpha])
        atlas[y0:y1, x0:x1][covered] = pixels[covered].astype(np.uint8)
    # Bleed by one texel at geometry boundaries to preserve the filtered edge.
    img = Image.fromarray(atlas)
    expanded = np.asarray(img.filter(ImageFilter.MaxFilter(3))).copy()
    expanded[atlas[:, :, 3] > 0] = atlas[atlas[:, :, 3] > 0]
    data = io.BytesIO()
    Image.fromarray(expanded).save(data, format="PNG")
    return data.getvalue()


def add_wash(stage, positions, uvs):
    from pxr import Gf, Sdf, UsdGeom, UsdShade, Vt

    root = UsdGeom.Xform.Define(stage, "/LidaEastWall19")
    stage.SetDefaultPrim(root.GetPrim())
    UsdGeom.SetStageMetersPerUnit(stage, 1)
    UsdGeom.SetStageUpAxis(stage, "Y")
    mesh = UsdGeom.Mesh.Define(stage, "/LidaEastWall19/EastWallWash")
    points = Vt.Vec3fArray.FromNumpy(np.asarray(positions, dtype="float32").reshape(-1, 3))
    mesh.CreatePointsAttr(points)
    mesh.CreateExtentAttr(UsdGeom.PointBased.ComputeExtent(points))
    mesh.CreateFaceVertexCountsAttr([3] * (len(points) // 3))
    mesh.CreateFaceVertexIndicesAttr(list(range(len(points))))
    mesh.CreateSubdivisionSchemeAttr("none")
    mesh.CreateDoubleSidedAttr(True)
    UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, "vertex").Set(
        Vt.Vec2fArray.FromNumpy(np.asarray(uvs, dtype="float32").reshape(-1, 2)))
    material = UsdShade.Material.Define(stage, "/LidaEastWall19/Looks/Light")
    surface = UsdShade.Shader.Define(stage, str(material.GetPath()) + "/Surface")
    surface.CreateIdAttr("UsdPreviewSurface")
    surface.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(0))
    reader = UsdShade.Shader.Define(stage, str(material.GetPath()) + "/UV")
    reader.CreateIdAttr("UsdPrimvarReader_float2")
    reader.CreateInput("varname", Sdf.ValueTypeNames.String).Set("st")
    texture = UsdShade.Shader.Define(stage, str(material.GetPath()) + "/Texture")
    texture.CreateIdAttr("UsdUVTexture")
    texture.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(Sdf.AssetPath(ATLAS))
    texture.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("sRGB")
    texture.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(
        reader.CreateOutput("result", Sdf.ValueTypeNames.Float2))
    surface.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(
        texture.CreateOutput("rgb", Sdf.ValueTypeNames.Float3))
    surface.CreateInput("opacity", Sdf.ValueTypeNames.Float).ConnectToSource(
        texture.CreateOutput("a", Sdf.ValueTypeNames.Float))
    material.CreateSurfaceOutput().ConnectToSource(surface.CreateOutput("surface", Sdf.ValueTypeNames.Token))
    UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(material)


def main():
    from pxr import Usd, UsdGeom

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, default=BUILD / "east-wall-light-check.json")
    args = parser.parse_args()
    baseline = json.loads((ROOT / "build/lida-18/READY.json").read_text())
    assert baseline["revision"] == "55-lida-church-square-r2"
    source = BUNDLE / "LidaAtlas.usdz"
    assert hashlib.sha256(source.read_bytes()).hexdigest() == baseline["assetSHA256"]
    source_stage = Usd.Stage.Open(str(source))
    positions, uvs, old_uv, colors, originals = [], [], [], [], []
    # Exterior curtain indices verified against the accepted atlas hash. The
    # fieldstone list omits the narrow opening and its inset reveal triangles.
    curtain = [("M003", "Fieldstone", range(206, 265)), ("M006", "Brick", range(118, 124))]
    for name, material, faces in curtain:
        mesh = UsdGeom.Mesh.Get(source_stage, "/Lida/Geometry/Castle/" + name)
        points = np.asarray(mesh.GetPointsAttr().Get())
        triangles = points[np.asarray(mesh.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)]
        material_uv = np.asarray(UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st").ComputeFlattened()).reshape(-1, 3, 2)
        for index in faces:
            triangle = triangles[index]
            normal = np.cross(triangle[1] - triangle[0], triangle[2] - triangle[0])
            length = np.linalg.norm(normal)
            if length < .001:
                continue
            normal /= length
            if normal[0] <= .95 or triangle[:, 0].min() <= 34:
                continue
            assert triangle[:, 1].min() >= 2.59 and triangle[:, 1].max() <= 16.61
            assert triangle[:, 2].min() >= -31.60 and triangle[:, 2].max() <= 36.24
            originals.append(triangle)
            positions.append(triangle + .025 * normal)
            uvs.append(np.column_stack(((triangle[:, 2] + 33) / 71, (triangle[:, 1] - 1.5) / 16)))
            old_uv.append(material_uv[index])
            colors.append(material)

    def key(triangle):
        return tuple(sorted(tuple(np.round(vertex, 4)) for vertex in triangle))
    reflection_path = BUNDLE / "Lida-15-reflection.bin"
    reflected = np.frombuffer(reflection_path.read_bytes(), dtype="<f4").reshape(-1, 3, 8)[:, :, :3]
    reflected_keys = Counter(key(triangle) for triangle in reflected)
    assert all(reflected_keys[key(triangle)] for triangle in originals)
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        np.savez(work / "triangles.npz", points=positions, mapping=uvs, old_uv=old_uv, materials=colors)
        raster_python = Path.home() / ".cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3"
        subprocess.run([raster_python, __file__, "--paint", work], check=True)
        atlas = (work / ATLAS).read_bytes()
        usd = work / "EastWall.usdc"
        stage = Usd.Stage.CreateNew(str(usd))
        add_wash(stage, positions, uvs)
        stage.GetRootLayer().Save()
        destination = BUNDLE / (STEM + ".usdz")
        with ZipFile(destination, "w") as archive:
            for name, data in ((usd.name, usd.read_bytes()), (ATLAS, atlas)):
                entry = ZipInfo(name)
                size = (-(archive.fp.tell() + 34 + len(name))) % 64
                entry.extra = struct.pack("<HH", 0x1986, size) + bytes(size)
                archive.writestr(entry, data)
    atlas_path = BUNDLE / (STEM + "-atlas.dat")
    atlas_path.write_bytes(atlas)
    vertices_path = BUNDLE / (STEM + "-masonry.bin")
    vertices_path.write_bytes(b"".join(struct.pack("<8f", *vertex, 1, *uv, 0, 0)
                                      for group, mapping in zip(positions, uvs)
                                      for vertex, uv in zip(group, mapping)))
    digests = {}
    for file in (destination, atlas_path, vertices_path):
        digests[file.name] = hashlib.sha256(file.read_bytes()).hexdigest()
        file.with_suffix(".sha256").write_text(digests[file.name] + "\n")
    assert strength(5.5, -13) > strength(12, -13) and strength(8, -9) < .17 and strength(8, 23) > .5
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({
        "sourceAtlasSHA256": baseline["assetSHA256"],
        "triangles": len(positions), "meshOffsetM": .025,
        "reflectionSourceTrianglesMatched": len(originals),
        "heightRangeM": [float(np.min(positions, axis=(0, 1))[1]), float(np.max(positions, axis=(0, 1))[1])],
        "strengthAtHeight8MByZ": {str(z): round(float(strength(8, z)), 4) for z in (-28, -20, -15, -9, 0, 8, 17, 27, 36)},
        "strengthAtHeight12MByZ": {str(z): round(float(strength(12, z)), 4) for z in (-28, -20, -15, -9, 0, 8, 17, 27, 36)},
        "sha256": digests,
    }, indent=2) + "\n")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--paint"]:
        from PIL import Image

        work = Path(sys.argv[2])
        with ZipFile(BUNDLE / "LidaAtlas.usdz") as archive:
            textures = {name: np.asarray(Image.open(io.BytesIO(archive.read("textures/" + name + "Color.png")))
                                         .convert("RGB"), dtype=float) / 255 for name in ("Brick", "Fieldstone")}
        with np.load(work / "triangles.npz") as geometry:
            (work / ATLAS).write_bytes(rasterize(**geometry, textures=textures))
    else:
        main()
