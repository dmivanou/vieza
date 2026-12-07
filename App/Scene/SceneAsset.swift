import Foundation
import RealityKit
import os

enum SceneAsset {
    case prototype(SceneData)
    case blender(Entity)
}

enum SceneSource: String {
    case prototype, blender, city, expandedCity, artCity

    var usesExpandedOrbit: Bool { self == .expandedCity || self == .artCity }
    var supportsCityViews: Bool { self == .city || usesExpandedOrbit }

    var usdzResourceName: String? {
        switch self {
        case .prototype: nil
        case .blender: "Mir-masonry-mobile"
        case .city: "Mir-city-mobile"
        case .expandedCity: "Mir-city-expanded-mobile"
        case .artCity: "Mir-city-art-mobile"
        }
    }

    var label: String {
        switch self {
        case .prototype: "Прототип"
        case .blender: "Blender"
        case .city: "Mir-city"
        case .expandedCity: "Mir-city · расширенная сцена"
        case .artCity: "Mir-city · материалы и свет"
        }
    }
}

enum SceneProfile {
    static let signposter = OSSignposter(subsystem: "by.dima.vieza", category: "SceneProfile")

    static func opened(_ source: SceneSource) {
        signposter.emitEvent("SceneOpenRequested", "\(source.rawValue, privacy: .public)")
    }

    static func mounted(_ source: SceneSource) {
        signposter.emitEvent("SceneMounted", "\(source.rawValue, privacy: .public)")
    }

    static func closed(_ source: SceneSource) {
        signposter.emitEvent("SceneCloseRequested", "\(source.rawValue, privacy: .public)")
    }

    static func unmounted(_ source: SceneSource) {
        signposter.emitEvent("SceneUnmounted", "\(source.rawValue, privacy: .public)")
    }

    static func thermal(_ state: ProcessInfo.ThermalState) {
        signposter.emitEvent("ThermalState", "\(state.rawValue)")
    }
}
