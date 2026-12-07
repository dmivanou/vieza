import RealityKit

/// Landscape outside the miniature, attached only to the non-AR overview renderer.
@MainActor
final class NesvizhHorizonLayer {
    let anchor = AnchorEntity(world: .zero)
    private let model: Entity
    private let shelterbelts: [Entity]
    private var appliedPhase: NesvizhTimeOfDay?

    private init(model: Entity, shelterbelts: [Entity]) {
        self.model = model
        self.shelterbelts = shelterbelts
        anchor.name = "NesvizhContextHorizon"
        anchor.addChild(model)
        anchor.isEnabled = false
    }

    static func load() async throws -> NesvizhHorizonLayer {
        let url = try await PackageReader.blenderURL(name: "Nesvizh-horizon", forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        var meshes: [Entity] = []
        func collect(_ entity: Entity) {
            if entity.components[ModelComponent.self] != nil { meshes.append(entity) }
            for child in entity.children { collect(child) }
        }
        collect(model)
        let required = ["HorizonNearFields", "HorizonMiddleFields", "HorizonFarDistance"]
        guard required.allSatisfy({ name in meshes.contains(where: { $0.name.hasPrefix(name) }) }) else {
            throw ContentFailure(code: "NESVIZH_HORIZON_MESHES")
        }
        let belts = meshes.filter { $0.name.hasPrefix("HorizonMiddleShelterbelts") }
        return NesvizhHorizonLayer(model: model, shelterbelts: belts)
    }

    func update(visible: Bool, phase: NesvizhTimeOfDay) {
        anchor.isEnabled = visible
        guard visible, phase != appliedPhase else { return }
        appliedPhase = phase
        // The USDZ texture fades the distant belt continuously. Phase opacity
        // adds atmospheric scattering without introducing a seam at its join.
        let (ground, trees): (Float, Float) = switch phase {
        case .day: (0.83, 0.88)
        case .sunset: (0.72, 0.78)
        case .night: (0.50, 0.68)
        }
        model.components.set(OpacityComponent(opacity: ground))
        for belt in shelterbelts { belt.components.set(OpacityComponent(opacity: trees)) }
    }
}
