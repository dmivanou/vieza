#if VIEZA_LIDA_CASTLE_REVISION
import Foundation
import RealityKit
import simd

struct LidaCastleRevision {
    private struct Camera: Decodable {
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        let horizontalFOVDegrees: Float
    }

    private struct Contract: Decodable {
        let asset: String
        let disableBasePrims: [String]
        let disableCourtyardPrims: [String]
        let gallery: Camera
        let reflection: String
    }

    let layer: Entity?
    let replaced: [Entity]
    let reflection: Data?
    let gallery: NesvizhOrbit

    @MainActor
    static func load(geometry: Entity, courtyard: Entity?, baseline: Bool) async throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Lida-15-castle", extension: "json")
        let contract = try JSONDecoder().decode(Contract.self, from: bytes)
        let camera = contract.gallery
        guard camera.eye.indices.allSatisfy({ camera.eye[$0].isFinite && camera.target[$0].isFinite }),
              simd_distance(camera.eye, camera.target) > 1,
              (10...110).contains(camera.horizontalFOVDegrees) else {
            throw ContentFailure(code: "LIDA_GALLERY_CAMERA")
        }
        let gallery = NesvizhOrbit(eye: camera.eye, target: camera.target, horizontalFOV: camera.horizontalFOVDegrees)
        if baseline {
            return Self(layer: nil, replaced: [], reflection: nil, gallery: gallery)
        }
        let prefix = "/Lida/Geometry/Castle/"
        guard let castle = geometry.children.first(where: { $0.name == "Castle" }),
              !contract.disableBasePrims.isEmpty,
              Set(contract.disableBasePrims).count == contract.disableBasePrims.count else {
            throw ContentFailure(code: "LIDA_CASTLE_REVISION")
        }
        let replacedBase = try contract.disableBasePrims.map { path in
            guard path.hasPrefix(prefix) else { throw ContentFailure(code: "LIDA_CASTLE_REVISION") }
            let name = String(path.dropFirst(prefix.count))
            let matches = castle.children.filter { $0.name == name }
            guard matches.count == 1, let entity = matches.first, entity.components[ModelComponent.self] != nil else {
                throw ContentFailure(code: "LIDA_CASTLE_REVISION")
            }
            return entity
        }
        guard Set(contract.disableCourtyardPrims).count == contract.disableCourtyardPrims.count,
              let courtRoot = courtyard?.findEntity(named: "LidaCourt14") else {
            throw ContentFailure(code: "LIDA_CASTLE_REVISION_COURTYARD")
        }
        let replacedCourt = try contract.disableCourtyardPrims.map { path in
            guard path.hasPrefix("/LidaCourt14/"), let leaf = path.split(separator: "/").last else {
                throw ContentFailure(code: "LIDA_CASTLE_REVISION_COURTYARD")
            }
            // RealityKit can flatten USD scopes. The staging check enforces unique mesh names.
            guard let mesh = courtRoot.findEntity(named: String(leaf)), mesh.components[ModelComponent.self] != nil else {
                throw ContentFailure(code: "LIDA_CASTLE_REVISION_COURTYARD")
            }
            return mesh
        }
        let reflection = try PackageReader.checkedSceneBytes(name: contract.reflection, extension: "bin")
        guard !reflection.isEmpty, reflection.count.isMultiple(of: 96) else {
            throw ContentFailure(code: "LIDA_CASTLE_REFLECTION")
        }
        let url = try await PackageReader.blenderURL(name: contract.asset, forceBadHash: false)
        let layer = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        return Self(layer: layer, replaced: replacedBase + replacedCourt, reflection: reflection, gallery: gallery)
    }
}
#endif
