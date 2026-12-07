import Foundation
import simd

struct MirWalk: Decodable, Sendable {
    struct Point: Decodable, Sendable {
        struct RibbonEdges: Decodable, Sendable {
            let outlineLeft: Float
            let outlineRight: Float
            let fillLeft: Float
            let fillRight: Float

            var valid: Bool { [outlineLeft, outlineRight, fillLeft, fillRight].allSatisfy(\.isFinite) }
        }

        let position: Coordinate
        let height: Float?
        let ribbonEdges: RibbonEdges?

        var scenePosition: SIMD3<Float> {
            let xz = position.sceneXZ
            return SIMD3(Float(xz.x), height ?? 0.25, Float(xz.y))
        }
    }

    struct Step: Decodable, Sendable {
        let pointIndex: Int
        let title: String
        let instruction: String
        let camera: Camera?
    }

    enum DestinationKind: String, Decodable, Sendable {
        case landmark
        case visitorEntrance
        case cafeApproach
    }

    struct Camera: Decodable, Sendable {
        let eye: [Float]
        let target: [Float]
        let horizontalFOV: Float

        var valid: Bool {
            eye.count == 3 && target.count == 3 && (30...90).contains(horizontalFOV)
            && eye.allSatisfy(\.isFinite) && target.allSatisfy(\.isFinite)
        }

        var eyePosition: SIMD3<Float> { SIMD3(eye[0], eye[1], eye[2]) }
        var targetPosition: SIMD3<Float> { SIMD3(target[0], target[1], target[2]) }
    }

    struct Dining: Decodable, Identifiable, Sendable {
        let id: String
        let address: String
        let kind: String
        let sourceIDs: [String]
    }

    let parkingID: String
    let destinationTitle: String
    let destinationKind: DestinationKind
    let destinationPlaceID: String?
    let destinationNote: String
    let accessNote: String
    let sourceIDs: [String]
    let wayIDs: [Int64]
    let overviewCamera: Camera
    let arrivalCamera: Camera
    let dining: [Dining]
    let points: [Point]
    let steps: [Step]

    var followsTerrain: Bool { destinationKind == .cafeApproach }

    func segment(at index: Int) -> ClosedRange<Int> {
        let start = min(index, steps.count - 2)
        return steps[start].pointIndex...steps[start + 1].pointIndex
    }

    var metres: Int {
        Int(zip(points, points.dropFirst()).reduce(0.0) { total, pair in
            total + simd_distance(pair.0.position.sceneXZ, pair.1.position.sceneXZ)
        }.rounded())
    }

    var approximateMetres: Int { ((metres + 2) / 5) * 5 }

    func highlightedSegment(at step: Int) -> ClosedRange<Int>? {
        guard step > 0, steps.indices.contains(step) else { return nil }
        if step == steps.count - 1 { return steps[step - 1].pointIndex...steps[step].pointIndex }
        return steps[step].pointIndex...steps[step + 1].pointIndex
    }

    func validated(in catalogue: Catalogue, on day: String) throws -> Self {
        let castle = catalogue.stories.first { $0.id == "story.mir.castle" }
        guard let parking = catalogue.pois.first(where: { $0.id == parkingID && $0.category == .parking }),
              castle != nil, !destinationTitle.isEmpty, !destinationNote.isEmpty, !accessNote.isEmpty,
              !sourceIDs.isEmpty, Set(sourceIDs).isSubset(of: Set(catalogue.sources.map(\.id))),
              !wayIDs.isEmpty, wayIDs.allSatisfy({ $0 > 0 }),
              overviewCamera.valid, arrivalCamera.valid,
              !dining.isEmpty, Set(dining.map(\.id)).count == dining.count,
              dining.allSatisfy({ option in
                  catalogue.pois.contains { $0.id == option.id && ($0.category == .cafe || $0.category == .restaurant) }
                  && !option.address.isEmpty && !option.kind.isEmpty && !option.sourceIDs.isEmpty
                  && Set(option.sourceIDs).isSubset(of: Set(catalogue.sources.map(\.id)))
              }),
              points.count >= 3,
              points.allSatisfy({ $0.position.valid && ($0.height?.isFinite ?? true) }),
              steps.count >= 2, steps.first?.pointIndex == 0, steps.last?.pointIndex == points.count - 1,
              zip(steps, steps.dropFirst()).allSatisfy({ $0.0.pointIndex < $0.1.pointIndex }),
              steps.allSatisfy({ !$0.title.isEmpty && !$0.instruction.isEmpty && ($0.camera?.valid ?? true) }),
              let first = points.first, let end = points.last,
              simd_distance(first.position.sceneXZ, parking.position.sceneXZ) < 80,
              let castle, followsTerrain || simd_distance(end.position.sceneXZ, castle.position.sceneXZ) < 160,
              zip(points, points.dropFirst()).allSatisfy({
                  (0.2...150).contains(simd_distance($0.0.position.sceneXZ, $0.1.position.sceneXZ))
              }) else { throw ContentFailure(code: "WALK_GEOMETRY") }
        if destinationKind == .visitorEntrance {
            guard let entrance = castle.route, entrance.allowed(on: day, sources: catalogue.sources),
                  simd_distance(end.position.sceneXZ, entrance.position.sceneXZ) < 8 else {
                throw ContentFailure(code: "WALK_ENTRANCE")
            }
        }
        if followsTerrain {
            guard let destinationPlaceID,
                  let cafe = catalogue.pois.first(where: { $0.id == destinationPlaceID && $0.category == .cafe }),
                  dining.contains(where: { $0.id == destinationPlaceID }),
                  simd_distance(end.position.sceneXZ, cafe.position.sceneXZ) < 25,
                  points.allSatisfy({ $0.height != nil && $0.ribbonEdges?.valid == true }) else {
                throw ContentFailure(code: "WALK_CAFE_APPROACH")
            }
        }
        return self
    }
}
