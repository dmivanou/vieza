import RealityKit
import UIKit
import simd

enum NesvizhTimeOfDay: String, CaseIterable, Identifiable {
    case day, sunset, night

    var id: Self { self }

    var title: String {
        switch self {
        case .day: "День"
        case .sunset: "Вечер"
        case .night: "Ночь"
        }
    }

    var symbol: String {
        switch self {
        case .day: "sun.max"
        case .sunset: "sunset"
        case .night: "moon.stars"
        }
    }

    var localLightOpacity: Float {
        switch self {
        case .day: 0
        case .sunset: 0.58
        case .night: 1
        }
    }
}

@MainActor
final class NesvizhLighting {
    let local: Entity
    private let key = DirectionalLight()
    private let fill = DirectionalLight()
    private let monumentFill: DirectionalLight?
    private var approachLights: [(light: SpotLight, lumens: Float)] = []
    private var skies: [NesvizhTimeOfDay: EnvironmentResource] = [:]
    private var applied: NesvizhTimeOfDay?
    private var backdropIncludesHorizon = false
    private let usesBaseBackdrop: Bool

    init(local: Entity, root: AnchorEntity, usesBaseBackdrop: Bool) {
        self.local = local
        self.usesBaseBackdrop = usesBaseBackdrop
        root.addChild(local)
        root.addChild(key)
        root.addChild(fill)
        if SceneAtmosphere.isEnabled {
            approachLights = Self.makeApproachLights()
            for fixture in approachLights { root.addChild(fixture.light) }
        }
        if NesvizhMap.usesLandmarks {
            let bounce = DirectionalLight()
            bounce.light.color = UIColor(red: 0.77, green: 0.84, blue: 1, alpha: 1)
            bounce.light.intensity = 500
            bounce.isEnabled = false
            root.addChild(bounce)
            monumentFill = bounce
        } else {
            monumentFill = nil
        }
    }

    func update(_ phase: NesvizhTimeOfDay, orbit: NesvizhOrbit, focusesMonument: Bool, includesHorizon: Bool, view: ARView) {
        let fillsMonument = phase == .night && focusesMonument
        updateApproachLights(phase: phase, orbit: orbit)
        monumentFill?.isEnabled = fillsMonument
        if fillsMonument {
            let offset = orbit.distance * (orbit.right * 0.20 + SIMD3<Float>(0, 0.25, 0))
            monumentFill?.look(at: orbit.target, from: orbit.eye + offset, relativeTo: nil)
        }
        let palette = Palette(phase)
        if phase == .night {
            // Keep streets and shorelines legible at the size of the whole miniature.
            let t = min(1, max(0, (orbit.distance - 240) / 550))
            let overview = t * t * (3 - 2 * t)
            key.light.intensity = palette.keyIntensity + 185 * overview
            fill.light.intensity = palette.fillIntensity + 235 * overview
        }
        guard applied != phase || backdropIncludesHorizon != includesHorizon else { return }
        applied = phase
        backdropIncludesHorizon = includesHorizon
        if skies[phase] == nil, let image = palette.panorama() {
            skies[phase] = try? EnvironmentResource(equirectangular: image, withName: "nesvizh-\(phase.rawValue)")
        }
        if let sky = skies[phase] {
            view.environment.background = .skybox(sky)
            view.environment.lighting.resource = sky
            view.environment.lighting.intensityExponent = palette.environment
        } else {
            view.environment.background = .color(Self.color(palette.horizon / 255))
        }
        if usesBaseBackdrop && !includesHorizon {
            let backdrop: SIMD3<Float> = switch phase {
            case .day: [0.74, 0.77, 0.73]
            case .sunset: [0.48, 0.45, 0.48]
            case .night: [0.12, 0.16, 0.20]
            }
            view.environment.background = .color(Self.color(backdrop))
        }
        key.light.color = Self.color(palette.keyColor)
        key.look(at: .zero, from: palette.keyDirection, relativeTo: nil)
        fill.light.color = Self.color(palette.fillColor)
        fill.look(at: .zero, from: palette.fillDirection, relativeTo: nil)
        if phase != .night {
            key.light.intensity = palette.keyIntensity
            fill.light.intensity = palette.fillIntensity
        }
        local.components.set(OpacityComponent(opacity: phase.localLightOpacity))
        local.isEnabled = phase != .day
    }

