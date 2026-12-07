import Foundation
import RealityKit

@MainActor
struct RefinedWaterAssets {
    struct Configuration: Decodable {
        struct Band: Decodable {
            let wavelengthM: Float
            let directionEN: SIMD2<Float>
            let speedMPerSecond: Float

            var shaderValue: SIMD4<Float> {
                SIMD4(directionEN.x, directionEN.y, wavelengthM, speedMPerSecond)
            }
        }

        struct Detail: Decodable {
            let file: String
            let extentEN: SIMD4<Float>
        }

        let extentEN: SIMD4<Float>
        let northUp: Bool
        let textureSize: SIMD2<Int>
        let bands: [Band]
        let detailMasks: [Detail]
        let reflectionWeight: String
        let openAmplitudeM: Float
        let shoreAmplitudeM: Float
        let moatAmplitudeM: Float
        let bridgeAmplitudeM: Float

        var amplitudes: SIMD4<Float> {
            SIMD4(shoreAmplitudeM, openAmplitudeM, moatAmplitudeM, bridgeAmplitudeM)
        }
    }

    let root: Entity
    let surface: Entity
    let configuration: Configuration
    let directory: URL
    let city: String

    static func replaceNesvizhWater(in model: Entity) async throws -> Self {
        let replacement = try await load(city: "Nesvizh")
        let names: Set<String> = ["M057", "M013", "Pond and moat"]
        func originalSurfaces(in entity: Entity) -> [Entity] {
            if names.contains(entity.name), entity.components[ModelComponent.self] != nil { return [entity] }
            return entity.children.flatMap { originalSurfaces(in: $0) }
        }
        let originals = originalSurfaces(in: model)
        guard originals.count == 2 else { throw ContentFailure(code: "NESVIZH_ORIGINAL_WATER_\(originals.count)") }
        originals.forEach { $0.isEnabled = false }
        return replacement
    }

    static func load(city: String) async throws -> Self {
        let modelURL = try await PackageReader.blenderURL(name: "\(city)-water-40", forceBadHash: false)
        let directory = modelURL.deletingLastPathComponent().appendingPathComponent("Water-40", isDirectory: true)
        let configData = try Data(contentsOf: directory.appendingPathComponent("\(city)-water.json"))
        let configuration = try JSONDecoder().decode(Configuration.self, from: configData)
        guard configuration.northUp, configuration.bands.count == 2, configuration.detailMasks.count <= 2,
              configuration.extentEN.z > configuration.extentEN.x, configuration.extentEN.w > configuration.extentEN.y,
              configuration.textureSize.x > 0, configuration.textureSize.y > 0,
              configuration.bands.allSatisfy({ $0.wavelengthM > 0 }) else {
            throw ContentFailure(code: "LANDSCAPE_WATER_CONFIG")
        }
        let root = try await Entity(contentsOf: modelURL)
        guard let surface = root.findEntity(named: "WaterSurface"),
              surface.components[ModelComponent.self] != nil else { throw ContentFailure(code: "LANDSCAPE_WATER_SURFACE") }
        return Self(root: root, surface: surface, configuration: configuration, directory: directory, city: city)
    }
}
