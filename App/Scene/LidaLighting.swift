#if VIEZA_LIDA_LIGHT
import Foundation
import RealityKit
import UIKit
import simd

enum LidaPhase: String, CaseIterable, Identifiable {
    case day, sunset, night
    var id: Self { self }

    var title: String {
        switch self {
        case .day: "День"
        case .sunset: "Закат"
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

    var shaderIndex: Float {
        switch self {
        case .day: 0
        case .sunset: 1
        case .night: 2
        }
    }
}

struct LidaLightManifest: Decodable {
    struct PhaseGain: Decodable {
        let sunset: Float
        let night: Float
    }

    let lights: [NightSceneLighting.Fixture]
    let phaseGain: PhaseGain

    static func load() throws -> Self {
        #if VIEZA_LIDA_NIGHT
        let resource = "Lida-10-lights"
        #else
        let resource = "Lida-09-lights"
        #endif
        let bytes = try PackageReader.checkedSceneBytes(name: resource, extension: "json")
        let result = try JSONDecoder().decode(Self.self, from: bytes)
        guard !result.lights.isEmpty, result.lights.allSatisfy(\.isValid),
              Set(result.lights.map(\.id)).count == result.lights.count,
              [result.phaseGain.sunset, result.phaseGain.night].allSatisfy({ $0.isFinite && $0 > 0 })
        else { throw ContentFailure(code: "LIDA_LIGHTS") }
        return result
    }

    func gain(_ phase: LidaPhase) -> Float {
        switch phase {
        case .day: 0
        case .sunset: phaseGain.sunset
        case .night: phaseGain.night
        }
    }
}

@MainActor
final class LidaLighting {
    private let key: DirectionalLight
    private let fill: DirectionalLight
    private let manifest: LidaLightManifest
    private let fixtures: [SpotLight]
    private let lakeLights: [LakeRenderer.ReflectionLight]
    private var skies: [LidaPhase: EnvironmentResource] = [:]
    private var phase: LidaPhase?
    private var activeLights: [Int] = []
    #if VIEZA_LIDA_CONNECTIONS
    private let grillWash = NightSceneLighting.Fixture(
        id: "Grill1323EntranceWash", position: [-64.4, 5.8, 97.0], target: [-58.3, 1.3, 103.1],
        colorSRGB: [1, 0.83, 0.64], intensityLumens: 10_500, radiusMetres: 15,
        innerAngleDegrees: 17, outerAngleDegrees: 56
    ).makeLight()
    #endif
    #if VIEZA_LIDA_NIGHT
    private weak var overlay: Entity?
    #endif

    init(manifest: LidaLightManifest, root: AnchorEntity, key: DirectionalLight, fill: DirectionalLight) {
        self.manifest = manifest
        self.key = key
        self.fill = fill
        fixtures = manifest.lights.map { $0.makeLight() }
        lakeLights = manifest.lights.map(LakeRenderer.ReflectionLight.init)
        for light in fixtures {
            light.isEnabled = false
            root.addChild(light)
        }
        #if VIEZA_LIDA_CONNECTIONS
        grillWash.isEnabled = false
        root.addChild(grillWash)
        #endif
    }

    #if VIEZA_LIDA_NIGHT
    func attachOverlay(_ overlay: Entity, to root: AnchorEntity) {
        root.addChild(overlay)
        self.overlay = overlay
    }
    #endif

    func update(_ phase: LidaPhase, shore: Bool, orbit: NesvizhOrbit, in view: ARView, water: LakeRenderer?,
                grillFocus: Bool = false) {
        #if VIEZA_LIDA_CONNECTIONS
        let showGrill = phase == .night && grillFocus
        grillWash.isEnabled = showGrill
        let limit = showGrill ? 5 : 6
        #else
        let limit = 6
        #endif
        let selected = lightIndices(phase, shore: shore, orbit: orbit, limit: limit)
        let gain = manifest.gain(phase)
        if phase != self.phase {
            applyEnvironment(phase, to: view)
            #if VIEZA_LIDA_NIGHT
            overlay?.isEnabled = phase != .day
            overlay?.components.set(OpacityComponent(opacity: min(gain, 1)))
            #endif
        }
        if phase != self.phase || selected != activeLights {
            let active = Set(selected)
            for (index, light) in fixtures.enumerated() {
                let fixture = manifest.lights[index]
                // Calibrate the authored lamps for the atlas materials and RealityKit exposure.
                let exposureScale: Float = isCastle(fixture) ? 18 : 12
                light.isEnabled = active.contains(index)
                light.light.intensity = fixture.intensityLumens * gain * exposureScale
            }
            activeLights = selected
            water?.setLighting(phase: phase.shaderIndex, gain: gain, fixtures: selected.map { lakeLights[$0] })
        }
        self.phase = phase
    }

    private func lightIndices(_ phase: LidaPhase, shore: Bool, orbit: NesvizhOrbit, limit: Int) -> [Int] {
        guard phase != .day else { return [] }
        let wide = orbit.distance > 300
        let fixtures = manifest.lights
        let ranked = fixtures.indices.sorted { lhs, rhs in
            priority(fixtures[lhs], shore: shore, orbit: orbit) < priority(fixtures[rhs], shore: shore, orbit: orbit)
        }
        guard wide || shore else { return ranked.prefix(limit).sorted() }
        let castle = ranked.filter { isCastle(fixtures[$0]) }
        let street = ranked.filter { !isCastle(fixtures[$0]) }
        let main = Array(castle.prefix(shore ? 6 : 4))
        return (main + Array(street.prefix(limit - main.count))).sorted()
    }

    private func isCastle(_ fixture: NightSceneLighting.Fixture) -> Bool {
        let p = fixture.target
        return abs(p[0] + 7) < 57 && abs(p[2]) < 50 && p[1] > 3
    }

    private func priority(_ fixture: NightSceneLighting.Fixture, shore: Bool, orbit: NesvizhOrbit) -> Float {
        let p = fixture.target
        let subject = SIMD3(p[0], p[1], p[2])
        let distance = simd_distance(subject, orbit.target)
        if shore { return distance - 1.6 * p[2] }
        if orbit.distance > 300 {
            let towardCamera = SIMD3(sin(orbit.azimuth), 0, cos(orbit.azimuth))
            return distance - 1.3 * simd_dot(subject, towardCamera)
        }
        return distance
    }

    private func applyEnvironment(_ phase: LidaPhase, to view: ARView) {
        let rgb: (UIColor, UIColor)
        let intensity: (Float, Float)
        let direction: SIMD3<Float>
        switch phase {
        case .day:
            rgb = (UIColor(red: 1, green: 0.92, blue: 0.81, alpha: 1), UIColor(red: 0.80, green: 0.91, blue: 1, alpha: 1))
            intensity = (2_900, 420)
            direction = [-0.70, 0.82, 0.43]
            view.environment.background = .color(UIColor(red: 0.59, green: 0.64, blue: 0.655, alpha: 1))
            view.environment.lighting.resource = nil
            view.environment.lighting.intensityExponent = 0
        case .sunset:
            rgb = (UIColor(red: 1, green: 0.70, blue: 0.49, alpha: 1), UIColor(red: 0.62, green: 0.72, blue: 1, alpha: 1))
            intensity = (680, 380)
            direction = [-0.88, 0.35, 0.48]
            setSky(.sunset, phase: phase, fallback: UIColor(red: 0.49, green: 0.43, blue: 0.54, alpha: 1), in: view)
        case .night:
            rgb = (UIColor(red: 0.57, green: 0.69, blue: 1, alpha: 1), UIColor(red: 0.69, green: 0.78, blue: 1, alpha: 1))
            intensity = (240, 215)
            direction = [-0.46, 0.9, 0.41]
            setSky(.night, phase: phase, fallback: UIColor(red: 0.095, green: 0.135, blue: 0.22, alpha: 1), in: view)
        }
        key.light.color = rgb.0
        key.light.intensity = intensity.0
        key.look(at: .zero, from: direction, relativeTo: nil)
        fill.light.color = rgb.1
        fill.light.intensity = intensity.1
    }

    private func setSky(_ time: MirTimeOfDay, phase: LidaPhase, fallback: UIColor, in view: ARView) {
        if skies[phase] == nil { skies[phase] = MirSky.environment(for: time, brighterNight: true) }
        if let sky = skies[phase] {
            view.environment.background = .skybox(sky)
            view.environment.lighting.resource = sky
            view.environment.lighting.intensityExponent = phase == .night ? -1.4 : -1.05
        } else {
            view.environment.background = .color(fallback)
            view.environment.lighting.resource = nil
        }
    }
}
#endif
