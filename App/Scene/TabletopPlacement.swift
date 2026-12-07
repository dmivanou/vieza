import Foundation
import simd

struct TabletopScale {
    static let defaultWidth: Float = 0.55
    static let allowedWidth: ClosedRange<Float> = 0.30...0.85
    let longestSide: Float
    let floorCenter: SIMD3<Float>

    init?(min: SIMD3<Float>, max: SIMD3<Float>) {
        let span = max - min
        let width = Swift.max(span.x, span.z)
        guard width.isFinite, width > 0, span.x >= 0, span.y >= 0, span.z >= 0,
              (0..<3).allSatisfy({ min[$0].isFinite && max[$0].isFinite }) else { return nil }
        longestSide = width
        floorCenter = [(min.x + max.x) / 2, min.y, (min.z + max.z) / 2]
    }

    func scale(for width: Float) -> Float {
        Self.clampedWidth(width) / longestSide
    }

    static func clampedWidth(_ width: Float) -> Float {
        guard width.isFinite else { return defaultWidth }
        return min(allowedWidth.upperBound, max(allowedWidth.lowerBound, width))
    }
}

struct TabletopPlacement: Equatable {
    enum Stage: Equatable { case scanning, ready, placed, interrupted }
    private(set) var stage: Stage = .scanning
    private(set) var hasAnchor = false

    mutating func observe(tracking: Bool, horizontalSurface: Bool) {
        if hasAnchor {
            stage = tracking ? .placed : .interrupted
        } else {
            stage = tracking && horizontalSurface ? .ready : .scanning
        }
    }

    mutating func place(tracking: Bool, horizontalSurface: Bool) -> Bool {
        guard !hasAnchor, tracking, horizontalSurface else { return false }
        hasAnchor = true
        stage = .placed
        return true
    }

    mutating func interrupt() { stage = .interrupted }

    mutating func reset() { self = Self() }
}
