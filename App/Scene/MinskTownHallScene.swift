#if VIEZA_ATLAS_MINSK
import Foundation
import RealityKit
import simd

struct MinskTownHallManifest: Decodable {
    let atlasAnchor: BrestFortressManifest.AtlasAnchor
    let anchorName: String
    let anchorXYZ: SIMD3<Float>
    let overview: BrestFortressManifest.Camera
    let facade: BrestFortressManifest.Camera

    static func load() throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Atlas-08-town-hall", extension: "json")
        return try JSONDecoder().decode(Self.self, from: bytes)
    }
}

#if VIEZA_ATLAS_MINSK_CATHEDRAL
struct MinskCathedralManifest: Decodable {
    let anchorName: String
    let anchorXYZ: SIMD3<Float>
    let overview: BrestFortressManifest.Camera
    let cathedral: BrestFortressManifest.Camera

    static func load() throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Atlas-09-minsk-square", extension: "json")
        return try JSONDecoder().decode(Self.self, from: bytes)
    }
}
#endif

@MainActor
struct MinskTownHallScene {
    let model: Entity
    let overview: NesvizhOrbit
    let facade: NesvizhOrbit
    #if VIEZA_ATLAS_MINSK_CATHEDRAL
    let cathedral: NesvizhOrbit
    #endif

    func camera(for viewpoint: MinskSquareViewpoint) -> NesvizhOrbit {
        switch viewpoint {
        case .square: overview
        case .townHall: facade
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .cathedral: cathedral
        #endif
        }
    }

    static func load() async throws -> Self {
        let manifest = try MinskTownHallManifest.load()
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        let square = try MinskCathedralManifest.load()
        let resource = "Atlas-09-minsk-square-local"
        #else
        let resource = "Atlas-08-town-hall-local"
        #endif
        let url = try await PackageReader.blenderURL(name: resource, forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        guard let anchor = model.findEntity(named: manifest.anchorName),
              simd_distance(anchor.position(relativeTo: model), manifest.anchorXYZ) < 0.02 else {
            throw ContentFailure(code: "MINSK_TOWN_HALL_ANCHOR")
        }
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        guard let cathedral = model.findEntity(named: square.anchorName),
              simd_distance(cathedral.position(relativeTo: model), square.anchorXYZ) < 0.02 else {
            throw ContentFailure(code: "MINSK_CATHEDRAL_ANCHOR")
        }
        return Self(model: model, overview: square.overview.orbit, facade: manifest.facade.orbit,
                    cathedral: square.cathedral.orbit)
        #else
        return Self(model: model, overview: manifest.overview.orbit, facade: manifest.facade.orbit)
        #endif
    }
}
#endif
