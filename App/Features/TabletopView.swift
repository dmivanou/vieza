import ARKit
import AVFoundation
import RealityKit
import SwiftUI

struct TabletopView: View {
    let state: ExploreState
    let close: () -> Void
    @State private var session = TabletopSession()
    @State private var miniature: TabletopMiniature?
    @State private var availability: Availability = .loading
    @State private var permissionCheck = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    private enum Availability { case loading, unsupported, denied, restricted, failed, memory }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let miniature {
                TabletopCamera(session: session, miniature: miniature,
                               active: scenePhase == .active, reduceMotion: reduceMotion)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                if session.placement.stage == .ready || session.placement.stage == .scanning {
                    Circle()
                        .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: session.placement.stage == .ready ? [] : [4, 4]))
                        .frame(width: 42, height: 42)
                        .shadow(radius: 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                VStack {
                    Spacer()
                    guidance
                }
                .padding()
            } else {
                fallback
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 50)
            }
            Button {
                session.stop()
                close()
            } label: {
                Label("На карту", systemImage: "chevron.backward")
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tabletop.close")
            .padding()
        }
        .task(id: permissionCheck) { await prepare() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && (availability == .denied || availability == .restricted) {
                permissionCheck += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            session.stop()
            miniature = nil
            availability = .memory
        }
        .onDisappear { session.stop() }
    }

    @ViewBuilder private var fallback: some View {
        switch availability {
        case .loading:
            ProgressView("Готовим миниатюру…")
        case .unsupported:
            ContentUnavailableView("AR недоступна", systemImage: "arkit",
                                   description: Text("Поставить Мир на поверхность можно на iPhone с поддержкой ARKit."))
                .accessibilityIdentifier("tabletop.unsupported")
        case .denied:
            ContentUnavailableView {
                Label("Нужен доступ к камере", systemImage: "camera")
            } description: {
                Text("Разрешите доступ к камере в настройках, чтобы найти поверхность.")
            } actions: {
                Button("Открыть настройки") {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                }
            }
        case .failed:
            ContentUnavailableView("Миниатюра недоступна", systemImage: "cube.transparent",
                                   description: Text("Вернитесь на карту и попробуйте ещё раз."))
        case .restricted:
            ContentUnavailableView("Доступ к камере ограничен", systemImage: "lock",
                                   description: Text("Системные ограничения устройства сейчас запрещают использование камеры."))
        case .memory:
            ContentUnavailableView("Камера остановлена", systemImage: "camera",
                                   description: Text("Устройству не хватило памяти. Вернитесь на карту, чтобы продолжить."))
        }
    }

    private var guidance: some View {
        VStack(spacing: 10) {
            if session.hasFailed {
                Text("Камеру не удалось запустить.")
                Button("Повторить") { session.retry() }.buttonStyle(.borderedProminent)
            } else {
                switch session.placement.stage {
                case .scanning:
                    Text("Наведите камеру на стол и медленно двигайте iPhone.")
                case .ready:
                    Text("Поверхность найдена. Коснитесь её, чтобы поставить Мир.")
                    Button("Поставить здесь") { session.placeAtCenter() }.buttonStyle(.borderedProminent)
                case .interrupted:
                    Text("Камера прервана. Снова наведите iPhone на поверхность.")
                case .placed:
                    Text("Подойдите ближе или обойдите миниатюру. Сведите пальцы, чтобы изменить размер.")
                        .font(.footnote)
                    transformControls
                    Button("Переставить") { session.reposition() }.frame(minHeight: 44)
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(12)
        .frame(maxWidth: 430)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .frame(maxWidth: .infinity)
    }

    private var transformControls: some View {
        HStack(spacing: 8) {
            Button("Меньше", systemImage: "minus") { session.resize(by: 0.84) }
                .disabled(session.width <= TabletopScale.allowedWidth.lowerBound)
            Button("Больше", systemImage: "plus") { session.resize(by: 1.19) }
                .disabled(session.width >= TabletopScale.allowedWidth.upperBound)
            Button("Повернуть", systemImage: "rotate.right") { session.turn(by: .pi / 6) }
        }
        .labelStyle(.iconOnly)
        .imageScale(.large)
        .buttonBorderShape(.circle)
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func prepare() async {
        guard Self.supported else {
            availability = .unsupported
            return
        }
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        case .restricted:
            availability = .restricted
            return
        default: allowed = false
        }
        guard !Task.isCancelled, availability != .memory else { return }
        guard allowed else {
            availability = .denied
            return
        }
        do {
            let pond = try await MirPondAssets.load()
            try Task.checkCancellation()
            guard availability != .memory else { return }
            miniature = try TabletopMiniature(state: state, pondAssets: pond)
        } catch is CancellationError {
            return
        } catch {
            if availability != .memory { availability = .failed }
        }
    }

    private static var supported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        ARWorldTrackingConfiguration.isSupported
        #endif
    }
}

private struct TabletopCamera: UIViewRepresentable {
    let session: TabletopSession
    let miniature: TabletopMiniature
    let active: Bool
    let reduceMotion: Bool

    func makeCoordinator() -> TabletopSession { session }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        session.attach(view, miniature: miniature)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        session.setActive(active, reduceMotion: reduceMotion)
    }

    static func dismantleUIView(_ view: ARView, coordinator: TabletopSession) {
        coordinator.stop()
    }
}
