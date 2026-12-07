import Foundation
import simd

struct CityOrbitFraming {
    static let horizontalFOV: Float = 48
    static let elevation: Float = .pi * 0.23
    // The mapped square and its two churches in the scene's east/up/south frame.
    // The outer edge of the expanded terrain remains available by zooming out.
    static let marketCorners: [SIMD3<Float>] = [Float(-522), -350].flatMap { x in
        [Float(0), 25].flatMap { y in
            [Float(-410), -163].map { z in SIMD3(x, y, z) }
        }
    }

    struct Region {
        let center: SIMD3<Float>
        let distance: Float

        init?(points: [SIMD3<Float>]) {
            guard let first = points.first else { return nil }
            let minimum = points.reduce(first, simd_min)
            let maximum = points.reduce(first, simd_max)
            center = (minimum + maximum) / 2

            // Allow a 30-point margin on either side of a 375-point portrait viewport.
            let slope = tan(CityOrbitFraming.horizontalFOV * .pi / 360) * 0.84
            let radialAllowance = hypot(cos(CityOrbitFraming.elevation), 1 / slope)
            let verticalAllowance = sin(CityOrbitFraming.elevation)
            distance = points.map { point in
                let offset = point - (minimum + maximum) / 2
                // Maximizing the perspective fit over all azimuths gives a
                // constant distance as the user rotates around the scene.
                return hypot(offset.x, offset.z) * radialAllowance + offset.y * verticalAllowance
            }.max() ?? 0
        }
    }

    let overview: Region
    let near: Region
    private let subjects: [SIMD3<Float>]
    private let subjectCenter: SIMD3<Float>

    init(overview: Region, near: Region, castleCorners: [SIMD3<Float>]) {
        self.overview = overview
        self.near = near
        let subjects = castleCorners + Self.marketCorners
        self.subjects = subjects
        let origin = Self.marketCorners[0]
        subjectCenter = (subjects.reduce(origin, simd_min) + subjects.reduce(origin, simd_max)) / 2
    }

    func camera(at nominalDistance: Float, azimuth: Float, viewport: CGSize) -> (target: SIMD3<Float>, distance: Float) {
        if nominalDistance < 350 {
            let progress = max(0, (nominalDistance - 210) / 140)
            let target = CityViewpoint.castleCenter + (near.center - CityViewpoint.castleCenter) * progress
            return (target, 210 + (near.distance - 210) * progress)
        }
        let overviewDistance = fittedDistance(azimuth: azimuth, viewport: viewport)
        if nominalDistance <= 550 {
            let progress = (nominalDistance - 350) / 200
            return (near.center + (subjectCenter - near.center) * progress,
                    near.distance + (overviewDistance - near.distance) * progress)
        }
        let progress = (nominalDistance - 550) / 200
        return (subjectCenter + (overview.center - subjectCenter) * min(1, progress),
                overviewDistance + (max(overview.distance, overviewDistance) - overviewDistance) * progress)
    }

    private func fittedDistance(azimuth: Float, viewport: CGSize) -> Float {
        let direction = Self.direction(azimuth: azimuth)
        let right = SIMD3(cos(azimuth), 0, -sin(azimuth))
        let up = simd_cross(direction, right)
        let halfSlope = tan(Self.horizontalFOV * .pi / 360)
        let horizontal = halfSlope * 0.81
        let aspect = Float(viewport.height / max(1, viewport.width))
        let vertical = halfSlope * max(1, aspect) * 0.68
        return subjects.reduce(near.distance) { distance, point in
            let offset = point - subjectCenter
            let margin = max(abs(simd_dot(offset, right)) / horizontal, abs(simd_dot(offset, up)) / vertical)
            return max(distance, simd_dot(offset, direction) + margin)
        }
    }

    static func direction(azimuth: Float) -> SIMD3<Float> {
        SIMD3(cos(elevation) * sin(azimuth), sin(elevation), cos(elevation) * cos(azimuth))
    }
}
