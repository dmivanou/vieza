#if VIEZA_LIDA_CONNECTIONS
import Foundation
import RealityKit
import simd

struct LidaConnections {
    enum Place: String, CaseIterable, Identifiable, Decodable {
        case parking, gate, grill

        var id: String { rawValue }
        var title: String {
            switch self {
            case .parking: "Парковка у проспекта Победы"
            case .gate: "Западные ворота"
            case .grill: "Гриль-бар 1323"
            }
        }

        var shortTitle: String {
            switch self {
            case .parking: "Парковка"
            case .gate: "Ворота"
            case .grill: "1323"
            }
        }

        var symbol: String {
            switch self {
            case .parking: "parkingsign"
            case .gate: "door.left.hand.open"
            case .grill: "fork.knife"
            }
        }
    }

    struct Camera: Decodable {
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        let horizontalFOVDegrees: Float

        var orbit: NesvizhOrbit {
            NesvizhOrbit(eye: eye, target: target, horizontalFOV: horizontalFOVDegrees)
        }

        var isValid: Bool {
            eye.indices.allSatisfy { eye[$0].isFinite && target[$0].isFinite }
                && simd_distance(eye, target) > 1 && (10...110).contains(horizontalFOVDegrees)
        }
    }

    struct Spot: Decodable {
        let id: Place
        let position: SIMD3<Float>
        let note: String
        let camera: Camera
    }

    private struct Manifest: Decodable {
        let overview: Camera
        let spots: [Spot]
        let segments: [[SIMD3<Float>]]
        let legs: [[[SIMD3<Float>]]]
        let guidance: String
        let asset: String
    }

    let overview: NesvizhOrbit
    let spots: [Spot]
    let segments: [[SIMD3<Float>]]
    let legs: [[[SIMD3<Float>]]]
    let guidance: String
    let model: Entity

    @MainActor
    static func load() async throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Lida-13-connections", extension: "json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: bytes)
        guard manifest.overview.isValid, !manifest.guidance.isEmpty,
              manifest.spots.count == Place.allCases.count, Set(manifest.spots.map(\.id)) == Set(Place.allCases),
              manifest.spots.allSatisfy({ spot in
                  spot.camera.isValid && !spot.note.isEmpty && spot.position.indices.allSatisfy { spot.position[$0].isFinite }
              }), !manifest.segments.isEmpty, manifest.legs.count == 2,
              manifest.legs.allSatisfy({ !$0.isEmpty }),
              (manifest.segments + manifest.legs.flatMap { $0 }).allSatisfy({ points in
                  points.count > 1 && points.allSatisfy { point in point.indices.allSatisfy { point[$0].isFinite } }
                      && zip(points, points.dropFirst()).allSatisfy { a, b in hypot(b.x - a.x, b.z - a.z) > 0.01 }
              }) else { throw ContentFailure(code: "LIDA_CONNECTIONS") }
        let url = try await PackageReader.blenderURL(name: manifest.asset, forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        return Self(overview: manifest.overview.orbit, spots: manifest.spots, segments: manifest.segments,
                    legs: manifest.legs, guidance: manifest.guidance, model: model)
    }
}
#endif
