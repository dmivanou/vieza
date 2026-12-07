import Foundation
import RealityKit

@MainActor
struct MirPondAssets {
    struct Geometry: Decodable {
        let extentEN: [Float]
        let surfaceY: Float
        let islandHoles: Int

        var extent: SIMD4<Float> {
            SIMD4(extentEN[0], -extentEN[3], extentEN[2] - extentEN[0], extentEN[3] - extentEN[1])
        }
    }

    let root: Entity
    let surface: Entity
    let geometry: Geometry
    let albedo: URL
    let wind: URL
    let roughness: URL
    let facade: URL

    static func load() async throws -> Self {
        let url = try await PackageReader.blenderURL(name: "Mir-pond", forceBadHash: false)
        let directory = url.deletingLastPathComponent()
        let geometry = try JSONDecoder().decode(Geometry.self, from: Data(contentsOf: directory.appendingPathComponent("Mir-pond-geometry.json")))
        guard geometry.extentEN.count == 4, geometry.extentEN.allSatisfy(\.isFinite),
              geometry.surfaceY.isFinite, geometry.islandHoles == 1,
              geometry.extent.z > 0, geometry.extent.w > 0 else { throw ContentFailure(code: "POND_GEOMETRY") }
        let root = try await Entity(contentsOf: url)
        guard let surface = findSurface(in: root) else { throw ContentFailure(code: "POND_SURFACE") }
        let maps = directory.appendingPathComponent("Mir-pond-maps", isDirectory: true)
        #if VIEZA_SCENE_REFINEMENT
        if let replacement = try? await RefinedWaterAssets.load(city: "Mir") {
            surface.isEnabled = false
            root.addChild(replacement.root)
            return Self(root: root, surface: replacement.surface,
                        geometry: Geometry(extentEN: geometry.extentEN, surfaceY: geometry.surfaceY + 0.018,
                                           islandHoles: geometry.islandHoles),
                        albedo: replacement.directory.appendingPathComponent("Mir-color.png"),
                        wind: replacement.directory.appendingPathComponent("Mir-pond-zones.png"),
                        roughness: maps.appendingPathComponent("pond-roughness.png"),
                        facade: maps.appendingPathComponent("pond-facade.png"))
        }
        #endif
        return Self(root: root, surface: surface, geometry: geometry,
                    albedo: maps.appendingPathComponent("pond-color.png"),
                    wind: maps.appendingPathComponent("pond-zones.png"),
                    roughness: maps.appendingPathComponent("pond-roughness.png"),
                    facade: maps.appendingPathComponent("pond-facade.png"))
    }

    private static func findSurface(in entity: Entity) -> Entity? {
        if entity.name.hasPrefix("CastlePondSurface"), entity.components[ModelComponent.self] != nil { return entity }
        return entity.children.lazy.compactMap { findSurface(in: $0) }.first
    }
}
