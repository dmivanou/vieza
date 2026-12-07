import RealityKit

@MainActor
struct CenterSceneLayers {
    let day: Entity
    let night: Entity
    let fixtures: [NightSceneLighting.Fixture]

    static func load() async throws -> Self {
        let dayURL = try await PackageReader.blenderURL(name: "Mir-center-day", forceBadHash: false)
        let nightURL = try await PackageReader.blenderURL(name: "Mir-center-night", forceBadHash: false)
        let fixtures = try await NightSceneLighting.fixtures(named: "Mir-center-lights")
        try Task.checkCancellation()
        let day = try await Entity(contentsOf: dayURL)
        let night = try await Entity(contentsOf: nightURL)
        night.isEnabled = false
        return Self(day: day, night: night, fixtures: fixtures)
    }
}
