import CoreGraphics
import Foundation
import simd

struct NesvizhBaseFraming {
    let rim: [SIMD3<Float>]
    let underside: [SIMD3<Float>]
    let subjects: [SIMD3<Float>]
    let target: SIMD3<Float>
    let footprint: MapFootprint
    private let horizontalFOV: Float
    private let pitch: Float

    private struct Boundary: Decodable {
        let sceneSHA256: String
        let originWGS84: [Double]
        let rim: [SIMD3<Float>]
        let underside: [SIMD3<Float>]
        let cameraTarget: SIMD3<Float>
        let horizontalFOVDegrees: Float
        let pitchDegrees: Float
    }

    static func load(sceneResource: String, anchors: NesvizhAnchors) throws -> Self {
        let raw = try PackageReader.checkedSceneBytes(name: "Nesvizh.10.boundary", extension: "json")
        let boundary = try JSONDecoder().decode(Boundary.self, from: raw)
        let hash = String(decoding: try PackageReader.data(sceneResource, ext: "sha256"), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard boundary.sceneSHA256 == hash, boundary.originWGS84 == anchors.originWGS84 else {
            throw ContentFailure(code: "NESVIZH_BASE_HASH")
        }
        return try Self(boundary: boundary,
                        landmarks: NesvizhLandmark.allCases.compactMap { anchors.roof(of: $0) })
    }

    private init(boundary: Boundary, landmarks: [SIMD3<Float>]) throws {
        let rim = boundary.rim
        let underside = boundary.underside
        guard rim.count >= 12, underside.count >= 12 else { throw ContentFailure(code: "NESVIZH_BASE_BOUNDARY") }
        let points = rim + underside
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
            throw ContentFailure(code: "NESVIZH_BASE_BOUNDARY")
        }
        let minimum = points.reduce(points[0], simd_min)
        let maximum = points.reduce(points[0], simd_max)
        let extent = maximum - minimum
        let top = rim.map(\.y).max() ?? 0
        let aim = boundary.cameraTarget
        guard extent.x > 800, extent.z > 450, extent.y > 1,
              (20...80).contains(boundary.horizontalFOVDegrees), (20...65).contains(boundary.pitchDegrees),
              (0..<3).allSatisfy({ (minimum[$0]...maximum[$0]).contains(aim[$0]) }),
              underside.allSatisfy({ $0.y <= top }),
              landmarks.allSatisfy({
                  (minimum.x...maximum.x).contains($0.x) && (minimum.z...maximum.z).contains($0.z)
              }) else { throw ContentFailure(code: "NESVIZH_BASE_BOUNDARY") }
        self.rim = rim
        footprint = MapFootprint(ring: rim.map { SIMD2($0.x, $0.z) })
        self.underside = underside
        subjects = points + landmarks
        target = aim
        horizontalFOV = boundary.horizontalFOVDegrees
        pitch = boundary.pitchDegrees * .pi / 180
    }

    func orbit(in size: CGSize, azimuth: Float, scale: Float = 1) -> NesvizhOrbit {
        let width = max(1, Float(size.width))
        let height = max(1, Float(size.height))
        let horizontalSlope = tan(horizontalFOV * .pi / 360)
        let horizontalInset = max(32, width * 0.09)
        let verticalInset = max(36, height * 0.09)
        let horizontal = horizontalSlope * max(0.1, 1 - 2 * horizontalInset / width)
        let vertical = horizontalSlope * height / width * max(0.1, 1 - 2 * verticalInset / height)
        let basis = NesvizhOrbit(target: target, distance: 0, azimuth: azimuth, pitch: pitch, horizontalFOV: horizontalFOV)
        let distance = subjects.reduce(Float(0)) { distance, point in
            let offset = point - target
            let required = max(abs(simd_dot(offset, basis.right)) / horizontal,
                               abs(simd_dot(offset, basis.up)) / vertical)
            return max(distance, simd_dot(offset, basis.backward) + required)
        }
        return NesvizhOrbit(target: target, distance: distance * scale, azimuth: azimuth,
                            pitch: pitch, horizontalFOV: horizontalFOV)
    }
}
