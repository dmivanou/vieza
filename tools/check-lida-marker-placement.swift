import Foundation
import simd

private struct Contract: Decodable {
    struct Anchor: Decodable { let xyz: SIMD3<Float> }
    struct Overview: Decodable {
        let target: SIMD3<Float>
        let distanceM: Float
        let elevationDeg: Float
        let horizontalFOVDegrees: Float
    }
    let anchors: [String: Anchor]
    let castleBounds: LidaCastleBounds
    let overview: Overview
}

private struct Audit: Encodable {
    let viewport: String
    let angles: Int
    let scale: Float
    let checkedPins: Int
    let minimumClearancePt: CGFloat
    let maxLeaderPt: CGFloat
    let minimumPinsPerAngle: Int
}

@main
struct CheckLidaMarkerPlacement {
    static func main() throws {
        let contract = try JSONDecoder().decode(Contract.self,
            from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        let anchors = ["CastleCourt", "GediminasLabel", "ChurchLabel"].map { contract.anchors[$0]!.xyz }
        let overview = contract.overview
        let sizes = [CGSize(width: 402, height: 874), CGSize(width: 402, height: 700), CGSize(width: 320, height: 568)]
        var results: [Audit] = []
        for size in sizes {
            for scale: Float in [1, 1.32, 2.5, 6] {
                var minimum = CGFloat.infinity
                var longest = CGFloat.zero
                var minPresent = 3
                var count = 0
                let window = CGRect(origin: .zero, size: size)
                for degrees in 0..<360 {
                    let angle = Float(degrees) * .pi / 180
                    let pitch = overview.elevationDeg * .pi / 180
                    let backward = SIMD3(cos(pitch) * sin(angle), sin(pitch), cos(pitch) * cos(angle))
                    let right = SIMD3(cos(angle), 0, -sin(angle))
                    let up = cross(backward, right)
                    let eye = overview.target + (overview.distanceM / scale) * backward
                    let camera = simd_float4x4(SIMD4(right, 0), SIMD4(up, 0), SIMD4(backward, 0), SIMD4(eye, 1))
                    let projection = simd_inverse(camera)
                    let silhouette = contract.castleBounds.project(worldToCamera: projection,
                        horizontalFOV: overview.horizontalFOVDegrees, size: size)
                    let pending = anchors.compactMap { anchor -> CGPoint? in
                        guard let center = SceneProjection.point(world: anchor, worldToCamera: projection,
                            horizontalFOV: overview.horizontalFOVDegrees, size: size),
                            window.insetBy(dx: 8, dy: 34).contains(center) else { return nil }
                        return center
                    }
                    var placed: [LidaMarkerPlacement.Pin] = []
                    for (index, anchor) in pending.enumerated() {
                        guard let center = LidaMarkerPlacement.center(anchor: anchor,
                            in: window.insetBy(dx: 26, dy: 64), avoiding: silhouette,
                            placed: placed, pending: Array(pending.dropFirst(index + 1))) else { continue }
                        let gap = silhouette.distance(to: center)
                        precondition(gap >= LidaMarkerPlacement.silhouetteClearance)
                        minimum = min(minimum, gap)
                        longest = max(longest, hypot(anchor.x - center.x, anchor.y - center.y))
                        placed.append(.init(anchor: anchor, center: center))
                    }
                    if scale <= 1.32 {
                        precondition(placed.count == 3, "Missing pin at \(degrees)°, scale \(scale), viewport \(size)")
                    }
                    count += placed.count
                    minPresent = min(minPresent, placed.count)
                }
                results.append(Audit(viewport: "\(Int(size.width))×\(Int(size.height))", angles: 360,
                    scale: scale, checkedPins: count, minimumClearancePt: minimum, maxLeaderPt: longest,
                    minimumPinsPerAngle: minPresent))
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(results))
    }
}
