#if VIEZA_ATLAS_GEOGRAPHY
import CoreGraphics
import simd

enum BelarusAtlasGeographyLayout {
    struct Label: Identifiable {
        let id: String
        let name: String
        let kind: Kind
        let anchor: CGPoint
        let showsDot: Bool
        let center: CGPoint
        let radians: CGFloat
        let placement: Int
        let frame: CGRect
    }

    enum Kind { case capital, city, river }

    struct Protection {
        let rectangles: [CGRect]
        let lines: [(CGPoint, CGPoint)]
    }

    private struct Candidate {
        let anchor: CGPoint
        let center: CGPoint
        let radians: CGFloat
        let placement: Int
    }

    static func place(_ data: BelarusAtlasGeography, camera: NesvizhOrbit, viewport: CGSize,
                      protection: Protection, citiesVisible: Bool, riversVisible: Bool,
                      previous: [String: Int], measure: (String, Kind) -> CGSize) -> [Label] {
        let window = CGRect(origin: .zero, size: viewport).insetBy(dx: 7, dy: 7)
        let transform = simd_inverse(camera.transform)
        func project(_ position: SIMD3<Float>) -> CGPoint? {
            SceneProjection.point(world: position, worldToCamera: transform,
                                  horizontalFOV: camera.horizontalFOV, size: viewport)
        }
        var labels: [Label] = []
        var occupied = protection.rectangles
        func place(_ feature: BelarusAtlasGeography.Feature, kind: Kind, candidates: [Candidate], size: CGSize) {
            let prior = previous[feature.id]
            let preferred = candidates.first { $0.placement == prior }
            let ordered = preferred.map { [$0] + candidates.filter { $0.placement != prior } } ?? candidates
            var eligible: [(Candidate, CGRect, Bool)] = []
            for candidate in ordered {
                let frame = rotatedBounds(size, around: candidate.center, by: candidate.radians).insetBy(dx: -3, dy: -3)
                let dot = CGRect(x: candidate.anchor.x - 3, y: candidate.anchor.y - 3, width: 6, height: 6)
                let hasDot = kind != .river && window.contains(dot)
                    && !occupied.contains(where: { $0.intersects(dot) })
                    && !protection.lines.contains(where: { intersects($0, dot) })
                guard window.contains(frame),
                      !occupied.contains(where: { $0.intersects(frame) }),
                      !protection.lines.contains(where: { intersects($0, frame) }) else { continue }
                eligible.append((candidate, frame, hasDot))
                if kind == .river { break }
            }
            // Keep the last valid position through small movements. Drop a distant
            // placement when another edge becomes available close to the actual city.
            func gap(_ entry: (Candidate, CGRect, Bool)) -> CGFloat {
                let (candidate, frame, _) = entry
                let x = max(0, frame.minX - candidate.anchor.x, candidate.anchor.x - frame.maxX)
                let y = max(0, frame.minY - candidate.anchor.y, candidate.anchor.y - frame.maxY)
                return hypot(x, y)
            }
            guard let nearest = eligible.min(by: { gap($0) < gap($1) }) else { return }
            let chosen = eligible.first.map { gap($0) <= gap(nearest) + 5 ? $0 : nearest } ?? nearest
            let (candidate, frame, hasDot) = chosen
            occupied.append(frame)
            if hasDot { occupied.append(CGRect(x: candidate.anchor.x - 3, y: candidate.anchor.y - 3, width: 6, height: 6)) }
            labels.append(Label(id: feature.id, name: feature.name, kind: kind, anchor: candidate.anchor, showsDot: hasDot,
                                center: candidate.center, radians: candidate.radians, placement: candidate.placement,
                                frame: frame))
        }

        if citiesVisible {
            func cityPriority(_ id: String) -> String {
                if id == "minsk" { return "" }
                #if VIEZA_ATLAS_FORTRESS
                // Keep existing geographical labels in place when fitting Brest beside the fortress.
                if id == "brest" { return "z" }
                #endif
                return id
            }
            for city in data.cities.sorted(by: { cityPriority($0.id) < cityPriority($1.id) }) {
                guard let anchor = project(city.xyz),
                      CGRect(origin: .zero, size: viewport).contains(anchor) else { continue }
                let kind: Kind = city.id == "minsk" ? .capital : .city
                let size = measure(city.name, kind)
                let dx = size.width / 2 + 6
                let dy = size.height / 2 + 6
                var columns = [0, dx, -dx, dx + 16, -dx - 16, dx + 28, -dx - 28]
                var rows = [0, -dy, dy, -dy - 13, dy + 13, -dy - 27, dy + 27, -dy - 42, dy + 42]
                #if VIEZA_ATLAS_FORTRESS
                if city.id == "brest" || city.id == "grodno" {
                    columns += [dx + 7, -dx - 7, dx + 22, -dx - 22]
                    rows += [dy + 6, -dy - 6, dy + 20, -dy - 20]
                    if city.id == "brest" {
                        columns += [dx + 10, -dx - 10]
                        rows += [dy + 11, -dy - 11]
                    }
                }
                #endif
                let offsets = columns.flatMap { x in rows.compactMap { y in
                    x == 0 && y == 0 ? nil : CGPoint(x: x, y: y)
                }}
                let candidates = offsets.enumerated().sorted {
                    hypot($0.element.x, 1.1 * $0.element.y) < hypot($1.element.x, 1.1 * $1.element.y)
                }.map { index, offset in
                    Candidate(anchor: anchor, center: CGPoint(x: anchor.x + offset.x, y: anchor.y + offset.y),
                              radians: 0, placement: index)
                }
                place(city, kind: kind, candidates: candidates, size: size)
            }
        }

        if riversVisible {
            // The only candidate positions are on the verified reaches of the named river.
            for river in data.rivers {
                let size = measure(river.name, .river)
                let anchor = project(river.xyz) ?? CGPoint(x: window.midX, y: window.midY)
                let curves = (river.segments ?? []).map { $0.map(project) }
                let candidates = riverCandidates(curves, anchor: anchor, window: window, size: size)
                place(river, kind: .river, candidates: candidates, size: size)
            }
        }
        return labels
    }

