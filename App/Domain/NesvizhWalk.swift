import Foundation
import simd

struct NesvizhWalk: Decodable, Sendable {
    enum Role: String, Decodable, Sendable {
        case parking, square, church, cafe, palace
    }

    struct Step: Decodable, Sendable {
        let pointIndex: Int
        let placeID: String
        let role: Role
        let title: String
        let instruction: String
        let accessNote: String
        let officialSource: URL
    }

    struct Point: Decodable, Sendable {
        let lat: Double
        let lon: Double
        let height: Float

        var position: Coordinate { Coordinate(lat: lat, lon: lon) }
    }

    struct Bridge: Decodable, Identifiable, Sendable {
        let id: Int64
        let title: String
        let start: Coordinate
        let end: Coordinate
    }

    struct Plan: Decodable, Sendable {
        let cafeID: String?
        let points: [Point]
        let steps: [Step]
        let wayIDs: [Int64]

        var approximateMetres: Int {
            let origin = points[0].position
            let segments = zip(points, points.dropFirst())
            let metres = segments.reduce(0.0) { distance, segment in
                distance + simd_distance(segment.0.position.sceneXZ(relativeTo: origin),
                                         segment.1.position.sceneXZ(relativeTo: origin))
            }
            return Int((metres / 10).rounded()) * 10
        }

        func segment(at index: Int) -> ClosedRange<Int> {
            let start = min(index, steps.count - 2)
            return steps[start].pointIndex...steps[start + 1].pointIndex
        }

        func scenePoints(origin: Coordinate) -> [SIMD3<Float>] {
            points.map { point in
                let xz = point.position.sceneXZ(relativeTo: origin)
                return SIMD3(Float(xz.x), point.height, Float(xz.y))
            }
        }

        func validate(places: [String: Place]) -> Bool {
            let roles = steps.filter { $0.role != .cafe }.map(\.role)
            let cafes = steps.filter { $0.role == .cafe }
            guard roles == [.parking, .square, .church, .palace],
                  cafes.map(\.placeID) == (cafeID.map { [$0] } ?? []),
                  steps.first?.role == .parking, steps.last?.role == .palace,
                  steps.first?.pointIndex == 0, steps.last?.pointIndex == points.count - 1,
                  zip(steps, steps.dropFirst()).allSatisfy({ $0.pointIndex < $1.pointIndex }),
                  !wayIDs.isEmpty, wayIDs.allSatisfy({ $0 > 0 }),
                  let origin = points.first?.position,
                  points.allSatisfy({ $0.position.valid && (-5...5).contains($0.height) }),
                  zip(points, points.dropFirst()).allSatisfy({
                      (0.02...1.6).contains(simd_distance($0.position.sceneXZ(relativeTo: origin),
                                                        $1.position.sceneXZ(relativeTo: origin)))
                  }) else { return false }
            return steps.allSatisfy { step in
                guard !step.title.isEmpty, !step.instruction.isEmpty, !step.accessNote.isEmpty,
                      step.officialSource.scheme == "https", let place = places[step.placeID] else { return false }
                switch step.role {
                case .parking: return place.category == .parking
                case .square: return place.id == "story.nesvizh.town-hall"
                case .church: return place.id == "story.nesvizh.corpus-christi"
                case .palace: return place.id == "story.nesvizh.castle"
                case .cafe: return place.category == .cafe || place.category == .restaurant
                }
            }
        }
    }

    let sceneSHA256: String
    let bridges: [Bridge]
    let plans: [Plan]

    var mainPlan: Plan { plans[0] }

    static func load(in catalogue: Catalogue, sceneResource: String) throws -> Self {
        let resource = sceneResource == "Nesvizh.10" ? "nesvizh.walk.10" : "nesvizh.walk.08"
        let data = try PackageReader.checkedSceneBytes(name: resource, extension: "json")
        let walk = try JSONDecoder().decode(Self.self, from: data)
        let sceneHash = String(decoding: try PackageReader.data(sceneResource, ext: "sha256"), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let places = Dictionary(uniqueKeysWithValues: catalogue.places.map { ($0.id, $0) })
        guard walk.sceneSHA256 == sceneHash,
              let main = walk.plans.first, main.cafeID == nil, walk.plans.count > 1,
              Set(walk.bridges.map(\.id)).count == walk.bridges.count,
              walk.bridges.allSatisfy({ $0.id > 0 && $0.start.valid && $0.end.valid && !$0.title.isEmpty }),
              walk.plans.allSatisfy({ $0.validate(places: places) }),
              let start = main.steps.first?.placeID,
              let finish = main.steps.last?.placeID,
              Set(walk.plans.dropFirst().compactMap(\.cafeID)).count == walk.plans.count - 1,
              walk.plans.allSatisfy({
                  $0.steps.first?.placeID == start && $0.steps.last?.placeID == finish
                  && $0.points.first?.position == main.points.first?.position
                  && $0.points.last?.position == main.points.last?.position
              }) else { throw ContentFailure(code: "NESVIZH_WALK") }
        return walk
    }
}
