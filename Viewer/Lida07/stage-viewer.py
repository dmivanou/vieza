"""Generate the 07-specific shell using the unchanged 06 Swift implementation."""
import shutil
import sys
from pathlib import Path

base, out = map(Path, sys.argv[1:])
out.mkdir(parents=True, exist_ok=True)

def adapt(file, pairs):
    data = (base / file).read_text()
    for old, new in pairs:
        if data.count(old) != 1:
            raise ValueError(f"{file}: expected one occurrence of {old!r}")
        data = data.replace(old, new, 1)
    (out / file).write_text(data)

for file in ("LakeRenderer.swift", "SceneData.swift", "project.rb"):
    shutil.copyfile(base / file, out / file)

adapt("ViewerApp.swift", [
    ('Text("Лида 06")', 'Text("Лида 07")'),
])
adapt("SceneSurface.swift", [
    ('ViewerError.file("Lida-06", "usdz")', 'ViewerError.file("Lida-07", "usdz")'),
    ('    private let launchTime', '''    private let sunlight = DirectionalLight()
    private let matchShadow06 = ProcessInfo.processInfo.arguments.contains("--match-shadow-06")
    private var shadowDistance: Float = 165
    private let launchTime'''),
    ('        let sunlight = DirectionalLight()\n', ''),
    ('        self.pose = pose\n', '''        self.pose = pose
        let monument = viewer.data?.cameras[Viewpoint.monument.rawValue]?.pose
        let usesNearShadow = !matchShadow06 && pose.eye == monument?.eye && pose.target == monument?.target
        let distance: Float = usesNearShadow ? 50 : 165
        if shadowDistance != distance {
            sunlight.shadow = .init(shadowProjection: .automatic(maximumDistance: distance), depthBias: 1)
            shadowDistance = distance
        }
'''),
    ('                "sunlightLux": sunlightLux,',
     '                "sunlightLux": sunlightLux,\n                "shadowDistanceM": shadowDistance,'),
])
