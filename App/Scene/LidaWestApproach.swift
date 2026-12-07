#if VIEZA_LIDA_WEST
import CoreGraphics
import Foundation
import simd

struct LidaWestApproach: Decodable {
    let openingFacade: [SIMD3<Float>]
    let route: [SIMD3<Float>]

    static func load() throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "Lida-11-layout", extension: "json")
        let layout = try JSONDecoder().decode(Self.self, from: bytes)
        guard layout.openingFacade.count == 4, layout.route.count >= 2,
              (layout.openingFacade + layout.route).allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { throw ContentFailure(code: "LIDA_WEST_LAYOUT") }
        return layout
    }

    func screenRegions(azimuth: Float, worldToCamera: simd_float4x4,
                       horizontalFOV: Float, size: CGSize) -> [LidaCastleSilhouette] {
        guard sin(azimuth) < -0.5, size.width > 0, size.height > 0 else { return [] }
        let focal = Float(size.width) / (2 * tan(horizontalFOV * .pi / 360))
        let quads = zip(route, route.dropFirst()).compactMap { a, b -> [SIMD3<Float>]? in
            let offset = SIMD3(b.z - a.z, 0, a.x - b.x)
            guard simd_length_squared(offset) > 0.0001 else { return nil }
            let side = simd_normalize(offset) * 2
            return [a + side, b + side, b - side, a - side]
        }
        return ([openingFacade] + quads).compactMap { polygon in
            let points = polygon.map { worldToCamera * SIMD4($0, 1) }
            let near: Float = -0.08
            var visible: [SIMD4<Float>] = []
            for (a, b) in zip(points, points.dropFirst() + points.prefix(1)) {
                if a.z <= near { visible.append(a) }
                if (a.z <= near) != (b.z <= near) { visible.append(a + (b - a) * ((near - a.z) / (b.z - a.z))) }
            }
            guard !visible.isEmpty else { return nil }
            return LidaCastleSilhouette(points: visible.map { p in
                CGPoint(x: size.width / 2 + CGFloat(-p.x * focal / p.z),
                        y: size.height / 2 + CGFloat(p.y * focal / p.z))
            })
        }
    }

    struct GateLabel {
        let frame: CGRect
        let anchor: CGPoint
        let leaderEnd: CGPoint
        let opacity: Double
    }

    func gateLabel(azimuth: Float, worldToCamera: simd_float4x4, horizontalFOV: Float, size: CGSize,
                   labelSize: CGSize, visibleBounds: CGRect, castle: LidaCastleSilhouette,
                   markers: [(center: CGPoint, anchor: CGPoint?)]) -> GateLabel? {
        let angle = min(1, max(0, (-sin(azimuth) - 0.88) / 0.10))
        guard angle > 0 else { return nil }
        let corners = openingFacade.compactMap {
            SceneProjection.point(world: $0, worldToCamera: worldToCamera, horizontalFOV: horizontalFOV, size: size)
        }
        guard corners.count == 4 else { return nil }
        let anchor = CGPoint(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4)
        guard visibleBounds.contains(anchor) else { return nil }
        let openingWidth = hypot(corners[1].x - corners[0].x, corners[1].y - corners[0].y)
        let opacity = Double(angle) * Double(min(1, max(0, (4.6 - openingWidth) / 1.6)))
        guard opacity > 0 else { return nil }

        let route = Array(screenRegions(azimuth: azimuth, worldToCamera: worldToCamera,
                                       horizontalFOV: horizontalFOV, size: size).dropFirst())
        let halfWidth = labelSize.width / 2
        let halfHeight = labelSize.height / 2
        let occupied = markers.map {
            CGRect(x: $0.center.x - 27, y: $0.center.y - 27, width: 54, height: 54)
        }
        for gap: CGFloat in [8, 15, 23, 34, 48] {
            let x = halfWidth + gap
            let y = halfHeight + gap
            let offsets = [CGPoint(x: x, y: 0), CGPoint(x: x, y: -y * 0.6), CGPoint(x: x, y: y * 0.6),
                           CGPoint(x: 0, y: y), CGPoint(x: -x, y: 0), CGPoint(x: 0, y: -y)]
            for offset in offsets {
                let center = CGPoint(x: anchor.x + offset.x, y: anchor.y + offset.y)
                let frame = CGRect(x: center.x - halfWidth, y: center.y - halfHeight,
                                   width: labelSize.width, height: labelSize.height)
                guard visibleBounds.contains(frame), !castle.overlaps(frame),
                      !route.contains(where: { $0.overlaps(frame) }),
                      !occupied.contains(where: { $0.intersects(frame) }) else { continue }
                let box = LidaCastleSilhouette(points: frame.corners)
                guard !markers.contains(where: { marker in
                    marker.anchor.map { box.intersectsLeader(from: $0, to: marker.center) } ?? false
                }) else { continue }
                let ratio = max(abs(offset.x) / halfWidth, abs(offset.y) / halfHeight)
                let end = CGPoint(x: center.x - offset.x / ratio, y: center.y - offset.y / ratio)
                let length = hypot(end.x - anchor.x, end.y - anchor.y)
                let trim = min(1, 4 / length)
                let afterOpening = CGPoint(x: anchor.x + (end.x - anchor.x) * trim,
                                           y: anchor.y + (end.y - anchor.y) * trim)
                guard !route.contains(where: { $0.intersectsLeader(from: afterOpening, to: end) }),
                      !occupied.contains(where: {
                          LidaCastleSilhouette(points: $0.corners).intersectsLeader(from: anchor, to: end)
                      }) else { continue }
                return .init(frame: frame, anchor: anchor, leaderEnd: end, opacity: opacity)
            }
        }
        return nil
    }
}

private extension LidaCastleSilhouette {
    func overlaps(_ rectangle: CGRect) -> Bool {
        if boundary.contains(where: rectangle.contains) { return true }
        let corners = rectangle.corners
        return zip(corners, corners.dropFirst() + corners.prefix(1)).contains {
            intersectsLeader(from: $0, to: $1)
        }
    }
}

private extension CGRect {
    var corners: [CGPoint] {
        [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY),
         CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
    }
}
#endif
