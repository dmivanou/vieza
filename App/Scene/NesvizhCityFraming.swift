import CoreGraphics
import Foundation
import simd

struct NesvizhCityFraming {
    private struct Control: Decodable {
        let position: Coordinate
        let height: Float
    }

    let subjects: [SIMD3<Float>]
    let target = SIMD3<Float>(-307, 12, 192)

    init(anchors: NesvizhAnchors, walk: NesvizhWalk?) throws {
        let raw = try PackageReader.checkedSceneBytes(name: "Nesvizh.09.footprints", extension: "json")
        let sites = try JSONDecoder().decode([String: [Control]].self, from: raw)
        let expected: Set<String> = ["palace", "moat", "square", "arcades", "church", "parking", "park"]
        let points = sites.values.flatMap { $0 }
        guard Set(sites.keys) == expected, sites.values.allSatisfy({ $0.count >= 3 }),
              points.allSatisfy({ $0.position.valid && (0...40).contains($0.height) }) else {
            throw ContentFailure(code: "NESVIZH_CITY_FOOTPRINTS")
        }
        let footprints = points.map { point in
            let xz = point.position.sceneXZ(relativeTo: anchors.origin)
            return SIMD3(Float(xz.x), point.height, Float(xz.y))
        }
        let roofs = NesvizhLandmark.allCases.compactMap { anchors.roof(of: $0) }
        let route = walk?.plans.flatMap { $0.scenePoints(origin: anchors.origin) } ?? []
        subjects = footprints + roofs + Self.routeEnvelope(route)
    }

    func orbit(in size: CGSize, azimuth: Float, scale: Float = 1) -> NesvizhOrbit {
        let fov = CityOrbitFraming.horizontalFOV
        let halfSlope = tan(fov * .pi / 360)
        let width = max(1, Float(size.width))
        let aspect = max(1, Float(size.height) / width)
        let elevation: Float = 47.5 * .pi / 180
        let framing = NesvizhOrbit(target: target, distance: 0, azimuth: azimuth,
                                  pitch: elevation, horizontalFOV: fov)
        let horizontal = halfSlope * max(0.15, 1 - 50 / width)
        let vertical = halfSlope * aspect * 0.72
        let fittedDistance = subjects.reduce(Float(850)) { distance, point in
            let offset = point - target
            let margin = max(abs(simd_dot(offset, framing.right)) / horizontal, abs(simd_dot(offset, framing.up)) / vertical)
            return max(distance, simd_dot(offset, framing.backward) + margin)
        }
        return .init(target: target, distance: fittedDistance * scale, azimuth: azimuth,
                     pitch: elevation, horizontalFOV: fov)
    }

    private static func routeEnvelope(_ points: [SIMD3<Float>]) -> [SIMD3<Float>] {
        guard let lower = points.map(\.y).min(), let upper = points.map(\.y).max() else { return [] }
        let ground: [SIMD2<Float>] = points.map { SIMD2($0.x, $0.z) }
        let sorted = ground.sorted { first, second in
            if first.x == second.x { return first.y < second.y }
            return first.x < second.x
        }
        func chain(_ ordered: some Sequence<SIMD2<Float>>) -> [SIMD2<Float>] {
            var vertices: [SIMD2<Float>] = []
            for point in ordered {
                while vertices.count >= 2 {
                    let a = vertices[vertices.count - 2]
                    let b = vertices[vertices.count - 1]
                    let ab = b - a
                    let ap = point - a
                    if ab.x * ap.y - ab.y * ap.x > 0 { break }
                    vertices.removeLast()
                }
                vertices.append(point)
            }
            return vertices
        }
        // The convex footprint and height range enclose all route points at
        // every azimuth. The orbit only needs to project its boundary vertices.
        let perimeter = chain(sorted).dropLast() + chain(sorted.reversed()).dropLast()
        return perimeter.flatMap { point in
            [SIMD3(point.x, lower, point.y), SIMD3(point.x, upper, point.y)]
        }
    }
}
