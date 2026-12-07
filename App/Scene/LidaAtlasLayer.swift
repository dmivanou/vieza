#if VIEZA_LIDA_SHORE_REVISION
import Foundation
import RealityKit

@MainActor
struct LidaAtlasLayer {
    private struct Manifest: Decodable {
        let asset: String
        let root: String
        let requiredMeshes: [String]
        let disableBasePrims: [String]
        let disableQuarterPrims: [String]?
    }

    let model: Entity
    let replaced: [Entity]

    static func load(geometry: Entity, layout: String, quarter: Entity? = nil) async throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: layout, extension: "json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let url = try await PackageReader.blenderURL(name: manifest.asset, forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        guard let root = model.findEntity(named: manifest.root), !manifest.requiredMeshes.isEmpty,
              manifest.requiredMeshes.allSatisfy({
                  root.findEntity(named: $0)?.components[ModelComponent.self] != nil
              }) else { throw ContentFailure(code: "LIDA_LAYER_ASSET") }

        var replaced = try manifest.disableBasePrims.map {
            try resolve($0, prefix: "/Lida/Geometry/", in: geometry)
        }
        if let paths = manifest.disableQuarterPrims, !paths.isEmpty {
            guard let root = quarter?.findEntity(named: "LidaQuarter12") else {
                throw ContentFailure(code: "LIDA_LAYER_REPLACEMENT")
            }
            try replaced.append(contentsOf: paths.map { try resolve($0, prefix: "/LidaQuarter12/", in: root) })
        }
        guard Set(replaced.map(ObjectIdentifier.init)).count == replaced.count,
              replaced.allSatisfy({ $0.isEnabled && $0.name != "WaterSurface" && $0.components[ModelComponent.self] != nil }),
              model.findEntity(named: "WaterSurface") == nil else {
            throw ContentFailure(code: "LIDA_LAYER_REPLACEMENT")
        }
        try Task.checkCancellation()
        return Self(model: model, replaced: replaced)
    }

    private static func resolve(_ path: String, prefix: String, in root: Entity) throws -> Entity {
        guard path.hasPrefix(prefix), path.count > prefix.count else {
            throw ContentFailure(code: "LIDA_LAYER_REPLACEMENT")
        }
        return try path.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
            .reduce(root) { parent, name in
                let matches = parent.children.filter { $0.name == name }
                guard matches.count == 1, let entity = matches.first else {
                    throw ContentFailure(code: "LIDA_LAYER_REPLACEMENT")
                }
                return entity
            }
    }
}
#endif
