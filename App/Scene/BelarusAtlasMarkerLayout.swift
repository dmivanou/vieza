#if VIEZA_BELARUS_ATLAS
import CoreGraphics
import simd

enum BelarusAtlasMarkerLayout {
    struct Marker: Identifiable {
        let city: DestinationPicker.City
        let anchor: CGPoint
        let leaderAnchor: CGPoint
        let center: CGPoint
        var id: DestinationPicker.City { city }
    }

    static func place(_ points: [DestinationPicker.City: SIMD3<Float>], orbit: NesvizhOrbit,
                      viewport: CGSize, labelSize: CGSize,
                      miniatureBounds: [DestinationPicker.City: [SIMD3<Float>]] = [:],
                      preferredUncoveredPoints: [CGPoint] = [],
                      previousOffsets: [DestinationPicker.City: CGPoint] = [:],
                      stabilizesNeighborPair: Bool = false, brestCityPoint: CGPoint? = nil,
                      minskCityPoint: CGPoint? = nil) -> [Marker] {
        let window = CGRect(origin: .zero, size: viewport)
        let bounds = window.insetBy(dx: labelSize.width / 2 + 7, dy: labelSize.height / 2 + 7)
        let camera = simd_inverse(orbit.transform)
        let silhouettes = miniatureBounds.compactMapValues { corners -> CGRect? in
            let projected = corners.compactMap { SceneProjection.point(world: $0, worldToCamera: camera,
                                                               horizontalFOV: orbit.horizontalFOV, size: viewport) }
            guard let first = projected.first else { return nil }
            let box = projected.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }.insetBy(dx: -2.5, dy: -2.5)
            return box.intersects(window) ? box : nil
        }
        let visible = DestinationPicker.City.allCases.compactMap { city -> (DestinationPicker.City, CGPoint)? in
            guard let world = points[city],
                  let point = SceneProjection.point(world: world, worldToCamera: camera,
                                                    horizontalFOV: orbit.horizontalFOV, size: viewport),
                  window.insetBy(dx: 5, dy: 5).contains(point) else { return nil }
            return (city, point)
        }
        // The tall pair needs room above and below. A city card shortens the
        // map; use the standard layout there to keep nearby geographic dots clear.
        let lanes = stabilizesNeighborPair && viewport.height >= viewport.width * 1.08
            ? pairLanes(visible, silhouettes: silhouettes, label: labelSize, bounds: bounds,
                        previous: previousOffsets)
            : nil
        // Give neutral city names a slot beside their nearby destination, when space allows.
        func cityLabelSlot(at point: CGPoint?, for city: DestinationPicker.City, width: CGFloat, widthScale: CGFloat) -> CGRect? {
            guard let point, visible.contains(where: { $0.0 == city }) else { return nil }
            let label = CGSize(width: max(width, labelSize.width * widthScale),
                               height: max(23, labelSize.height * 0.50))
            let dx = label.width / 2
            let dy = label.height / 2
            let offsets = [CGPoint(x: 0, y: dy + 14), CGPoint(x: 0, y: -dy - 14),
                           CGPoint(x: -dx - 13, y: 0), CGPoint(x: dx + 13, y: 0),
                           CGPoint(x: -dx - 13, y: dy + 7), CGPoint(x: dx + 13, y: dy + 7),
                           CGPoint(x: -dx - 13, y: -dy - 7), CGPoint(x: dx + 13, y: -dy - 7)]
            return offsets.lazy.map {
                rectangle(at: CGPoint(x: point.x + $0.x, y: point.y + $0.y), label: label)
            }.first { slot in
                window.insetBy(dx: 7, dy: 7).contains(slot)
                    && !silhouettes.values.contains(where: { $0.intersects(slot.insetBy(dx: -2, dy: -2)) })
                    && !preferredUncoveredPoints.contains(where: { slot.insetBy(dx: -6, dy: -6).contains($0) })
            }
        }

        var cityLabelSlots: [CGRect] = []
        #if VIEZA_ATLAS_FORTRESS
        if let slot = cityLabelSlot(at: brestCityPoint, for: .brestFortress, width: 44, widthScale: 0.57) { cityLabelSlots.append(slot) }
        #endif
        #if VIEZA_ATLAS_MINSK
        if let slot = cityLabelSlot(at: minskCityPoint, for: .minskTownHall, width: 56, widthScale: 0.73) { cityLabelSlots.append(slot) }
        #endif

