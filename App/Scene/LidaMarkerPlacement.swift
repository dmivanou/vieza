#if VIEZA_LIDA
import CoreGraphics
import simd

struct LidaCastleBounds: Decodable {
    let minimum: SIMD3<Float>
    let maximum: SIMD3<Float>

    func project(worldToCamera: simd_float4x4, horizontalFOV: Float, size: CGSize) -> LidaCastleSilhouette {
        guard size.width > 0, size.height > 0 else { return .init(points: []) }
        let corners = (0..<8).map { mask in
            let point = SIMD3(mask & 1 == 0 ? minimum.x : maximum.x,
                              mask & 2 == 0 ? minimum.y : maximum.y,
                              mask & 4 == 0 ? minimum.z : maximum.z)
            return worldToCamera * SIMD4(point, 1)
        }
        let near: Float = 0.08
        var visible = corners.filter { $0.z <= -near }
        // A corner alone cannot describe the visible part when a face crosses the near plane.
        for index in corners.indices {
            for axis in [1, 2, 4] where index & axis == 0 {
                let a = corners[index]
                let b = corners[index | axis]
                if (a.z < -near) != (b.z < -near) {
                    visible.append(a + (b - a) * ((-near - a.z) / (b.z - a.z)))
                }
            }
        }
        let focal = Float(size.width) / (2 * tan(horizontalFOV * .pi / 360))
        let points = visible.map {
            CGPoint(x: size.width / 2 + CGFloat(-$0.x * focal / $0.z),
                    y: size.height / 2 + CGFloat($0.y * focal / $0.z))
        }
        return .init(points: points)
    }
}

struct LidaCastleSilhouette {
    let boundary: [CGPoint]

    init(points: [CGPoint]) {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var result: [CGPoint] = []
            for point in points where point != result.last {
                while result.count >= 2,
                      Self.turn(result[result.count - 2], result[result.count - 1], point) <= 0 {
                    result.removeLast()
                }
                result.append(point)
            }
            return result
        }
        boundary = sorted.count < 3 ? sorted :
            Array(half(sorted).dropLast()) + Array(half(Array(sorted.reversed())).dropLast())
    }

    private static func turn(_ a: CGPoint, _ b: CGPoint, _ point: CGPoint) -> CGFloat {
        (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
    }

    func distance(to point: CGPoint) -> CGFloat {
        guard let last = boundary.last else { return .infinity }
        var start = last
        var inside = boundary.count >= 3
        var closest = CGFloat.infinity
        for end in boundary {
            if Self.turn(start, end, point) < 0 { inside = false }
            closest = min(closest, LidaMarkerPlacement.distance(point, from: start, to: end))
            start = end
        }
        return inside ? 0 : closest
    }

    func intersectsLeader(from start: CGPoint, to end: CGPoint) -> Bool {
        guard let last = boundary.last else { return false }
        let clearance: CGFloat = 2
        if distance(to: start) <= clearance || distance(to: end) <= clearance { return true }
        var a = last
        for b in boundary {
            let sides = (Self.turn(a, b, start), Self.turn(a, b, end))
            let ends = (Self.turn(start, end, a), Self.turn(start, end, b))
            if sides.0 * sides.1 < 0 && ends.0 * ends.1 < 0 { return true }
            if LidaMarkerPlacement.distance(b, from: start, to: end) <= clearance { return true }
            a = b
        }
        return false
    }

    #if VIEZA_LIDA_CASTLE_STREET
    static func facadeLeaderEnd(from center: CGPoint, to anchor: CGPoint,
                                avoiding facades: [Self]) -> CGPoint? {
        var end = anchor
        let targets = facades.filter { $0.distance(to: anchor) <= 2 }
        if !targets.isEmpty {
            // Stop at the near edge of the target facade. The marker still uses the real POI.
            var outside: CGFloat = 0
            var inside: CGFloat = 1
            for _ in 0..<12 {
                let t = (outside + inside) / 2
                let point = CGPoint(x: center.x + (anchor.x - center.x) * t,
                                    y: center.y + (anchor.y - center.y) * t)
                if targets.contains(where: { $0.distance(to: point) <= 2 }) {
                    inside = t
                } else {
                    outside = t
                    end = point
                }
            }
        }
        guard !facades.contains(where: { $0.intersectsLeader(from: center, to: end) }) else { return nil }
        return end
    }
    #endif
}