    private func updateApproachLights(phase: NesvizhTimeOfDay, orbit: NesvizhOrbit) {
        guard !approachLights.isEmpty else { return }
        let wide = orbit.distance >= 650
        let selection = wide ? [0, 2, 3, 4, 5] : Array(approachLights.indices.sorted {
            simd_distance_squared(approachLights[$0].light.position, orbit.target)
                < simd_distance_squared(approachLights[$1].light.position, orbit.target)
        }.prefix(5))
        let gain: Float = phase == .sunset ? 0.34 : 1
        for (index, fixture) in approachLights.enumerated() {
            fixture.light.isEnabled = phase != .day && selection.contains(index)
            fixture.light.light.intensity = fixture.lumens * gain
        }
    }

    private static func makeApproachLights() -> [(SpotLight, Float)] {
        // Bridge alignments use the refined water masks. Palace and market positions
        // use the catalogue anchors in the mobile scene's east/up/south metre grid.
        let fixtures: [(String, SIMD3<Float>, SIMD3<Float>, Float, Float)] = [
            ("Dam approach", [-307, 5, 98], [-279, 0, 116], 12600, 58),
            ("Dam path", [-163, 8, 65], [-129, 0, 53], 11600, 61),
            ("Palace bridge", [-76, 7, -48], [-41, 0, -42], 14500, 62),
            ("Palace entry", [25, 5, 34], [50, 8, 12], 20800, 64),
            ("Town hall", [-701, 5, 440], [-678, 10, 414], 18300, 65),
            ("Market street", [-754, 7, 438], [-715, 1, 423], 10400, 65),
            ("Church approach", [-522, 7, 264], [-506, 1, 233], 12800, 62),
        ]
        return fixtures.map { name, source, target, lumens, radius in
            let spot = SpotLight()
            spot.name = name
            spot.light.color = UIColor(red: 1, green: 0.79, blue: 0.56, alpha: 1)
            spot.light.attenuationRadius = radius
            spot.light.innerAngleInDegrees = 23
            spot.light.outerAngleInDegrees = 50
            spot.shadow = nil
            spot.look(at: target, from: source, relativeTo: nil)
            spot.isEnabled = false
            return (spot, lumens)
        }
    }

    private static func color(_ rgb: SIMD3<Float>) -> UIColor {
        UIColor(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1)
    }

    private struct Palette {
        let zenith, horizon, ground: SIMD3<Float>
        let warmHorizon: SIMD3<Float>
        let keyDirection, fillDirection, keyColor, fillColor: SIMD3<Float>
        let keyIntensity, fillIntensity, environment: Float

        init(_ phase: NesvizhTimeOfDay) {
            switch phase {
            case .day:
                (zenith, horizon, ground) = ([123, 167, 207], [196, 217, 226], [157, 158, 129])
                warmHorizon = .zero
                (keyDirection, fillDirection) = ([-250, 380, 210], [180, 115, -110])
                (keyColor, fillColor) = ([1, 0.95, 0.86], [0.75, 0.87, 1])
                (keyIntensity, fillIntensity, environment) = (1350, 260, -0.8)
            case .sunset:
                (zenith, horizon, ground) = ([74, 100, 162], [172, 133, 151], [86, 88, 105])
                warmHorizon = [65, 31, -43]
                (keyDirection, fillDirection) = ([-340, 74, 122], [115, 210, -155])
                (keyColor, fillColor) = ([1, 0.66, 0.41], [0.58, 0.72, 1])
                (keyIntensity, fillIntensity, environment) = (980, 205, -1.05)
            case .night:
                (zenith, horizon, ground) = ([16, 25, 53], [53, 71, 103], [39, 50, 72])
                warmHorizon = .zero
                (keyDirection, fillDirection) = ([160, 265, -220], [-220, 105, 120])
                (keyColor, fillColor) = ([0.62, 0.74, 1], [0.76, 0.80, 0.98])
                (keyIntensity, fillIntensity, environment) = (385, 180, -0.55)
            }
        }

        func panorama() -> CGImage? {
            let width = 256
            let height = width / 2
            var bytes = [UInt8]()
            bytes.reserveCapacity(width * height * 4)
            for y in 0..<height {
                let latitude = 2 * Float(y) / Float(height - 1) - 1
                let t = min(1, abs(latitude) * 1.6)
                let blend = t * t * (3 - 2 * t)
                for x in 0..<width {
                    let azimuth = 2 * .pi * Float(x) / Float(width)
                    let west = max(0, cos(azimuth - 2.2))
                    let localHorizon = horizon + warmHorizon * west * west
                    let rgb = simd_mix(localHorizon, latitude < 0 ? zenith : ground,
                                       SIMD3<Float>(repeating: blend))
                    bytes.append(contentsOf: [UInt8(clamping: Int(rgb.x)), UInt8(clamping: Int(rgb.y)),
                                              UInt8(clamping: Int(rgb.z)), 255])
                }
            }
            guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                  let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: width * 4, space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true,
                           intent: .defaultIntent)
        }
    }
}
