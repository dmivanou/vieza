import RealityKit
import UIKit

/// The local map assets, kept in their native coordinates inside a tabletop-sized root.
@MainActor
final class TabletopMiniature {
    let stage = Entity()
    let model: Entity
    let scale: TabletopScale
    let phase: MirTimeOfDay
    let pond: MirPondRenderer?

    init(state: ExploreState, pondAssets: MirPondAssets) throws {
        guard case .blender(let ground)? = state.scene, let park = state.parkLayers,
              let center = state.centerLayers, let streets = state.streetLayers,
              let lighting = state.nightLighting else { throw ContentFailure(code: "TABLETOP_ASSETS") }
        let phase = state.timeOfDay
        self.phase = phase
        let model = Entity()
        self.model = model
        let base = ground.clone(recursive: true)
        MirCastleMaterials.setCastleTwoSided(in: base)
        model.addChild(base)
        for layer in [center.day, streets.day, park.park] {
            model.addChild(layer.clone(recursive: true))
        }
        if let geometry = state.mirQuarterLayers?.geometry { model.addChild(geometry.clone(recursive: true)) }
        if let gate = state.gateLayer { model.addChild(gate.clone(recursive: true)) }
        if let landscape = state.landscapeLayer { model.addChild(landscape.clone(recursive: true)) }
        let nightLayers = [center.night, streets.night, park.night, state.mirQuarterLayers?.night].compactMap { $0 }
        for layer in nightLayers {
            let copy = layer.clone(recursive: true)
            copy.isEnabled = phase != .day
            copy.components.set(OpacityComponent(opacity: phase == .sunset ? 0.35 : 1))
            copy.findEntity(named: "ParkReflections")?.isEnabled = false
            model.addChild(copy)
        }
        let overlay = lighting.overlay.clone(recursive: true)
        overlay.isEnabled = phase != .day
        overlay.findEntity(named: "PondReflection")?.isEnabled = false
        model.addChild(overlay)
        pond = try? MirPondRenderer(assets: pondAssets)
        model.addChild(pondAssets.root)
        let bounds = model.visualBounds(relativeTo: model)
        guard let scale = TabletopScale(min: bounds.min, max: bounds.max) else {
            throw ContentFailure(code: "TABLETOP_SIZE")
        }
        self.scale = scale

        let key = DirectionalLight()
        key.light.intensity = phase == .night ? 420 : 1530
        key.light.color = phase == .night ? UIColor(red: 0.57, green: 0.69, blue: 1, alpha: 1)
            : UIColor(red: 1, green: 0.82, blue: 0.65, alpha: 1)
        key.look(at: .zero, from: phase == .night ? [120, 340, -190] : [-410, 66, -125], relativeTo: nil)
        model.addChild(key)
        model.position = -scale.floorCenter
        stage.addChild(model)
        transform(width: TabletopScale.defaultWidth, yaw: 0)
    }

    func transform(width: Float, yaw: Float) {
        stage.scale = SIMD3(repeating: scale.scale(for: width))
        stage.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
    }
}
