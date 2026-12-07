import CoreGraphics
import simd

struct NesvizhWalkSession {
    let plan: NesvizhWalk.Plan
    let points: [SIMD3<Float>]
    let ribbonWidthScales: [Float]?
    let origin: Coordinate
    var index = 0
    var showsOverview = false
    var zoom: Float = 1
    private var pan: SIMD3<Float> = .zero
    private var bridgeCamera: NesvizhOrbit?

    init(plan: NesvizhWalk.Plan, origin: Coordinate, bridges: [NesvizhWalk.Bridge] = []) {
        self.plan = plan
        self.origin = origin
        let path = plan.scenePoints(origin: origin)
        points = path
        #if VIEZA_SCENE_ROUTES
        // The Bernardine bridge deck in the mobile scene is narrower than
        // the route's standard 3 m outline. Ease the width on both approaches.
        if let bridge = bridges.first(where: { $0.id == 385423664 }) {
            let start = bridge.start.sceneXZ(relativeTo: origin)
            let end = bridge.end.sceneXZ(relativeTo: origin)
            let length = simd_distance(start, end)
            guard length > 0.01 else {
                ribbonWidthScales = nil
                return
            }
            let direction = (end - start) / length
            let normal = SIMD2(-direction.y, direction.x)
            let narrow: Float = 0.79 / 1.5
            ribbonWidthScales = path.map { point in
                let delta = SIMD2(Double(point.x), Double(point.z)) - start
                guard abs(simd_dot(delta, normal)) < 4 else { return 1 }
                let station = simd_dot(delta, direction)
                let approach = Float(max(0, -station, station - length))
                return narrow + (1 - narrow) * simd_smoothstep(1, 6, approach)
            }
        } else {
            ribbonWidthScales = nil
        }
        #else
        ribbonWidthScales = nil
        #endif
    }

    var step: NesvizhWalk.Step { plan.steps[index] }
    var isLast: Bool { index == plan.steps.count - 1 }
    var segment: ClosedRange<Int> { plan.segment(at: index) }

    mutating func move(to next: Int) {
        guard plan.steps.indices.contains(next) else { return }
        index = next
        showsOverview = false
        zoom = 1
        pan = .zero
        bridgeCamera = nil
    }

    mutating func toggleOverview() {
        showsOverview.toggle()
        zoom = 1
        pan = .zero
        bridgeCamera = nil
    }

    mutating func changeZoom(by scale: Float) {
        zoom = min(max(zoom * scale, 0.48), 2)
    }

    mutating func focus(on bridge: NesvizhWalk.Bridge) {
        let start = bridge.start.sceneXZ(relativeTo: origin)
        let end = bridge.end.sceneXZ(relativeTo: origin)
        let center = (start + end) / 2
        let axis = end - start
        let azimuth = atan2(Float(axis.x), Float(axis.y)) + 0.82
        bridgeCamera = .init(target: SIMD3(Float(center.x), 0.45, Float(center.y)),
                             distance: 83, azimuth: azimuth, pitch: 57 * .pi / 180)
        showsOverview = false
        zoom = 1
        pan = .zero
    }

    mutating func moveMap(by translation: CGSize, in size: CGSize) {
        pan += groundOffset(for: translation, in: size, orbit: orbit(in: size))
    }

    func orbit(in size: CGSize, magnification: Float = 1, translation: CGSize = .zero) -> NesvizhOrbit {
        let fitted = bridgeCamera ?? fittedOrbit(in: size)
        let scale = min(max(zoom / magnification, 0.48), 2)
        let framed = fitted.scaled(scale)
        let pannedTarget = framed.target + pan + groundOffset(for: translation, in: size, orbit: framed)
        return .init(target: pannedTarget, distance: framed.distance, azimuth: framed.azimuth, pitch: framed.pitch)
    }

    private func fittedOrbit(in size: CGSize) -> NesvizhOrbit {
        let relevant = showsOverview ? points[...] : points[segment]
        let limits = relevant.reduce(into: (minimum: points[step.pointIndex], maximum: points[step.pointIndex])) {
            $0.minimum = simd_min($0.minimum, $1)
            $0.maximum = simd_max($0.maximum, $1)
        }
        let target = (limits.minimum + limits.maximum) / 2
        let heading = points[segment.upperBound] - points[segment.lowerBound]
        let azimuth = showsOverview ? Float.zero : atan2(-heading.x, -heading.z)
        let orbit = NesvizhOrbit(target: target, distance: 0, azimuth: azimuth, pitch: 80 * .pi / 180)
        let slope = tan(orbit.horizontalFOV * .pi / 360)
        let horizontal = slope * 0.76
        let vertical = slope * max(0.2, Float(size.height / max(1, size.width))) * 0.71
        let distance = relevant.reduce(Float(55)) { needed, point in
            let offset = point - target
            return max(needed, simd_dot(offset, orbit.backward)
                       + max(abs(simd_dot(offset, orbit.right)) / horizontal, abs(simd_dot(offset, orbit.up)) / vertical))
        }
        return .init(target: target, distance: distance, azimuth: azimuth, pitch: orbit.pitch)
    }

    private func groundOffset(for translation: CGSize, in size: CGSize, orbit: NesvizhOrbit) -> SIMD3<Float> {
        let metres = 2 * orbit.distance * tan(orbit.horizontalFOV * .pi / 360) / Float(max(size.width, 1))
        let horizontalUp = simd_normalize(SIMD3(orbit.up.x, 0, orbit.up.z))
        return metres * (horizontalUp * Float(translation.height) - orbit.right * Float(translation.width))
    }
}
