import RealityKit
import UIKit
import simd

enum MirTimeOfDay: String, CaseIterable, Identifiable {
    case day, sunset, night

    var id: Self { self }
    var title: String {
        switch self {
        case .day: "День"
        case .sunset: "Закат"
        case .night: "Ночь"
        }
    }

    var background: UIColor {
        switch self {
        case .day: UIColor(red: 0.70, green: 0.76, blue: 0.62, alpha: 1)
        case .sunset: UIColor(red: 0.57, green: 0.46, blue: 0.47, alpha: 1)
        case .night: UIColor(red: 0.06, green: 0.085, blue: 0.16, alpha: 1)
        }
    }

    var skyIntensity: Float {
        switch self {
        case .day: 0
        case .sunset: -0.15
        case .night: -0.20
        }
    }
}

@MainActor
struct NightSceneLighting {
    private struct Manifest: Decodable {
        let lights: [Fixture]
    }

    struct Fixture: Decodable {
        let id: String
        let position: [Float]
        let target: [Float]
        let colorSRGB: [Float]
        let intensityLumens: Float
        let radiusMetres: Float
        let innerAngleDegrees: Float
        let outerAngleDegrees: Float

        var isValid: Bool {
            [position, target, colorSRGB].allSatisfy { $0.count == 3 && $0.allSatisfy(\.isFinite) }
                && position != target && colorSRGB.allSatisfy { (0...1).contains($0) }
                && intensityLumens.isFinite && intensityLumens > 0
                && radiusMetres.isFinite && radiusMetres > 0
                && innerAngleDegrees >= 0 && outerAngleDegrees > innerAngleDegrees
                && outerAngleDegrees <= 90
        }

        @MainActor func makeLight() -> SpotLight {
            let fixture = SpotLight()
            fixture.name = id
            fixture.light.color = UIColor(red: CGFloat(colorSRGB[0]), green: CGFloat(colorSRGB[1]),
                                          blue: CGFloat(colorSRGB[2]), alpha: 1)
            fixture.light.intensity = intensityLumens
            fixture.light.attenuationRadius = radiusMetres
            fixture.light.innerAngleInDegrees = innerAngleDegrees
            fixture.light.outerAngleInDegrees = outerAngleDegrees
            fixture.shadow = nil
            let source = SIMD3(position[0], position[1], position[2])
            let aim = SIMD3(target[0], target[1], target[2])
            let up = abs(simd_normalize(aim - source).y) > 0.98 ? SIMD3<Float>(0, 0, 1) : SIMD3<Float>(0, 1, 0)
            fixture.look(at: aim, from: source, upVector: up, relativeTo: nil)
            return fixture
        }
    }

    let overlay: Entity
    let fixtures: [Fixture]

    static func fixtures(named name: String) async throws -> [Fixture] {
        let manifest = try await Task.detached {
            let data = try PackageReader.checkedSceneBytes(name: name, extension: "json")
            return try JSONDecoder().decode(Manifest.self, from: data)
        }.value
        guard !manifest.lights.isEmpty, manifest.lights.allSatisfy(\.isValid),
              Set(manifest.lights.map(\.id)).count == manifest.lights.count else {
            throw ContentFailure(code: "NIGHT_LIGHTS")
        }
        return manifest.lights
    }

    static func load() async throws -> Self? {
        guard Bundle.main.url(forResource: "Mir-night-overlay", withExtension: "usdz") != nil else { return nil }
        let fixtures = try await fixtures(named: "Mir-night-lights")
        let url = try await PackageReader.blenderURL(name: "Mir-night-overlay", forceBadHash: false)
        let overlay = try await Entity(contentsOf: url)
        overlay.isEnabled = false
        return Self(overlay: overlay, fixtures: Array(fixtures.prefix(7)))
    }
}

@MainActor
enum MirSky {
    static func environment(for phase: MirTimeOfDay, brighterNight: Bool = false, park: Bool = false) -> EnvironmentResource? {
        guard let image = panorama(for: phase, brighterNight: brighterNight, park: park) else { return nil }
        return try? EnvironmentResource(equirectangular: image, withName: "mir-\(phase.rawValue)")
    }

    static func panorama(for phase: MirTimeOfDay, brighterNight: Bool, park: Bool) -> CGImage? {
        guard phase != .day else { return nil }
        let evening = phase == .sunset
        let zenith: SIMD3<Float> = evening ? (park ? [78, 108, 161] : [85, 116, 167])
                                            : (park ? [15, 24, 53] : [27, 38, 70])
        let horizon: SIMD3<Float> = evening ? (park ? [182, 155, 176] : [190, 164, 171])
                                             : (park ? [56, 72, 104] : [65, 80, 110])
        let ground: SIMD3<Float> = phase == .sunset ? [81, 87, 94] : brighterNight ? [46, 60, 80] : [39, 52, 72]
        let width = park ? 512 : 128
        let height = width / 2
        var rgba: [UInt8] = []
        rgba.reserveCapacity(width * height * 4)
        for row in 0..<height {
            let latitude = Float(row) / Float(height - 1) * 2 - 1
            let t = min(1, abs(latitude) * 2)
            let blend = t * t * (3 - 2 * t)
            for column in 0..<width {
                let azimuth = Float(column) / Float(width) * 2 * .pi
                let westernGlow = max(0, cos(azimuth - 2.2))
                let glow: SIMD3<Float> = park ? [65, 32, -38] : [60, 28, -39]
                let localHorizon = evening
                    ? horizon + glow * westernGlow * westernGlow
                    : horizon
                var color = localHorizon + ((latitude < 0 ? zenith : ground) - localHorizon) * blend
                if park, latitude < -0.10 {
                    let softBand = max(0, 1 - abs(latitude + 0.21 + 0.026 * sin(azimuth * 3)) / 0.085)
                    let veil = softBand * softBand * (0.52 + 0.48 * sin(azimuth * 4 + 0.8))
                    color += (evening ? SIMD3<Float>(15, 6, 12) : SIMD3<Float>(6, 7, 12)) * veil

                }
                rgba += [UInt8(clamping: Int(color.x)), UInt8(clamping: Int(color.y)), UInt8(clamping: Int(color.z)), 255]
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            return nil
        }
        return image
    }
}