    private static func riverCandidates(_ curves: [[CGPoint?]], anchor: CGPoint, window: CGRect,
                                        size: CGSize) -> [Candidate] {
        var candidates: [(CGFloat, Candidate)] = []
        var key = 0
        for points in curves {
            for (index, projected) in points.enumerated() {
                defer { key += 3 }
                guard let point = projected, window.contains(point),
                      let before = points[max(0, index - 2)], let after = points[min(points.count - 1, index + 2)]
                else { continue }
                var dx = after.x - before.x
                var dy = after.y - before.y
                let length = hypot(dx, dy)
                guard length > 0.8 else { continue }
                if dx < 0 { dx = -dx; dy = -dy }
                let angle = atan2(dy, dx)
                // Tend toward horizontal on nearly vertical reaches, continuously across the left/right seam.
                let vertical = min(1, max(0, (abs(angle) - .pi / 3) / (.pi / 6)))
                let radians = angle * (1 - vertical * vertical * (3 - 2 * vertical))
                let bend = abs((point.x - before.x) * (after.y - before.y)
                               - (point.y - before.y) * (after.x - before.x)) / length
                let distance = hypot(point.x - anchor.x, point.y - anchor.y)
                for (side, offset) in [size.height * 0.64, -size.height * 0.64, 0].enumerated() {
                    let center = CGPoint(x: point.x - dy / length * offset,
                                         y: point.y + dx / length * offset)
                    let score = distance + bend * 5 + (side == 2 ? 12 : CGFloat(side))
                    candidates.append((score, Candidate(anchor: point, center: center, radians: radians,
                                                        placement: key + side)))
                }
            }
        }
        return candidates.sorted { $0.0 < $1.0 }.map(\.1)
    }

    static func rotatedBounds(_ size: CGSize, around point: CGPoint, by angle: CGFloat) -> CGRect {
        let cosine = abs(cos(angle))
        let sine = abs(sin(angle))
        let width = size.width * cosine + size.height * sine
        let height = size.width * sine + size.height * cosine
        return CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
    }

    private static func intersects(_ line: (CGPoint, CGPoint), _ rect: CGRect) -> Bool {
        var lower: CGFloat = 0
        var upper: CGFloat = 1
        let vectors = [(line.0.x, line.1.x - line.0.x, rect.minX, rect.maxX),
                       (line.0.y, line.1.y - line.0.y, rect.minY, rect.maxY)]
        for (start, delta, minimum, maximum) in vectors {
            if delta == 0 {
                if start < minimum || start > maximum { return false }
            } else {
                let a = (minimum - start) / delta
                let b = (maximum - start) / delta
                lower = max(lower, min(a, b))
                upper = min(upper, max(a, b))
            }
        }
        return lower <= upper
    }
}
#endif