        func candidates(dense: Bool, usePairLanes: Bool, clearsCityLabel: Bool = false) -> [[Marker]] {
            visible.sorted { lhs, rhs in
                #if VIEZA_ATLAS_MINSK
                if (lhs.0 == .minskTownHall) != (rhs.0 == .minskTownHall) { return rhs.0 == .minskTownHall }
                #endif
                #if VIEZA_ATLAS_FORTRESS
                if (lhs.0 == .brestFortress) != (rhs.0 == .brestFortress) { return rhs.0 == .brestFortress }
                #endif
                if usePairLanes, (lhs.0 == .lida) != (rhs.0 == .lida) { return rhs.0 == .lida }
                return lhs.1.x < rhs.1.x
            }.map { city, anchor in
                let previous = previousOffsets[city]
                let lane = usePairLanes ? lanes?.centers[city] : nil
                let previousCenter = previous.map { CGPoint(x: anchor.x + $0.x, y: anchor.y + $0.y) }
                let goal = lane.map { pairGoal($0, from: previousCenter, above: $0.y < anchor.y) }
                let centers: [CGPoint]
                if let lane, let goal {
                    centers = pairCandidates(around: goal, lane: lane, bounds: bounds,
                                             dense: dense, above: lane.y < anchor.y)
                } else {
                    centers = candidateCenters(anchor: anchor, label: labelSize, bounds: bounds,
                                               hasMiniature: silhouettes[city] != nil, dense: dense, previous: previous)
                }
                #if VIEZA_ATLAS_MINSK
                var seen: Set<SIMD2<Double>> = []
                let distinctCenters = centers.filter { seen.insert(SIMD2(Double($0.x), Double($0.y))).inserted }
                #else
                let distinctCenters = centers
                #endif
                return distinctCenters
                    .compactMap { center -> Marker? in
                        let frame = rectangle(at: center, label: labelSize).insetBy(dx: -4, dy: -4)
                        guard visible.allSatisfy({ !frame.contains($0.1) }),
                              silhouettes.values.allSatisfy({ !frame.intersects($0) }) else { return nil }
                        let endpoint = silhouettes[city].map { edge(of: $0, from: anchor, toward: center) } ?? anchor
                        guard silhouettes.allSatisfy({ other, silhouette in
                            other == city || !intersects((endpoint, center), silhouette)
                        }) else { return nil }
                        if clearsCityLabel, cityLabelSlots.contains(where: {
                            frame.intersects($0) || intersects((endpoint, center), $0)
                        }) { return nil }
                        return Marker(city: city, anchor: anchor, leaderAnchor: endpoint, center: center)
                    }
                    .map { marker in
                        let hit = rectangle(at: marker.center, label: labelSize).insetBy(dx: -7, dy: -7)
                        let covered = preferredUncoveredPoints.filter { hit.contains($0) }.count
                        let length = leaderCost(marker.center, anchor)
                        let cost: CGFloat
                        if let goal {
                            let displacement = hypot(marker.center.x - goal.x, marker.center.y - goal.y)
                            let cityClearanceCost = preferredUncoveredPoints.reduce(CGFloat.zero) { total, point in
                                let depth = min(point.x - hit.minX, hit.maxX - point.x,
                                                point.y - hit.minY, hit.maxY - point.y)
                                return total + min(24, max(0, depth) * 1.7)
                            }
                            cost = displacement * 2 + cityClearanceCost
                        } else if let previous {
                            let travel = hypot(marker.center.x - marker.anchor.x - previous.x,
                                               marker.center.y - marker.anchor.y - previous.y)
                            cost = travel * 3 + length * 0.08 + CGFloat(covered) * 4
                        } else {
                            cost = length + CGFloat(covered) * 58
                        }
                        let blocksCityLabel = cityLabelSlots.contains { slot in
                            rectangle(at: marker.center, label: labelSize).insetBy(dx: -4, dy: -4).intersects(slot)
                                || intersects((marker.leaderAnchor, marker.center), slot)
                        }
                        return (cost: cost + (blocksCityLabel ? 100 : 0), marker: marker)
                    }
                    .sorted { $0.cost < $1.cost }
                    .map(\.marker)
            }
        }
        let placed: [Marker]
        if !cityLabelSlots.isEmpty,
           let withCityLabel = separate(candidates(dense: false, usePairLanes: lanes != nil, clearsCityLabel: true)[...],
                                        labelSize: labelSize, placed: [], mirLeft: lanes?.mirLeft) {
            placed = withCityLabel
        } else if let lanes,
           let pairLayout = separate(candidates(dense: false, usePairLanes: true)[...], labelSize: labelSize,
                                     placed: [], mirLeft: lanes.mirLeft)
            ?? separate(candidates(dense: true, usePairLanes: true)[...], labelSize: labelSize,
                        placed: [], mirLeft: lanes.mirLeft) {
            placed = pairLayout
        } else {
            placed = separate(candidates(dense: false, usePairLanes: false)[...], labelSize: labelSize,
                              placed: [], mirLeft: nil)
                ?? separate(candidates(dense: true, usePairLanes: false)[...], labelSize: labelSize,
                            placed: [], mirLeft: nil) ?? []
        }
        // Read in the same order as the catalogue even when left and right swap on rotation.
        return DestinationPicker.City.allCases.compactMap { city in placed.first { $0.city == city } }
    }

    private static func pairLanes(_ points: [(DestinationPicker.City, CGPoint)],
                                  silhouettes: [DestinationPicker.City: CGRect], label: CGSize, bounds: CGRect,
                                  previous: [DestinationPicker.City: CGPoint])
        -> (centers: [DestinationPicker.City: CGPoint], mirLeft: Bool)? {
        guard let mir = points.first(where: { $0.0 == .mir })?.1,
              let nesvizh = points.first(where: { $0.0 == .nesvizh })?.1,
              let mirShape = silhouettes[.mir], let nesvizhShape = silhouettes[.nesvizh] else { return nil }
        // A mostly horizontal pair already has natural left and right slots.
        // Leave those poses, and edge-clipped clusters, to the general solver.
        guard abs(mir.y - nesvizh.y) > 0.85 * abs(mir.x - nesvizh.x) else { return nil }
        let group = mirShape.union(nesvizhShape)
        guard (bounds.minX...bounds.maxX).contains(group.midX) else { return nil }
        let yTop = group.minY - label.height / 2 - 12
        let yBottom = group.maxY + label.height / 2 + 12
        guard yTop >= bounds.minY, yBottom <= bounds.maxY else { return nil }

        let left: Bool
        let above: Bool
        if let a = previous[.mir], let b = previous[.nesvizh] {
            left = mir.x + a.x <= nesvizh.x + b.x
            above = mir.y + a.y < nesvizh.y + b.y
        } else {
            left = mir.x <= nesvizh.x
            above = mir.y <= nesvizh.y
        }
        let spread = label.width * 0.27
        return ([
            .mir: CGPoint(x: min(bounds.maxX, max(bounds.minX, mir.x + (left ? -spread : spread))),
                          y: above ? yTop : yBottom),
            .nesvizh: CGPoint(x: min(bounds.maxX, max(bounds.minX, nesvizh.x + (left ? spread : -spread))),
                              y: above ? yBottom : yTop)
        ], left)
    }

    private static func pairGoal(_ lane: CGPoint, from previous: CGPoint?, above: Bool) -> CGPoint {
        guard let previous else { return lane }
        let dx = lane.x - previous.x
        let dy = lane.y - previous.y
        let advance = min(1, 3 / max(3, hypot(dx, dy)))
        let y = previous.y + dy * advance
        return CGPoint(x: previous.x + dx * advance, y: above ? min(y, lane.y) : max(y, lane.y))
    }

    private static func pairCandidates(around goal: CGPoint, lane: CGPoint, bounds: CGRect,
                                       dense: Bool, above: Bool) -> [CGPoint] {
        let steps: [CGFloat] = dense ? [0, -3, 3, -6, 6, -12, 12, -20, 20, -32, 32, -46, 46, -62, 62]
                                    : [0, -5, 5, -12, 12, -24, 24, -36, 36]
        let bases = goal == lane ? [lane] : [goal, lane]
        return bases.flatMap { center in
            steps.flatMap { x in
                steps.compactMap { y in
                    let candidate = CGPoint(x: center.x + x, y: center.y + y)
                    guard (above ? candidate.y <= lane.y : candidate.y >= lane.y),
                          bounds.contains(candidate) else { return nil }
                    return candidate
                }
            }
        }
    }

    private static func separate(_ remaining: ArraySlice<[Marker]>, labelSize: CGSize, placed: [Marker], mirLeft: Bool?) -> [Marker]? {
        guard let candidates = remaining.first else { return placed }
        for candidate in candidates {
            let frame = rectangle(at: candidate.center, label: labelSize).insetBy(dx: -4, dy: -4)
            guard placed.allSatisfy({ other in
                if let mirLeft,
                   (candidate.city == .mir && other.city == .nesvizh || candidate.city == .nesvizh && other.city == .mir) {
                    let mir = candidate.city == .mir ? candidate : other
                    let nesvizh = candidate.city == .nesvizh ? candidate : other
                    if mirLeft ? mir.center.x > nesvizh.center.x : mir.center.x < nesvizh.center.x { return false }
                }
                return !frame.intersects(rectangle(at: other.center, label: labelSize))
                    && !crosses((candidate.center, candidate.leaderAnchor), (other.center, other.leaderAnchor))
                    && !intersects((candidate.center, candidate.leaderAnchor), rectangle(at: other.center, label: labelSize))
                    && !intersects((other.center, other.leaderAnchor), frame)
            }) else { continue }
            if let solution = separate(remaining.dropFirst(), labelSize: labelSize, placed: placed + [candidate], mirLeft: mirLeft) {
                return solution
            }
        }
        return nil
    }

    private static func candidateCenters(anchor: CGPoint, label: CGSize, bounds: CGRect,
                                         hasMiniature: Bool, dense: Bool, previous: CGPoint?) -> [CGPoint] {
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        let horizontal = label.width / 2 + 15
        let vertical = label.height / 2 + 19
        let columns = dense ? (-8...8) : (hasMiniature ? (-4...4) : (-2...2))
        let rows = dense ? (-8...8) : (hasMiniature ? (-4...4) : (-3...3))
        let step = dense ? 0.5 : 1.0
        func bounded(_ offset: CGPoint) -> CGPoint {
            CGPoint(x: min(bounds.maxX, max(bounds.minX, anchor.x + offset.x)),
                    y: min(bounds.maxY, max(bounds.minY, anchor.y + offset.y)))
        }
        let grid: [CGPoint] = columns.flatMap { x in
            rows.map { y in bounded(CGPoint(x: CGFloat(x) * step * horizontal, y: CGFloat(y) * step * vertical)) }
        }
        guard let previous else { return grid }
        let adjustments: [CGFloat] = [0, -1, 1, -3, 3, -6, 6, -12, 12, -24, 24]
        let nearby: [CGPoint] = adjustments.flatMap { x in
            adjustments.map { y in bounded(CGPoint(x: previous.x + x, y: previous.y + y)) }
        }
        return nearby + grid
    }

    private static func edge(of frame: CGRect, from anchor: CGPoint, toward center: CGPoint) -> CGPoint {
        guard frame.contains(anchor) else { return anchor }
        let dx = center.x - anchor.x
        let dy = center.y - anchor.y
        let x = dx == 0 ? CGFloat.infinity : ((dx > 0 ? frame.maxX : frame.minX) - anchor.x) / dx
        let y = dy == 0 ? CGFloat.infinity : ((dy > 0 ? frame.maxY : frame.minY) - anchor.y) / dy
        let exit = min(x, y)
        return CGPoint(x: anchor.x + dx * exit, y: anchor.y + dy * exit)
    }

    private static func rectangle(at center: CGPoint, label: CGSize) -> CGRect {
        CGRect(x: center.x - label.width / 2, y: center.y - label.height / 2,
               width: label.width, height: label.height)
    }

    private static func leaderCost(_ center: CGPoint, _ anchor: CGPoint) -> CGFloat {
        hypot(center.x - anchor.x, 1.45 * (center.y - anchor.y))
    }

    private static func intersects(_ line: (CGPoint, CGPoint), _ frame: CGRect) -> Bool {
        let corners = [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                       CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY)]
        return frame.contains(line.0) || frame.contains(line.1)
            || zip(corners, corners.dropFirst() + corners.prefix(1)).contains { crosses(line, $0) }
    }

    private static func crosses(_ a: (CGPoint, CGPoint), _ b: (CGPoint, CGPoint)) -> Bool {
        func side(_ segment: (CGPoint, CGPoint), _ p: CGPoint) -> CGFloat {
            (segment.1.x - segment.0.x) * (p.y - segment.0.y) - (segment.1.y - segment.0.y) * (p.x - segment.0.x)
        }
        return side(a, b.0) * side(a, b.1) < 0 && side(b, a.0) * side(b, a.1) < 0
    }
}
#endif
