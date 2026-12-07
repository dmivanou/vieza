#if VIEZA_LIDA_QUARTER
import Foundation
import RealityKit
import simd

struct LidaQuarterPlace: Decodable, Identifiable {
    struct Reference: Decodable, Identifiable {
        let title: String
        let url: URL
        var id: URL { url }
    }

    struct Entrance: Decodable {
        let title: String
        let coordinate: Coordinate
    }

    let id: String
    let title: String
    let category: PlaceCategory
    let address: String?
    let coordinate: Coordinate
    let accuracy: String
    let entrance: Entrance?
    let references: [Reference]
    let world: SIMD3<Float>
    let facadeEye: SIMD3<Float>?

    func focus(from orbit: NesvizhOrbit) -> NesvizhOrbit {
        let target = world + [0, 2, 0]
        if let facadeEye {
            return NesvizhOrbit(eye: facadeEye, target: target, horizontalFOV: 62)
        }
        return NesvizhOrbit(target: target, distance: 62, azimuth: orbit.azimuth,
                           pitch: max(orbit.pitch, 38 * .pi / 180), horizontalFOV: 55)
    }
}

@MainActor
struct LidaQuarter {
    private struct Camera: Decodable {
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        let horizontalFOVDegrees: Float
    }

    private struct Manifest: Decodable {
        let camera: Camera
        let places: [LidaQuarterPlace]
        let disableBasePrims: [String]
        let retainedMeshes: [String]
        let facadeBounds: [LidaCastleBounds]
    }

    let model: Entity
    let overview: NesvizhOrbit
    let places: [LidaQuarterPlace]
    let facadeBounds: [LidaCastleBounds]

    static func load(replacing baseGeometry: Entity) async throws -> (Self, [Entity]) {
        let data = try PackageReader.checkedSceneBytes(name: "Lida-12-catalogue", extension: "json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard !manifest.places.isEmpty, Set(manifest.places.map(\.id)).count == manifest.places.count,
              manifest.places.allSatisfy({ place in
                  place.coordinate.valid && (place.entrance?.coordinate.valid ?? true)
                      && !place.accuracy.isEmpty && !place.references.isEmpty
                      && place.references.allSatisfy { $0.url.scheme == "https" }
                      && place.world.x.isFinite && place.world.y.isFinite && place.world.z.isFinite
                      && (place.facadeEye.map { eye in eye.indices.allSatisfy { eye[$0].isFinite } } ?? true)
              }) else { throw ContentFailure(code: "LIDA_QUARTER_CATALOGUE") }
        let camera = manifest.camera
        guard camera.eye.indices.allSatisfy({ camera.eye[$0].isFinite && camera.target[$0].isFinite }),
              simd_distance(camera.eye, camera.target) > 1,
              (10...110).contains(camera.horizontalFOVDegrees),
              !manifest.disableBasePrims.isEmpty,
              Set(manifest.disableBasePrims).count == manifest.disableBasePrims.count else {
            throw ContentFailure(code: "LIDA_QUARTER_GEOMETRY")
        }
        let replaced = try manifest.disableBasePrims.map { path in
            let prefix = "/Lida/Geometry/"
            guard path.hasPrefix(prefix), path.count > prefix.count else {
                throw ContentFailure(code: "LIDA_QUARTER_GEOMETRY")
            }
            let names = path.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
            var entity = baseGeometry
            for name in names {
                let matches = entity.children.filter { $0.name == name }
                guard matches.count == 1, let match = matches.first else {
                    throw ContentFailure(code: "LIDA_QUARTER_GEOMETRY")
                }
                entity = match
            }
            guard entity.components[ModelComponent.self] != nil else {
                throw ContentFailure(code: "LIDA_QUARTER_GEOMETRY")
            }
            return entity
        }
        let overview = NesvizhOrbit(eye: camera.eye, target: camera.target, horizontalFOV: camera.horizontalFOVDegrees)
        let url = try await PackageReader.blenderURL(name: "Lida-12-quarter", forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        // RealityKit flattens USD scopes, so verify the imported meshes by leaf name.
        guard let root = model.findEntity(named: "LidaQuarter12"), !manifest.retainedMeshes.isEmpty,
              manifest.retainedMeshes.allSatisfy({
                  root.findEntity(named: $0)?.components[ModelComponent.self] != nil
              }) else {
            throw ContentFailure(code: "LIDA_QUARTER_GEOMETRY")
        }
        return (Self(model: model, overview: overview, places: manifest.places, facadeBounds: manifest.facadeBounds), replaced)
    }
}
#endif
