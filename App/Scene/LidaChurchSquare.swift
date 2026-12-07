#if VIEZA_LIDA_CHURCH_SQUARE
import Foundation
import RealityKit
import simd

@MainActor
struct LidaChurchSquare {
    struct MarkerBounds: Decodable {
        let church: LidaCastleBounds
        let gediminas: LidaCastleBounds
    }

    private struct Manifest: Decodable {
        struct Camera: Decodable {
            let eye: SIMD3<Float>
            let target: SIMD3<Float>
            let horizontalFOVDegrees: Float
        }

        let asset: String
        let root: String
        let requiredMeshes: [String]
        let disableBasePrims: [String]
        let churchFocus: Camera
        let markerBounds: MarkerBounds
    }

    let model: Entity
    let replaced: [Entity]
    let churchFocus: NesvizhOrbit
    let markerBounds: MarkerBounds
    let churchEntrance: SIMD3<Float>
    let monumentBase: SIMD3<Float>

    static func load(geometry: Entity, churchEntrance: SIMD3<Float>, monumentBase: SIMD3<Float>) async throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: "Lida-18-church-square", extension: "json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let camera = manifest.churchFocus
        guard camera.eye.indices.allSatisfy({ camera.eye[$0].isFinite && camera.target[$0].isFinite }),
              simd_distance(camera.eye, camera.target) > 1,
              (10...110).contains(camera.horizontalFOVDegrees) else {
            throw ContentFailure(code: "LIDA_CHURCH_SQUARE_CAMERA")
        }
        let url = try await PackageReader.blenderURL(name: manifest.asset, forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        guard let root = model.findEntity(named: manifest.root), !manifest.requiredMeshes.isEmpty,
              manifest.requiredMeshes.allSatisfy({
                  root.findEntity(named: $0)?.components[ModelComponent.self] != nil
              }) else {
            throw ContentFailure(code: "LIDA_CHURCH_SQUARE_ASSET")
        }
        let prefix = "/Lida/Geometry/"
        let replaced = try manifest.disableBasePrims.map { path in
            guard path.hasPrefix(prefix), path.count > prefix.count else {
                throw ContentFailure(code: "LIDA_CHURCH_SQUARE_REPLACEMENT")
            }
            return try path.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
                .reduce(geometry) { parent, name in
                    let matches = parent.children.filter { $0.name == name }
                    guard matches.count == 1, let entity = matches.first else {
                        throw ContentFailure(code: "LIDA_CHURCH_SQUARE_REPLACEMENT")
                    }
                    return entity
                }
        }
        guard Set(replaced.map(ObjectIdentifier.init)).count == replaced.count,
              replaced.allSatisfy({ $0.isEnabled && $0.components[ModelComponent.self] != nil }) else {
            throw ContentFailure(code: "LIDA_CHURCH_SQUARE_REPLACEMENT")
        }
        try Task.checkCancellation()
        let focus = NesvizhOrbit(eye: camera.eye, target: camera.target, horizontalFOV: camera.horizontalFOVDegrees)
        return Self(model: model, replaced: replaced, churchFocus: focus, markerBounds: manifest.markerBounds,
                    churchEntrance: churchEntrance, monumentBase: monumentBase)
    }
}
#endif
