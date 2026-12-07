#if VIEZA_ATLAS_GEOGRAPHY
import SwiftUI
import simd

struct BelarusAtlasGeographyOverlay: View {
    let geography: BelarusAtlasGeography
    let orbit: NesvizhOrbit
    let viewport: CGSize
    let scale: Float
    let markerSize: CGSize
    let markers: [BelarusAtlasMarkerLayout.Marker]
    let miniatureBounds: [DestinationPicker.City: [SIMD3<Float>]]

    @ScaledMetric(relativeTo: .footnote) private var textSize = 13.0
    @State private var riverBand = false
    @State private var placements: [String: Int] = [:]

    var body: some View {
        let cityAlpha = 1 - fade(1.54, 2.28)
        let riverAlpha = riverBand ? fade(1.18, 1.58) : 0
        let labels = BelarusAtlasGeographyLayout.place(geography, camera: orbit, viewport: viewport,
            protection: protection, citiesVisible: cityAlpha > 0, riversVisible: riverBand,
            previous: placements, measure: measure)
        ZStack {
            ForEach(labels) { label in
                if label.showsDot {
                    Circle()
                        .fill(Color(red: 0.27, green: 0.30, blue: 0.21))
                        .overlay { Circle().strokeBorder(ivory, lineWidth: 0.75) }
                        .frame(width: 4.5, height: 4.5)
                        .position(label.anchor)
                        .opacity(cityAlpha)
                        .accessibilityHidden(true)
                }
                title(label)
                    .rotationEffect(.radians(label.radians))
                    .position(label.center)
                    .opacity(label.kind == .river ? riverAlpha : cityAlpha)
                    .accessibilityIdentifier("destination.atlas.geography." + label.id)
                    .transition(.opacity.animation(.easeInOut(duration: 0.16)))
            }
        }
        .frame(width: viewport.width, height: viewport.height)
        .allowsHitTesting(false)
        .onChange(of: scale, initial: true) {
            if scale > 1.30 { riverBand = true }
            else if scale <= 1.18 { riverBand = false }
        }
        .onChange(of: labels.map { Placement(id: $0.id, index: $0.placement) }, initial: true) { _, next in
            for placement in next { placements[placement.id] = placement.index }
        }
    }

    private struct Placement: Equatable {
        let id: String
        let index: Int
    }

    private var protection: BelarusAtlasGeographyLayout.Protection {
        let matrix = simd_inverse(orbit.transform)
        let models = miniatureBounds.values.compactMap { cornerPoints -> CGRect? in
            let points = cornerPoints.compactMap {
                SceneProjection.point(world: $0, worldToCamera: matrix,
                                      horizontalFOV: orbit.horizontalFOV, size: viewport)
            }
            guard let first = points.first else { return nil }
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }.insetBy(dx: -4, dy: -4)
        }
        let hits = markers.map { marker in
            CGRect(x: marker.center.x - markerSize.width / 2, y: marker.center.y - markerSize.height / 2,
                   width: markerSize.width, height: markerSize.height).insetBy(dx: -4, dy: -4)
        }
        return .init(rectangles: models + hits, lines: markers.map { ($0.leaderAnchor, $0.center) })
    }

    private func title(_ label: BelarusAtlasGeographyLayout.Label) -> some View {
        let kind = label.kind
        let value = Text(label.name).font(.system(size: fontSize(kind), weight: kind == .capital ? .semibold : .medium))
        return (kind == .river ? value.italic() : value)
            .foregroundStyle(kind == .river ? Color(red: 0.08, green: 0.24, blue: 0.27)
                                            : Color(red: 0.17, green: 0.24, blue: 0.17))
            .lineLimit(1)
            .fixedSize()
            .shadow(color: ivory, radius: 0.6, x: 1, y: 0)
            .shadow(color: ivory, radius: 0.6, x: -1, y: 0)
            .shadow(color: ivory, radius: 0.6, x: 0, y: 1)
            .shadow(color: ivory, radius: 0.6, x: 0, y: -1)
    }

    private func fontSize(_ kind: BelarusAtlasGeographyLayout.Kind) -> CGFloat {
        min(23, textSize + (kind == .capital ? 2 : 0))
    }

    private func measure(_ string: String, _ kind: BelarusAtlasGeographyLayout.Kind) -> CGSize {
        let size = fontSize(kind)
        let regular = UIFont.systemFont(ofSize: size, weight: kind == .capital ? .semibold : .medium)
        let font = kind == .river ? UIFont(descriptor: regular.fontDescriptor.withSymbolicTraits(.traitItalic)
                                          ?? regular.fontDescriptor, size: size) : regular
        return (string as NSString).size(withAttributes: [.font: font])
    }

    private func fade(_ low: Float, _ high: Float) -> Double {
        let t = Double(max(0, min(1, (scale - low) / (high - low))))
        return t * t * (3 - 2 * t)
    }
}
#endif
