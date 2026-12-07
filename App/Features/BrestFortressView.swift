#if VIEZA_ATLAS_FORTRESS
import SwiftUI

struct BrestFortressView: View {
    let returnToDestinations: () -> Void
    let initialViewpoint: BrestFortressViewpoint

    @State private var fortress: BrestFortressScene?
    @State private var viewpoint: BrestFortressViewpoint = .overview
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var angleOffset: Float = 0
    @State private var scale: Float = 1
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: returnToDestinations) {
                    Label("Беларусь", systemImage: "chevron.left")
                        .font(.callout.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("К карте Беларуси")
                .accessibilityIdentifier("destinations.back")
                Spacer(minLength: 8)
                Text("Брестская крепость")
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
            if let fortress {
                GeometryReader { viewport in
                    let orbit = framedCamera(fortress.camera(for: viewpoint), in: viewport.size)
                    BelarusAtlasSurface(model: fortress.model, orbit: orbit, viewport: viewport.size,
                                        value: viewpoint.title,
                                        accessibilityID: "brest.fortress.scene",
                                        accessibilityName: "Трёхмерная сцена Брестской крепости")
                        .gesture(BelarusAtlasNavigation(move: move))
                }
                footer
            } else if failed {
                ContentUnavailableView {
                    Label("Сцена недоступна", systemImage: "cube")
                } actions: {
                    Button("Повторить") { failed = false; attempt += 1 }
                }
            } else {
                ProgressView("Открываем крепость…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(ivory)
        .foregroundStyle(spruce)
        .task(id: attempt) {
            do {
                let loaded = try await BrestFortressScene.load()
                show(initialViewpoint)
                fortress = loaded
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewpoint != .overview {
                Text(viewpoint.title)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(viewpoint.titleID)
                if viewpoint == .gate {
                    Text("Наружный фасад со стороны моста через Мухавец.")
                        .font(.subheadline)
                }
                #if VIEZA_ATLAS_BAYONET
                if viewpoint == .bayonet {
                    Text("Монумент высотой около 100 метров возвышается над площадью Церемониалов.")
                        .font(.subheadline)
                }
                #endif
                #if VIEZA_ATLAS_COURAGE
                if viewpoint == .courage || viewpoint == .courageProfile {
                    Text("Главный монумент Брестской крепости изображает воина на фоне развёрнутого знамени.")
                        .font(.subheadline)
                    courageControls
                } else {
                    viewpointButton(.overview)
                }
                #else
                viewpointButton(.overview)
                #endif
            } else {
                #if VIEZA_ATLAS_COURAGE
                let compact = typeSize < .xxxLarge
                let actions = compact
                    ? AnyLayout(HStackLayout(spacing: 6))
                    : AnyLayout(VStackLayout(spacing: 6))
                actions {
                    viewpointButton(.gate, compact: compact)
                    viewpointButton(.bayonet, compact: compact)
                    viewpointButton(.courage, compact: compact)
                }
                #elseif VIEZA_ATLAS_BAYONET
                let actions = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                actions {
                    viewpointButton(.gate)
                    viewpointButton(.bayonet)
                }
                #else
                viewpointButton(.gate)
                #endif
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    #if VIEZA_ATLAS_COURAGE
    private var courageControls: some View {
        let actions = typeSize >= .xxxLarge
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))
        let profile = viewpoint == .courageProfile
        return actions {
            viewpointButton(profile ? .courage : .courageProfile,
                            title: profile ? "Вид в три четверти" : "Профиль",
                            id: profile ? "brest.courage.front" : nil)
            viewpointButton(.overview)
        }
    }
    #endif

    private func viewpointButton(_ target: BrestFortressViewpoint, compact: Bool = false,
                                 title label: String? = nil, id: String? = nil) -> some View {
        let title = label ?? (target == .overview ? "К обзору крепости" : target.title)
        let symbol = target.place?.symbol ?? "arrow.uturn.backward"
        return Button {
            show(target)
        } label: {
            Group {
                if compact {
                    VStack(spacing: 4) {
                        Image(systemName: symbol)
                            .accessibilityHidden(true)
                        Text(title)
                    }
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label(title, systemImage: symbol)
                        .font(.callout.weight(.semibold))
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ivory)
            .padding(.horizontal, compact ? 4 : 6)
            .padding(.vertical, compact ? 4 : 0)
            .frame(maxWidth: .infinity, minHeight: compact ? 64 : 46)
            .background(spruce, in: .rect(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id ?? target.controlID)
    }

    private func framedCamera(_ camera: NesvizhOrbit, in size: CGSize) -> NesvizhOrbit {
        var horizontalFOV = camera.horizontalFOV
        #if VIEZA_ATLAS_BAYONET
        if viewpoint != .gate {
            // Keep the authored vertical coverage of the monument on wider windows.
            let referenceAspect: Float = 480 / 760
            let aspect = Float(size.width / max(size.height, 1))
            let lens = tan(camera.horizontalFOV * .pi / 360)
            horizontalFOV = 360 / .pi * atan(lens * max(1, aspect / referenceAspect))
        }
        #endif
        return NesvizhOrbit(target: camera.target, distance: camera.distance / scale,
                            azimuth: camera.azimuth + angleOffset, pitch: camera.pitch, horizontalFOV: horizontalFOV)
    }

    private func show(_ target: BrestFortressViewpoint) {
        viewpoint = target
        angleOffset = 0
        scale = 1
    }

    private func move(_ movement: MapTouchRecognizer.Movement) {
        switch movement {
        case .rotate(let delta):
            angleOffset += Float(delta) * 0.008
            if viewpoint != .overview { angleOffset = min(.pi / 4, max(-.pi / 4, angleOffset)) }
        case .zoom(let factor):
            if factor.isFinite, factor > 0 { scale = min(1.7, max(0.76, scale * factor)) }
        case .translate:
            break
        }
    }
}
#endif
