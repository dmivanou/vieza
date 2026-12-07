import CoreGraphics
import Foundation
import simd

struct MapFootprint {
    let ring: [SIMD2<Float>]

    static func loadMir() throws -> Self {
        struct Package: Decodable {
            let parkSHA256: String
            let ring: [SIMD2<Float>]
        }
        let bytes = try PackageReader.checkedSceneBytes(name: "mir.navigation-boundary", extension: "json")
        let package = try JSONDecoder().decode(Package.self, from: bytes)
        let park = String(decoding: try PackageReader.data("Mir-park", ext: "sha256"), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard package.parkSHA256 == park, package.ring.count >= 3,
              package.ring.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw ContentFailure(code: "MIR_NAVIGATION_BOUNDARY")
        }
        return Self(ring: package.ring)
    }

    init(ring: [SIMD2<Float>]) {
        self.ring = ring.first == ring.last ? Array(ring.dropLast()) : ring
    }

    func contains(_ point: SIMD2<Float>) -> Bool {
        guard let last = ring.last, ring.count >= 3 else { return false }
        var inside = false
        var a = last
        for b in ring {
            if (a.y > point.y) != (b.y > point.y),
               point.x < a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y) {
                inside.toggle()
            }
            a = b
        }
        return inside
    }

    /// Stops at the first exit, even when the drag would re-enter a concave outline.
    func moving(from start: SIMD2<Float>, toward end: SIMD2<Float>) -> SIMD2<Float> {
        guard let last = ring.last, contains(start), end.x.isFinite, end.y.isFinite else { return start }
        let movement = end - start
        let length = simd_length(movement)
        guard length > 0 else { return start }
        var crossings: [Float] = [0, 1]
        var a = last
        for b in ring {
            let edge = b - a
            let divisor = Self.cross(movement, edge)
            if abs(divisor) > 0.00001 {
                let offset = a - start
                let travel = Self.cross(offset, edge) / divisor
                let alongEdge = Self.cross(offset, movement) / divisor
                if travel > 0, travel < 1, alongEdge >= 0, alongEdge <= 1 { crossings.append(travel) }
            }
            a = b
        }
        crossings.sort()
        for (left, right) in zip(crossings, crossings.dropFirst()) where right - left > 0.000001 {
            if !contains(start + movement * ((left + right) * 0.5)) {
                let boundary = start + movement * max(0, left - 0.35 / length)
                return contains(boundary) ? boundary : start
            }
        }
        if contains(end) { return end }
        let inset = start + movement * max(0, 1 - 0.35 / length)
        return contains(inset) ? inset : start
    }

    private static func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        a.x * b.y - a.y * b.x
    }

    static func ground(at point: CGPoint, in size: CGSize, camera: simd_float4x4,
                       horizontalFOV: Float, height: Float = 0) -> SIMD2<Float>? {
        guard size.width > 0, size.height > 0 else { return nil }
        let slope = tan(horizontalFOV * .pi / 360)
        let x = Float((2 * point.x - size.width) / size.width) * slope
        let y = Float((size.height - 2 * point.y) / size.width) * slope
        let ray = -camera.columns.2 + camera.columns.0 * x + camera.columns.1 * y
        guard ray.y < -0.0001 else { return nil }
        let eye = camera.columns.3
        let t = (height - eye.y) / ray.y
        guard t > 0 else { return nil }
        return SIMD2(eye.x + t * ray.x, eye.z + t * ray.z)
    }

    static func mirroredMovement(_ delta: CGPoint, in size: CGSize, camera: simd_float4x4,
                                 horizontalFOV: Float, height: Float) -> SIMD2<Float>? {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let dragged = CGPoint(x: center.x + delta.x, y: center.y + delta.y)
        guard let a = ground(at: center, in: size, camera: camera, horizontalFOV: horizontalFOV, height: height),
              let b = ground(at: dragged, in: size, camera: camera, horizontalFOV: horizontalFOV, height: height)
        else { return nil }
        return a - b
    }
}
