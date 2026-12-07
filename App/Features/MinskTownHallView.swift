#if VIEZA_ATLAS_MINSK
import SwiftUI

struct MinskTownHallView: View {
    let returnToDestinations: () -> Void
    let initialViewpoint: MinskSquareViewpoint

    @State private var scene: MinskTownHallScene?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var viewpoint: MinskSquareViewpoint = .square
    @State private var azimuth: Float = 0
    @State private var scale: Float = 1
    @State private var attempt = 0
    @State private var failed = false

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
                Text(sceneTitle)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 5)

            if let scene {
                GeometryReader { viewport in
                    let pose = scene.camera(for: viewpoint)
                    let size = viewport.size
                    let aspect = Float(size.width / max(size.height, 1))
                    let lens = tan(pose.horizontalFOV * .pi / 360) * max(1, aspect / (480 / 760))
                    let orbit = NesvizhOrbit(target: pose.target, distance: pose.distance / scale,
                                             azimuth: pose.azimuth + azimuth, pitch: pose.pitch,
                                             horizontalFOV: 360 / .pi * atan(lens))
                    BelarusAtlasSurface(model: scene.model, orbit: orbit, viewport: size,
                                        value: viewpoint.title,
                                        accessibilityID: "minsk.townHall.scene",
                                        accessibilityName: "Трёхмерная сцена площади Свободы")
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
                ProgressView("Открываем площадь Свободы…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(ivory)
        .foregroundStyle(spruce)
        .task(id: attempt) {
            do {
                let loaded = try await MinskTownHallScene.load()
                show(initialViewpoint)
                scene = loaded
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private var sceneTitle: String {
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        "Минск"
        #else
        "Минская ратуша"
        #endif
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewpoint == .townHall ? "Фасад ратуши" : viewpoint.title)
                .font(.system(.title3, design: .serif, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(viewpoint.titleID)
            if viewpoint == .square {
                #if VIEZA_ATLAS_MINSK_CATHEDRAL
                let layout = typeSize >= .xxxLarge
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    viewpointButton(.townHall)
                    viewpointButton(.cathedral)
                }
                #else
                viewpointButton(.townHall)
                #endif
            } else {
                viewpointButton(.square)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func viewpointButton(_ target: MinskSquareViewpoint) -> some View {
        Button {
            show(target)
        } label: {
            Label(target.controlTitle, systemImage: target == .square ? "arrow.uturn.backward" : "viewfinder")
                .font(.callout.weight(.semibold))
                .foregroundStyle(ivory)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(spruce, in: .rect(cornerRadius: 11))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(target.controlID)
    }

    private func show(_ target: MinskSquareViewpoint) {
        viewpoint = target
        azimuth = 0
        scale = 1
    }

    private func move(_ movement: MapTouchRecognizer.Movement) {
        switch movement {
        case .rotate(let delta):
            azimuth += Float(delta) * 0.008
            if viewpoint != .square { azimuth = min(.pi / 4, max(-.pi / 4, azimuth)) }
        case .zoom(let factor):
            if factor.isFinite, factor > 0 { scale = min(1.7, max(0.76, scale * factor)) }
        case .translate:
            break
        }
    }
}
#endif