enum LidaMarkerPlacement {
    static let silhouetteClearance: CGFloat = 26
    static let hitSize: CGFloat = 46

    struct Pin {
        let anchor: CGPoint
        let center: CGPoint
    }

    #if VIEZA_LIDA_NIGHT
    static func litPavement(around target: SIMD3<Float>, worldToCamera: simd_float4x4,
                            horizontalFOV: Float, size: CGSize) -> CGRect? {
        let area = LidaCastleBounds(minimum: target - [5, 0, 5], maximum: target + [5, 0, 5])
        let screen = area.project(worldToCamera: worldToCamera, horizontalFOV: horizontalFOV, size: size)
        guard let xMin = screen.boundary.map(\.x).min(), let xMax = screen.boundary.map(\.x).max(),
              let yMin = screen.boundary.map(\.y).min(), let yMax = screen.boundary.map(\.y).max() else { return nil }
        return CGRect(x: xMin, y: yMin, width: xMax - xMin, height: yMax - yMin).insetBy(dx: -3, dy: -3)
    }
    #endif

    private static let offsets: [CGPoint] = [.zero] + stride(from: 10.0, through: 150.0, by: 10.0).flatMap { radius in
        (0..<16).map { index in
            // Above the anchor first, then to either side.
            let step = Double((index + 1) / 2) * (index.isMultiple(of: 2) ? -1 : 1)
            let angle = step * .pi / 8
            return CGPoint(x: sin(angle) * radius, y: -cos(angle) * radius)
        }
    }

    static func center(anchor: CGPoint, in bounds: CGRect, avoiding silhouette: LidaCastleSilhouette,
                       placed: [Pin], pending: [CGPoint], pavement: [CGRect] = [],
                       approach: [LidaCastleSilhouette] = [], facades: [LidaCastleSilhouette] = [],
                       leaderObstacles: [LidaCastleSilhouette] = [], separatesLeaders: Bool = false) -> CGPoint? {
        var fallback: CGPoint?
        for offset in offsets {
            let center = CGPoint(x: anchor.x + offset.x, y: anchor.y + offset.y)
            guard bounds.contains(center),
                  silhouette.distance(to: center) >= silhouetteClearance,
                  facades.allSatisfy({ $0.distance(to: center) >= silhouetteClearance }),
                  !pavement.contains(where: { $0.insetBy(dx: -hitSize / 2, dy: -hitSize / 2).contains(center) }),
                  approach.allSatisfy({ $0.distance(to: center) >= 33 }),
                  pending.allSatisfy({ hypot($0.x - center.x, $0.y - center.y) >= hitSize / 2 }),
                  placed.allSatisfy({ other in
                      (abs(other.center.x - center.x) >= hitSize + 2 || abs(other.center.y - center.y) >= hitSize + 2)
                          && distance(other.center, from: anchor, to: center) >= 20
                          && distance(center, from: other.anchor, to: other.center) >= 20
                  }) else { continue }
            if (approach + leaderObstacles).contains(where: { $0.intersectsLeader(from: anchor, to: center) })
                || (separatesLeaders && placed.contains { leadersCross(anchor, center, $0.anchor, $0.center) }) {
                if fallback == nil { fallback = center }
                continue
            }
            return center
        }
        return fallback
    }

    private static func leadersCross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func side(_ start: CGPoint, _ end: CGPoint, _ point: CGPoint) -> CGFloat {
            (end.x - start.x) * (point.y - start.y) - (end.y - start.y) * (point.x - start.x)
        }
        return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
    }

    fileprivate static func distance(_ point: CGPoint, from start: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = dx * dx + dy * dy
        let x = point.x - start.x
        let y = point.y - start.y
        let t = length > 0 ? min(1, max(0, (x * dx + y * dy) / length)) : 0
        return hypot(x - t * dx, y - t * dy)
    }
}
#endif
