import Foundation
import RealityKit

@MainActor
struct MirQuarterLayers {
    let geometry: Entity
    let night: Entity

    static func load() async throws -> Self {
        let url = try await PackageReader.blenderURL(name: "Mir-square-37", forceBadHash: false)
        let geometry = try await Entity(contentsOf: url)
        let lightURL = try await PackageReader.blenderURL(name: "Mir-square-37-night", forceBadHash: false)
        let night = try await Entity(contentsOf: lightURL)
        night.isEnabled = false
        return Self(geometry: geometry, night: night)
    }
}
