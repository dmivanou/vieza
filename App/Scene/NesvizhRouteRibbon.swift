import RealityKit
import simd
import UIKit

@MainActor
final class RouteRibbon {
    let root = Entity()
    private var planID: String?
    private var legs: [Int: ModelEntity] = [:]
    private var highlighted: Int?
    #if VIEZA_LIDA_CONNECTIONS
    private var connectionFills: [ModelEntity] = []
    private var connectionDimmed = false
    #endif
    private let active = UnlitMaterial(color: UIColor(red: 1, green: 0.79, blue: 0.31, alpha: 1))
    private let inactive = UnlitMaterial(color: UIColor(red: 0.85, green: 0.73, blue: 0.48, alpha: 1))

    func update(_ walk: NesvizhWalkSession?) {
        guard let walk else {
            hide()
            return
        }
        update(id: walk.plan.cafeID ?? "default", points: walk.points, stepCount: walk.plan.steps.count,
               index: walk.index, segment: { walk.plan.segment(at: $0) }, halfWidths: (1.5, 0.85),
               widthScales: walk.ribbonWidthScales)
    }

    func update(_ walk: MirWalk, index: Int) {
        update(id: walk.parkingID, points: walk.points.map(\.scenePosition), stepCount: walk.steps.count,
               index: index, segment: { walk.segment(at: $0) }, halfWidths: (0.48, 0.31),
               edges: { walk.points.compactMap(\.ribbonEdges) })
    }

    func hide() {
        guard planID != nil else { return }
        removePreviousPlan()
        planID = nil
    }

    #if VIEZA_LIDA_CONNECTIONS
    // Each published segment gets its own mesh. Gaps are intentionally left open.
    func showConnections(_ segments: [[SIMD3<Float>]]) {
        removePreviousPlan()
        planID = nil
        let edge = UnlitMaterial(color: UIColor(red: 0.14, green: 0.22, blue: 0.19, alpha: 1))
        for points in segments where points.count > 1 {
            let range = 0...(points.count - 1)
            if let backing = Self.mesh(points, range: range, halfWidth: 0.61, lift: 0,
                                       edges: nil, isOutline: true, widthScales: nil) {
                root.addChild(ModelEntity(mesh: backing, materials: [edge]))
            }
            if let fill = Self.mesh(points, range: range, halfWidth: 0.44, lift: 0.026,
                                    edges: nil, isOutline: false, widthScales: nil) {
                let strip = ModelEntity(mesh: fill, materials: [active])
                root.addChild(strip)
                connectionFills.append(strip)
            }
        }
    }

    func dimConnection(_ dimmed: Bool) {
        guard connectionDimmed != dimmed else { return }
        connectionDimmed = dimmed
        let material = dimmed
            ? UnlitMaterial(color: UIColor(red: 0.71, green: 0.57, blue: 0.37, alpha: 1)) : active
        for strip in connectionFills { strip.model?.materials = [material] }
    }
    #endif

    private func update(id: String, points: @autoclosure () -> [SIMD3<Float>], stepCount: Int,
                        index: Int, segment: (Int) -> ClosedRange<Int>, halfWidths: (Float, Float),
                        edges: (() -> [MirWalk.Point.RibbonEdges])? = nil, widthScales: [Float]? = nil) {
        if id != planID {
            removePreviousPlan()
            planID = id
            let path = points()
            let measuredEdges = edges?()
            let outline = UnlitMaterial(color: UIColor(red: 0.10, green: 0.24, blue: 0.19, alpha: 1))
            for index in 0..<(stepCount - 1) {
                let range = segment(index)
                if let backing = Self.mesh(path, range: range, halfWidth: halfWidths.0,
                                           lift: 0, edges: measuredEdges, isOutline: true, widthScales: widthScales) {
                    root.addChild(ModelEntity(mesh: backing, materials: [outline]))
                }
                if let mesh = Self.mesh(path, range: range, halfWidth: halfWidths.1,
                                        lift: 0.035, edges: measuredEdges, isOutline: false, widthScales: widthScales) {
                    let leg = ModelEntity(mesh: mesh, materials: [inactive])
                    root.addChild(leg)
                    legs[index] = leg
                }
            }
        }
        let index = min(index, stepCount - 2)
        guard highlighted != index else { return }
        for (legIndex, leg) in legs {
            leg.model?.materials = [legIndex == index ? active : inactive]
            leg.position.y = legIndex == index ? 0.03 : 0
        }
        highlighted = index
    }

    private func removePreviousPlan() {
        root.children.removeAll()
        legs = [:]
        highlighted = nil
        #if VIEZA_LIDA_CONNECTIONS
        connectionFills.removeAll()
        connectionDimmed = false
        #endif
    }

    private static func mesh(_ points: [SIMD3<Float>], range: ClosedRange<Int>, halfWidth: Float, lift: Float,
                             edges: [MirWalk.Point.RibbonEdges]?, isOutline: Bool, widthScales: [Float]?) -> MeshResource? {
        guard range.count >= 2 else { return nil }
        let profiled = edges?.count == points.count
        let lower = profiled ? 0 : range.lowerBound
        let upper = profiled ? points.count - 1 : range.upperBound
        let columns: UInt32 = profiled ? 3 : 2
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for index in range {
            let point = points[index]
            let preceding = points[max(lower, index - 1)]
            let following = points[min(upper, index + 1)]
            var chord = following - preceding
            chord.y = 0
            if simd_length_squared(chord) < 0.0001 {
                chord = index == lower ? following - point : point - preceding
            }
            let width = halfWidth * (widthScales?[index] ?? 1)
            let lateral = simd_normalize(SIMD3(-chord.z, 0, chord.x)) * width
            let center = point + SIMD3(0, lift, 0)
            var left = center - lateral
            var right = center + lateral
            if profiled, let edge = edges?[index] {
                left.y = (isOutline ? edge.outlineLeft : edge.fillLeft) + lift
                right.y = (isOutline ? edge.outlineRight : edge.fillRight) + lift
            }
            vertices.append(left)
            if profiled { vertices.append(center) }
            vertices.append(right)
            if index > range.lowerBound {
                let n = UInt32(index - range.lowerBound) * columns
                for column in 0..<(columns - 1) {
                    let a = n - columns + column
                    let b = n + column
                    indices.append(contentsOf: [a, a + 1, b, b, a + 1, b + 1])
                }
            }
        }
        var descriptor = MeshDescriptor(name: "Walking route")
        descriptor.positions = MeshBuffer(vertices)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
