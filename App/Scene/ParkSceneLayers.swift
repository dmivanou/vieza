import RealityKit

@MainActor
struct ParkSceneLayers {
    let park: Entity
    let night: Entity

    static func load() async throws -> Self {
        let parkURL = try await PackageReader.blenderURL(name: "Mir-park", forceBadHash: false)
        let nightURL = try await PackageReader.blenderURL(name: "Mir-park-night", forceBadHash: false)
        try Task.checkCancellation()
        let park = try await Entity(contentsOf: parkURL)
        let night = try await Entity(contentsOf: nightURL)
        night.isEnabled = false
        return Self(park: park, night: night)
    }
}
