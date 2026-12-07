import RealityKit
import UIKit
import simd

/// Deliberately independent from the miniature's bounds, markers, and interactions.
@MainActor
final class MirHorizonLayer {
    let anchor = AnchorEntity(world: .zero)
    let meshCount: Int
    let maximumDrawDistance: Float

    private let model: Entity
    private let meshes: [(Entity, ModelComponent)]

    private init(model: Entity) {
        self.model = model
        var meshes: [(Entity, ModelComponent)] = []
        func collect(_ entity: Entity) {
            if let mesh = entity.components[ModelComponent.self] { meshes.append((entity, mesh)) }
            for child in entity.children { collect(child) }
        }
        collect(model)
        self.meshes = meshes
        meshCount = meshes.count
        let bounds = model.visualBounds(relativeTo: model)
        maximumDrawDistance = max(3500, simd_length(bounds.extents) + 1200)
        anchor.name = "MirContextHorizon"
        anchor.addChild(model)
    }

    static func load() async throws -> MirHorizonLayer {
        let url = try await PackageReader.blenderURL(name: "Mir-horizon", forceBadHash: false)
        let root = try await Entity(contentsOf: url)
        let layer = MirHorizonLayer(model: root)
        guard layer.meshCount > 0 else { throw ContentFailure(code: "HORIZON_EMPTY") }
        return layer
    }

    func update(phase: MirTimeOfDay) {
        let tint: (CGFloat, CGFloat, CGFloat)
        switch phase {
        case .night: tint = (0.82, 0.88, 0.99)
        case .sunset: tint = (0.96, 0.94, 0.89)
        case .day: tint = (1, 1, 1)
        }
        model.components.set(OpacityComponent(opacity: phase == .night ? 0.67 : 0.84))
        for (entity, source) in meshes {
            if entity.name.hasPrefix("HorizonShelterbelts") {
                entity.components.set(OpacityComponent(opacity: phase == .night ? 0.68 : 0.82))
            }
            var component = source
            component.materials = source.materials.map { material in
                guard var material = material as? PhysicallyBasedMaterial else { return material }
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                if material.baseColor.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                    material.baseColor.tint = UIColor(red: red * tint.0, green: green * tint.1,
                                                       blue: blue * tint.2, alpha: alpha)
                }
                return material
            }
            entity.components.set(component)
        }
    }
}
