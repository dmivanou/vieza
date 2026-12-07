#if VIEZA_LIDA_COURTYARD_FINISH
import Foundation
import RealityKit
import UIKit

@MainActor
struct LidaCourtyardFinish {
    private struct Contract: Decodable {
        let asset: String
        let disableBasePrims: [String]
        let disableCourtyardPrims: [String]
        let disableGalleryPrims: [String]
        let sunsetGain: Float
        let nightGain: Float
    }

    let layer: Entity
    let replaced: [Entity]
    private let wash: Entity
    private let threshold: Entity
    private let originalEmission: PhysicallyBasedMaterial.EmissiveColor
    private let originalEmissionIntensity: Float
    private let thresholdGlow: PhysicallyBasedMaterial.EmissiveColor
    private let sunsetGain: Float
    private let nightGain: Float

    static func load(geometry: Entity, courtyard: Entity?, gallery: Entity?) async throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: "Lida-16-finish", extension: "json")
        let contract = try JSONDecoder().decode(Contract.self, from: data)
        guard let castle = geometry.children.first(where: { $0.name == "Castle" }),
              let court = courtyard?.findEntity(named: "LidaCourt14"),
              let gallery = gallery?.findEntity(named: "LidaGallery15"),
              (0...1).contains(contract.sunsetGain), (0...1).contains(contract.nightGain) else {
            throw ContentFailure(code: "LIDA_COURTYARD_FINISH")
        }
        let replaced = try resolve(contract.disableBasePrims, under: castle, prefix: "/Lida/Geometry/Castle/")
            + resolve(contract.disableCourtyardPrims, under: court, prefix: "/LidaCourt14/")
            + resolve(contract.disableGalleryPrims, under: gallery, prefix: "/LidaGallery15/")
        guard !replaced.isEmpty,
              Set(replaced.map(ObjectIdentifier.init)).count == replaced.count else {
            throw ContentFailure(code: "LIDA_COURTYARD_FINISH")
        }
        let url = try await PackageReader.blenderURL(name: contract.asset, forceBadHash: false)
        let layer = try await Entity(contentsOf: url)
        guard let threshold = layer.findEntity(named: "CourtyardThresholdGraniteFinish"),
              let materials = threshold.components[ModelComponent.self]?.materials,
              materials.count == 1, let stone = materials.first as? PhysicallyBasedMaterial else {
            throw ContentFailure(code: "LIDA_COURTYARD_THRESHOLD")
        }
        let thresholdGlow = PhysicallyBasedMaterial.EmissiveColor(
            color: UIColor(red: 0.72, green: 0.56, blue: 0.40, alpha: 1),
            texture: try LidaEntranceWash.makeFalloff(name: "Lida16ThresholdGlow")
        )
        let wash = try LidaEntranceWash.load(resource: "Lida-16-courtyard-wash", name: "Lida16CourtyardAccents")
        try Task.checkCancellation()
        return Self(layer: layer, replaced: replaced, wash: wash,
                    threshold: threshold, originalEmission: stone.emissiveColor,
                    originalEmissionIntensity: stone.emissiveIntensity, thresholdGlow: thresholdGlow,
                    sunsetGain: contract.sunsetGain, nightGain: contract.nightGain)
    }

    func attachWash(to root: Entity) { root.addChild(wash) }

    func updateLighting(phase: LidaPhase, courtyardVisible: Bool) {
        let gain: Float
        switch phase {
        case .day: gain = 0
        case .sunset: gain = sunsetGain
        case .night: gain = nightGain
        }
        let enabled = courtyardVisible && gain > 0
        if wash.isEnabled != enabled { wash.isEnabled = enabled }
        if enabled && wash.components[OpacityComponent.self]?.opacity != gain {
            wash.components.set(OpacityComponent(opacity: gain))
        }
        // Emission on the opaque granite keeps its texture and depth; the approach has no overlay.
        let intensity = enabled ? 0.30 * gain : originalEmissionIntensity
        if var model = threshold.components[ModelComponent.self],
           var stone = model.materials.first as? PhysicallyBasedMaterial,
           stone.emissiveIntensity != intensity {
            stone.emissiveColor = enabled ? thresholdGlow : originalEmission
            stone.emissiveIntensity = intensity
            model.materials = [stone]
            threshold.components.set(model)
        }
    }

    private static func resolve(_ paths: [String], under root: Entity, prefix: String) throws -> [Entity] {
        try paths.map { path in
            // Names are verified unique in each source during staging; USD scopes may flatten on import.
            guard path.hasPrefix(prefix), let leaf = path.split(separator: "/").last,
                  let mesh = root.findEntity(named: String(leaf)),
                  mesh.isEnabled, mesh.components[ModelComponent.self] != nil else {
                throw ContentFailure(code: "LIDA_COURTYARD_FINISH")
            }
            return mesh
        }
    }
}
#endif
