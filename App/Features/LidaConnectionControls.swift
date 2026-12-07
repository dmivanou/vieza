#if VIEZA_LIDA_CONNECTIONS
import SwiftUI
import simd

struct LidaConnectionControls: View {
    let connections: LidaConnections
    let selected: LidaConnections.Spot?
    let select: (LidaConnections.Spot) -> Void
    let back: () -> Void
    let showCourtyard: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let selected {
                Text(selected.id.title)
                    .font(.system(.headline, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("lida.connections.title")
                Text(selected.id == .parking ? "От тротуара к западным воротам" : "От западных ворот к «1323»")
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("lida.connections.direction")
            }
            Text(selected?.note ?? connections.guidance)
                .font(.footnote)
                .accessibilityIdentifier("lida.connections.guidance")
            HStack(spacing: 4) {
                ForEach(connections.spots, id: \.id) { spot in
                    Button { select(spot) } label: {
                        VStack(spacing: 2) {
                            Image(systemName: spot.id.symbol).font(.body)
                            Text(spot.id.shortTitle).font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(spruce.opacity(selected?.id == spot.id ? 0.14 : 0.05),
                                    in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spot.id.title)
                    .accessibilityAddTraits(selected?.id == spot.id ? .isSelected : [])
                    .accessibilityIdentifier("lida.connections.place.\(spot.id.rawValue)")
                }
            }
            if selected?.id == .gate, let showCourtyard {
                Button("Показать двор", systemImage: "building.2", action: showCourtyard)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("lida.courtyard.open.gate")
            }
            Button(selected == nil ? "В обзор Лиды" : "К трём местам", systemImage: "arrow.uturn.backward", action: back)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .accessibilityIdentifier("lida.connections.back")
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 3)
        .background(ivory, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 14)
    }
}

struct LidaConnectionPins: View {
    let connections: LidaConnections
    let orbit: NesvizhOrbit
    let size: CGSize
    let castle: LidaCastleBounds
    let facades: [LidaCastleBounds]
    let select: (LidaConnections.Spot) -> Void

    var body: some View {
        let pins = layout()
        let leaders = Path { path in
            for pin in pins {
                path.move(to: pin.anchor)
                path.addLine(to: pin.center)
            }
        }
        leaders.stroke(spruce, lineWidth: 2.5)
            .overlay { leaders.stroke(ivory, lineWidth: 1) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        LidaMarkerLayout {
            ForEach(pins, id: \.spot.id) { pin in
                Button { select(pin.spot) } label: {
                    Image(systemName: pin.spot.id.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ivory)
                        .frame(width: 36, height: 36)
                        .background(spruce, in: RoundedRectangle(cornerRadius: 10))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(ivory, lineWidth: 2) }
                        .frame(width: 46, height: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(pin.spot.id.title)
                .accessibilityIdentifier("lida.connections.marker.\(pin.spot.id.rawValue)")
                .layoutValue(key: LidaMarkerCenter.self, value: pin.center)
            }
        }
    }

    private func layout() -> [(spot: LidaConnections.Spot, anchor: CGPoint, center: CGPoint)] {
        let projection = simd_inverse(orbit.transform)
        let mapFrame = CGRect(origin: .zero, size: size)
        let bounds = CGRect(x: 26, y: 105, width: max(0, size.width - 52), height: max(0, size.height - 312))
        let protected = castle.project(worldToCamera: projection, horizontalFOV: orbit.horizontalFOV, size: size)
        let protectedFacades = facades.map {
            $0.project(worldToCamera: projection, horizontalFOV: orbit.horizontalFOV, size: size)
        }
        let candidates = connections.spots.compactMap { spot -> (LidaConnections.Spot, CGPoint)? in
            guard let anchor = SceneProjection.point(world: spot.position, worldToCamera: projection,
                                                     horizontalFOV: orbit.horizontalFOV, size: size),
                  mapFrame.contains(anchor) else { return nil }
            return (spot, anchor)
        }
        var placed: [LidaMarkerPlacement.Pin] = []
        return candidates.enumerated().compactMap { index, candidate in
            let (spot, anchor) = candidate
            guard let center = LidaMarkerPlacement.center(anchor: anchor, in: bounds, avoiding: protected,
                  placed: placed, pending: candidates.dropFirst(index + 1).map(\.1),
                  facades: protectedFacades) else { return nil }
            placed.append(.init(anchor: anchor, center: center))
            return (spot, anchor, center)
        }
    }
}
#endif
