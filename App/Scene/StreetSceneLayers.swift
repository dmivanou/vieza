import RealityKit

@MainActor
struct StreetSceneLayers {
    let day: Entity
    let night: Entity

    static func load() async throws -> Self {
        let dayURL = try await PackageReader.blenderURL(name: "Mir-streets-day", forceBadHash: false)
        let nightURL = try await PackageReader.blenderURL(name: "Mir-streets-night", forceBadHash: false)
        try Task.checkCancellation()
        let day = try await Entity(contentsOf: dayURL)
        let night = try await Entity(contentsOf: nightURL)
        night.isEnabled = false
        return Self(day: day, night: night)
    }
}
