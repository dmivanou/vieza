#if VIEZA_ATLAS_FORTRESS
import Foundation
import RealityKit
import simd

struct BrestFortressManifest: Decodable {
    struct AtlasAnchor: Decodable {
        let latitude: Double
        let longitude: Double
        let xyz: SIMD3<Float>

        var matchesAtlasProjection: Bool {
            let radius = 6_371.0088 * Double.pi / 180
            let east = radius * cos(53.5 * .pi / 180) * (longitude - 28)
            let south = -radius * (latitude - 53.5)
            return xyz.y.isFinite && hypot(Double(xyz.x) - east, Double(xyz.z) - south) < 0.03
        }
    }

    struct Camera: Decodable {
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        let horizontalFOVDegrees: Float

        var orbit: NesvizhOrbit {
            NesvizhOrbit(eye: eye, target: target, horizontalFOV: horizontalFOVDegrees)
        }
    }

    let atlasAnchor: AtlasAnchor
    let gateAnchorName: String
    let gateXYZ: SIMD3<Float>
    let overview: Camera
    let gate: Camera

    static func load() throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Atlas-05-fortress", extension: "json")
        return try JSONDecoder().decode(Self.self, from: bytes)
    }
}

#if VIEZA_ATLAS_BAYONET
struct BrestBayonetManifest: Decodable {
    let anchorName: String
    let anchorXYZ: SIMD3<Float>
    let camera: BrestFortressManifest.Camera
    let siteOverview: BrestFortressManifest.Camera

    static func load() throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Atlas-06-bayonet", extension: "json")
        return try JSONDecoder().decode(Self.self, from: bytes)
    }
}
#endif

#if VIEZA_ATLAS_COURAGE
struct BrestCourageManifest: Decodable {
    let anchorName: String
    let anchorXYZ: SIMD3<Float>
    let camera: BrestFortressManifest.Camera
    let sideCamera: BrestFortressManifest.Camera
    let profileCamera: BrestFortressManifest.Camera

    static func load() throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Atlas-07-courage", extension: "json")
        return try JSONDecoder().decode(Self.self, from: bytes)
    }
}
#endif

@MainActor
struct BrestFortressScene {
    let model: Entity
    let overview: NesvizhOrbit
    let gate: NesvizhOrbit
    #if VIEZA_ATLAS_BAYONET
    let bayonet: NesvizhOrbit
    #endif

    #if VIEZA_ATLAS_COURAGE
    let courage: NesvizhOrbit
    let courageSide: NesvizhOrbit
    let courageProfile: NesvizhOrbit
    #endif

    func camera(for viewpoint: BrestFortressViewpoint) -> NesvizhOrbit {
        switch viewpoint {
        case .overview: return overview
        case .gate: return gate
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: return bayonet
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courageProfile: return courageProfile
        case .courage:
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--brest-courage-profile") { return courageProfile }
            if arguments.contains("--brest-courage-side") { return courageSide }
            return courage
        #endif
        }
    }

    static func load() async throws -> Self {
        let manifest = try BrestFortressManifest.load()
        #if VIEZA_ATLAS_BAYONET
        let bayonet = try BrestBayonetManifest.load()
        #endif
        #if VIEZA_ATLAS_COURAGE
        let courage = try BrestCourageManifest.load()
        let sceneName = "Atlas-07-fortress-local"
        #elseif VIEZA_ATLAS_BAYONET
        let sceneName = "Atlas-06-fortress-local"
        #else
        let sceneName = "Atlas-05-fortress-local"
        #endif
        let url = try await PackageReader.blenderURL(name: sceneName, forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        guard let anchor = model.findEntity(named: manifest.gateAnchorName),
              simd_distance(anchor.position(relativeTo: model), manifest.gateXYZ) < 0.02 else {
            throw ContentFailure(code: "BREST_GATE_ANCHOR")
        }
        #if VIEZA_ATLAS_BAYONET
        guard let monument = model.findEntity(named: bayonet.anchorName),
              simd_distance(monument.position(relativeTo: model), bayonet.anchorXYZ) < 0.02 else {
            throw ContentFailure(code: "BREST_BAYONET_ANCHOR")
        }
        #if VIEZA_ATLAS_COURAGE
        guard let sculpture = model.findEntity(named: courage.anchorName),
              simd_distance(sculpture.position(relativeTo: model), courage.anchorXYZ) < 0.02 else {
            throw ContentFailure(code: "BREST_COURAGE_ANCHOR")
        }
        return Self(model: model, overview: bayonet.siteOverview.orbit, gate: manifest.gate.orbit,
                    bayonet: bayonet.camera.orbit, courage: courage.camera.orbit,
                    courageSide: courage.sideCamera.orbit, courageProfile: courage.profileCamera.orbit)
        #else
        return Self(model: model, overview: bayonet.siteOverview.orbit, gate: manifest.gate.orbit,
                    bayonet: bayonet.camera.orbit)
        #endif
        #else
        return Self(model: model, overview: manifest.overview.orbit, gate: manifest.gate.orbit)
        #endif
    }
}
#endif
