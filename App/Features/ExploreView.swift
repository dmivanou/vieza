import SwiftUI
import MapKit
import AVFoundation

let spruce = Color(red: 0.16, green: 0.29, blue: 0.24)
let ivory = Color(red: 0.97, green: 0.95, blue: 0.88)

struct ExploreView: View {
    var returnToDestinations: (() -> Void)?
    var initialCamera: CityViewpoint?
    var initialStoryID: String?
    @State private var state = ExploreState()
    @State private var cardPresented = false
    @State private var tabletopPresented = false
    @State private var markerTranslation: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    @AppStorage("mir.ambience.enabled") private var soundEnabled = true
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusedPlace: String?
    private var cameraAvailable: Bool { state.scene != nil && state.sceneError == nil }
    private var showsListCardPreview: Bool {
        state.panel == .places && state.listCardPreviewID != nil
    }
    private var showsMapCardPreview: Bool {
        cardPresented && state.mapFocusID != nil && state.mapFocusID == state.selectedID
    }
    private var embedsCameraPanel: Bool {
        if #available(iOS 26.0, *) { return false }
        return state.usesTabletop
    }
    private var inlineCameraVisible: Bool { embedsCameraPanel && state.panel == .camera }
    private var modalPanel: Binding<ExploreState.Panel?> {
        Binding(get: { inlineCameraVisible ? nil : state.panel }, set: { panel in
            if !inlineCameraVisible { state.panel = panel }
        })
    }
    private var overviewMeasurement: String {
        #if DEBUG
        return state.overviewMeasurement + state.parkMotionMeasurement
        #else
        return ""
        #endif
    }
    private var cameraAzimuth: String {
        if state.reviewGalleryProgress == 1 { return "Подход завершён" }
        if let viewpoint = state.cityViewpoint { return viewpoint.title }
        let degrees = (state.azimuth * 180 / .pi).truncatingRemainder(dividingBy: 360)
        return "\((Int(degrees.rounded()) + 360) % 360)°"
    }

    var body: some View {
        ZStack {
            ivory.ignoresSafeArea()
            if tabletopPresented {
                TabletopView(state: state) {
                    tabletopPresented = false
                    if state.sceneClosed { state.openScene() }
                }
            } else if state.catalogue != nil {
                overview
                    .accessibilityHidden(state.panel != nil || cardPresented)
                    .allowsHitTesting(state.panel == nil && !cardPresented)
            } else if let error = state.packageError {
                failure(error)
            } else {
                loadingStatus("Открываем Мир…").accessibilityIdentifier("package.loading")
            }
            if embedsCameraPanel, state.catalogue != nil {
                // Keep the iOS 18 camera controls mounted through phase changes and AR entry.
                ExplorePanel(panel: .camera, state: state, embeddedCamera: true)
                    .opacity(inlineCameraVisible ? 1 : 0)
                    .accessibilityHidden(!inlineCameraVisible)
                    .allowsHitTesting(inlineCameraVisible)
            }
        }
        .tint(spruce)
        .preferredColorScheme(.light)
        .statusBarHidden(state.usesFullscreenScene && (state.usesTabletop || cameraAvailable))
        .task {
            if let initialCamera, state.catalogue == nil {
                state.cityViewpoint = initialCamera
                state.selectedID = initialStoryID
            }
            await state.runWithOptionalMetrics()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            state.closeScene(error: tabletopPresented ? nil : "MEMORY")
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            if state.profiling { SceneProfile.thermal(ProcessInfo.processInfo.thermalState) }
            state.metrics?.record("thermal_changed")
        }
        .onChange(of: phase) { _, phase in
            if phase == .background { state.abortMetrics(reason: "APP_BACKGROUNDED") }
            syncAtmosphere()
        }
        .onChange(of: cameraAvailable) { _, available in
            if !available, state.panel == .camera { state.panel = nil }
            syncAtmosphere()
        }
        .onChange(of: soundEnabled) { _, _ in syncAtmosphere() }
        .onChange(of: tabletopPresented) { _, _ in syncAtmosphere() }
        .onChange(of: state.panel) { previous, current in
            if embedsCameraPanel && previous == .camera && current == nil { openRequestedTabletop() }
        }
        .onChange(of: state.timeOfDay) { _, _ in syncAtmosphere() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            if state.usesCenterExperience { state.atmosphere.interruption(notification) }
        }
        .onDisappear {
            if state.usesCenterExperience {
                state.atmosphere.sync(active: false, enabled: soundEnabled, phase: state.timeOfDay)
            }
        }
        .sheet(item: modalPanel, onDismiss: {
            state.listCardPreviewID = nil
            openRequestedTabletop()
        }) { panel in
            ExplorePanel(panel: panel, state: state, visit: visitActions(close: { state.panel = nil }))
        }
        .sheet(isPresented: $cardPresented, onDismiss: { focusedPlace = state.selectedID }) {
            if let place = state.selected, let catalogue = state.catalogue {
                NavigationStack {
                    PlaceCard(place: place, catalogue: catalogue,
                              visit: visitActions(close: { cardPresented = false }))
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Готово") { cardPresented = false }
                                    .accessibilityIdentifier("place.card.done")
                            }
                        }
                }
                .presentationDetents(state.usesWalk && !showsMapCardPreview ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }
    private func openRequestedTabletop() {
        guard state.tabletopRequested else { return }
        state.tabletopRequested = false
        tabletopPresented = cameraAvailable
    }

    private func visitActions(close: @escaping () -> Void) -> VisitCardActions? {
        guard state.usesWalk else { return nil }
        return VisitCardActions(walk: state.walk, mapAvailable: cameraAvailable,
                                startWalk: {
            close()
            if state.walk?.followsTerrain == true { state.clearMapNavigation() }
            state.walkStepIndex = 0
        }, showCafe: { place in
            close()
            state.selectedID = place.id
            state.cafePreviewID = place.id
        })
    }

    private func showCastle() {
        state.walkStepIndex = nil
        state.cafePreviewID = nil
        state.selectedID = "story.mir.castle"
        cardPresented = true
    }
    private func syncAtmosphere() {
        guard state.usesCenterExperience else { return }
        state.atmosphere.sync(active: phase == .active && cameraAvailable && !tabletopPresented,
                              enabled: soundEnabled, phase: state.timeOfDay, crossfade: state.usesParkExperience)
    }
    @ViewBuilder private func loadingStatus(_ title: String) -> some View {
        if state.usesCenterExperience {
            // Avoid the circular UIKit progress view teardown seen during startup on iOS 18.
            Text(title).font(.callout)
        } else {
            ProgressView(title)
        }
    }
    private var overview: some View {
        GeometryReader { safeArea in
            let insets = safeArea.safeAreaInsets
            let topPadding = state.usesFullscreenScene ? max(0, 20 - insets.top) : 0
            // The credit can sit just inside the Home-indicator inset while keeping the gesture clear.
            let bottomPadding = state.usesFullscreenScene ? (insets.bottom >= 30 ? -6 : max(0, 8 - insets.bottom)) : 0
            ZStack(alignment: .top) {
                world(insets: insets, topPadding: topPadding, bottomPadding: bottomPadding)
                    .ignoresSafeArea(.container, edges: state.usesFullscreenScene ? .all : [])
                controls
                    .padding(.top, topPadding)
                    .padding(.bottom, bottomPadding)
            }
        }
    }

    private func world(insets: EdgeInsets, topPadding: CGFloat, bottomPadding: CGFloat) -> some View {
        GeometryReader { viewport in
            worldCanvas(insets: insets, topPadding: topPadding, bottomPadding: bottomPadding)
                .frame(height: viewport.size.height * (showsMapCardPreview || showsListCardPreview ? 0.50 : 1))
        }
    }

    private func worldCanvas(insets: EdgeInsets, topPadding: CGFloat, bottomPadding: CGFloat) -> some View {
        GeometryReader { viewport in
            if let scene = state.scene, state.sceneError == nil {
                MirScene(scene: scene, places: state.visible, state: state, active: phase == .active,
                         generation: state.sceneGeneration, streetScale: state.streetCameraScale,
                         galleryProgress: state.reviewGalleryProgress,
                         gesturesBlocked: state.panel != nil || cardPresented || state.isGuidedMap,
                         reduceMotion: reduceMotion)
                    .id(state.sceneGeneration)
                    .accessibilityLabel("Миниатюра Мира. Выберите место из списка или поверните сцену.")
                    .accessibilityValue(overviewMeasurement)
                    .accessibilityIdentifier("mir.scene")
                if let walk = state.walk, let index = state.walkStepIndex, let step = state.walkStep {
                    if walk.followsTerrain {
                        WalkWaypoints(start: index == 0 ? state.walkProjection.first ?? nil : nil,
                                      end: index == 0 || index == walk.steps.count - 1
                                        ? state.walkProjection.last ?? nil : nil, current: nil)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    } else {
                        WalkTrace(points: state.walkProjection, current: step.pointIndex,
                                  emphasized: walk.highlightedSegment(at: index))
                    }
                }
                if state.usesCenterExperience, state.cityViewpoint == nil, !state.isGuidedMap {
                    MirClouds(distance: state.distance, ceiling: state.cloudCeiling, phase: state.timeOfDay,
                              animates: SceneAtmosphere.isEnabled && phase == .active && !reduceMotion)
                }
                if !state.reviewsMirSquare && state.cityViewpoint != .atlasSquare && (state.cafePreviewID != nil ||
                    (state.cityViewpoint?.isCastleCloseUp != true && state.cityViewpoint != .horizonOutlook)) {
                    let minY = insets.top + topPadding + headerHeight + 36
                    let bottomClearance = showsMapCardPreview || showsListCardPreview ? 20 : insets.bottom + bottomPadding + footerHeight + 36
                    let maxY = viewport.size.height - bottomClearance
                    let markerBounds = CGRect(x: 24, y: minY, width: max(0, viewport.size.width - 48),
                                              height: max(0, maxY - minY))
                    markerLayer(size: viewport.size, bounds: state.usesFullscreenScene ? markerBounds : nil)
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack {
                if let returnToDestinations {
                    Button {
                        state.closeScene()
                        returnToDestinations()
                    } label: {
                        Label("Мир", systemImage: "chevron.left")
                            .font(.title2.bold()).padding(.horizontal, 16).padding(.vertical, 10)
                            .background(ivory, in: Capsule())
                    }
                    .accessibilityLabel("К выбору города")
                    .accessibilityIdentifier("destinations.back")
                } else {
                    Text("Мир").font(.title2.bold()).padding(.horizontal, 20).padding(.vertical, 10)
                        .background(ivory, in: Capsule())
                }
                Spacer()
                if state.usesCenterExperience {
                    Button { soundEnabled.toggle() } label: {
                        Image(systemName: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.body.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: 44, height: 44)
                            .background(ivory, in: Circle())
                    }
                    .accessibilityLabel("Звуки Мира")
                    .accessibilityValue(soundEnabled ? "Включены" : "Выключены")
                    .accessibilityIdentifier("mir.sound")
                    .disabled(!cameraAvailable)
                }
                if state.isGuidedMap {
                    Button("На карту", systemImage: "xmark") {
                        if state.cafePreviewID != nil { state.selectedID = "story.mir.castle" }
                        state.walkStepIndex = nil
                        state.cafePreviewID = nil
                    }
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
                    .background(ivory, in: Capsule())
                    .accessibilityIdentifier("visit.exit")
                } else {
                    Button { state.resetMapOverview() } label: {
                        Image(systemName: "location.north.circle.fill").font(.title).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: 48, height: 48).background(ivory, in: Circle())
                    }
                    .accessibilityLabel("Вернуть север наверх")
                    .accessibilityIdentifier("camera.north")
                    .disabled(!cameraAvailable)
                    .opacity(cameraAvailable ? 1 : 0.45)
                    Button { state.panel = .camera } label: {
                        Image(systemName: "viewfinder").font(.title3).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: 44, height: 44).background(ivory, in: Circle())
                    }
                    .accessibilityLabel("Ракурс")
                    .accessibilityValue(cameraAzimuth)
                    .accessibilityIdentifier("camera.menu")
                    .disabled(!cameraAvailable)
                    .opacity(cameraAvailable ? 1 : 0.45)
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headerHeight = $0 }
            if state.profiling {
                HStack {
                    Text(state.sceneSource.label).font(.caption.bold())
                    if state.metricsEnabled {
                        Text(state.metricsStatus)
                            .accessibilityIdentifier("qa.metrics.status")
                    } else {
                        Button(state.sceneClosed ? "Открыть карту" : "Закрыть карту") {
                            if state.sceneClosed { state.openScene() } else { state.closeScene() }
                        }
                        .accessibilityIdentifier("profile.scene.toggle")
                        .disabled(state.sceneError != nil)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(ivory, in: Capsule())
            }
            if let error = state.sceneError {
                ContentUnavailableView {
                    Label("Миниатюра недоступна", systemImage: "cube.transparent")
                } description: {
                    Text("Места, история и источники доступны в списке. Код \(error)")
                } actions: {
                    Button("Открыть места") { state.panel = .places }
                }
                .accessibilityIdentifier("scene.error")
            } else if state.scene == nil && !state.sceneClosed {
                loadingStatus("Загружаем миниатюру…").padding().background(ivory, in: Capsule())
            }
            Spacer()
            VStack(spacing: state.usesFullscreenScene ? 4 : 12) {
                if let walk = state.walk, let index = state.walkStepIndex {
                    WalkStepsCard(walk: walk, index: index, changeStep: { state.walkStepIndex = $0 },
                                  finish: showCastle)
                        .background(ivory, in: RoundedRectangle(cornerRadius: 22))
                } else if state.cafePreviewID != nil, let cafe = state.selected {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(cafe.displayName, systemImage: cafe.symbol).font(.headline)
                        if let address = state.cafePreview?.address {
                            Text(address).font(.subheadline)
                        }
                        Text("Метка заведения. Вход уточняйте на месте.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("К замку", systemImage: "arrow.uturn.backward", action: showCastle)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("visit.return.castle")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ivory, in: RoundedRectangle(cornerRadius: 22))
                } else {
                    if let place = state.focusedMapPlace {
                        Label(place.displayName, systemImage: place.symbol)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(ivory, in: Capsule())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(place.displayName)
                            .accessibilityIdentifier("mir.focused-place")
                    }
                    if cameraAvailable, let initialCamera, state.cityViewpoint == initialCamera {
                        let story = state.catalogue?.stories.first { $0.id == initialStoryID }
                        let title = story?.displayName ?? initialCamera.title
                        Label(title, systemImage: story?.symbol ?? "mappin")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(ivory, in: Capsule())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(title)
                            .accessibilityIdentifier("mir.atlas.focus")
                    }
                    if state.categories.isEmpty {
                        emptyNotice("Все категории выключены")
                    } else if state.visible.filter({ $0.category != nil }).isEmpty {
                        emptyNotice("В выбранных категориях пока нет проверенных мест")
                    }
                    HStack(spacing: 0) {
                        Button { state.panel = .places } label: {
                            actionLabel("Места", icon: "mappin.and.ellipse")
                        }.accessibilityIdentifier("open.places")
                        Divider().frame(height: 26)
                        Button { state.panel = .layers } label: {
                            actionLabel("Слои", icon: "square.3.layers.3d")
                        }.accessibilityIdentifier("open.layers")
                    }
                    .font(.headline).background(ivory, in: RoundedRectangle(cornerRadius: 22))
                }
                sourcesButton
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { footerHeight = $0 }
        }
        .padding(.horizontal, 20).padding(.top, 8)
        .padding(.bottom, state.usesFullscreenScene ? 0 : 8)
    }

    private func actionLabel(_ title: String, icon: String) -> some View {
        Group {
            if state.usesFullscreenScene && dynamicType.isAccessibilitySize {
                Text(title)
            } else {
                Label(title, systemImage: icon)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var sourcesButton: some View {
        if state.usesFullscreenScene {
            Button { state.panel = .sources } label: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        openStreetMapCredit
                        Text("·")
                        Text("Источники").fontWeight(.semibold)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 2) {
                        openStreetMapCredit
                        Text("Источники").fontWeight(.semibold)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .multilineTextAlignment(.center)
                .padding(.horizontal, dynamicType.isAccessibilitySize ? 6 : 12)
                .padding(.vertical, 3)
                .background(ivory, in: RoundedRectangle(cornerRadius: 15))
                .frame(minHeight: 44, alignment: .bottom)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Источники, © OpenStreetMap contributors")
            .accessibilityIdentifier("open.sources")
        } else {
            Button("© OpenStreetMap contributors · Источники") { state.panel = .sources }
                .font(.caption).padding(8).background(ivory, in: Capsule())
                .accessibilityIdentifier("open.sources")
        }
    }
    private var openStreetMapCredit: some View {
        Text("© OpenStreetMap contributors")
            .font(dynamicType.isAccessibilitySize ? .caption2 : .caption)
    }

    private func emptyNotice(_ text: String) -> some View {
        VStack {
            Text(text).multilineTextAlignment(.center)
            Button("Выбрать категории") { state.panel = .layers }
        }.padding().background(ivory, in: RoundedRectangle(cornerRadius: 16))
    }
    private func markerLayer(size: CGSize, bounds: CGRect?) -> some View {
        let protectedCastle = state.westOverviewWeight > 0 ? state.castleProjection : nil
        let places = state.isGuidedMap ? state.visible : state.focusedMapPlace.map { [$0] } ?? state.visible
        var markers = MarkerLayout.positions(places: places, projected: state.projected,
                                             castle: state.castleProjection, size: size, bounds: bounds,
                                             allowsSideOffsets: state.sceneSource.usesExpandedOrbit && state.cityViewpoint == nil,
                                             protectsSilhouette: protectedCastle != nil)
        let cafe = "poi.mir.center.ragneda"
        if let id = state.cafePreviewID, let ground = state.projected[id] {
            markers = [id: CGPoint(x: ground.x, y: ground.y - 44)]
        } else if state.cityViewpoint == .ragnedaFront, let marker = markers[cafe] {
            // Keep the entrance and sign readable in this close view.
            markers[cafe] = CGPoint(x: max(bounds?.minX ?? 26, marker.x - 48),
                                    y: max(bounds?.minY ?? 104, marker.y - 100))
        }
        return ZStack {
            ForEach(places) { place in
                if let marker = markers[place.id], let ground = state.projected[place.id],
                   let end = MarkerLayout.leaderEnd(from: marker, to: ground, protecting: protectedCastle,
                                                    isCastle: place.id == "story.mir.castle") {
                    let line = Path { path in path.move(to: end); path.addLine(to: marker) }
                    line.stroke(spruce, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .overlay(line.stroke(ivory, style: StrokeStyle(lineWidth: 1.5, lineCap: .round)))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            ForEach(places) { place in
                if let marker = markers[place.id] {
                    Button {
                        state.selectMapPlace(place.id)
                        cardPresented = true
                    } label: {
                        Image(systemName: place.symbol)
                            .font(.title3.bold()).foregroundStyle(ivory)
                            .dynamicTypeSize(...DynamicTypeSize.large)
                            .frame(width: 44, height: 44)
                            .background(place.category == .cafe ? Color.brown : spruce, in: Circle())
                            .overlay(Circle().strokeBorder(ivory, lineWidth: state.selectedID == place.id ? 4 : 2))
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 3)
                    }
                    .position(marker)
                    .highPriorityGesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !state.isGuidedMap, state.cityViewpoint == nil, abs(value.translation.width) > 8 {
                                state.azimuth += Float(value.translation.width - markerTranslation) * 0.007
                                markerTranslation = value.translation.width
                            }
                        }
                        .onEnded { value in
                            if hypot(value.translation.width, value.translation.height) < 8 {
                                state.selectMapPlace(place.id)
                                cardPresented = true
                            }
                            markerTranslation = 0
                        })
                    .accessibilityAction {
                        state.selectMapPlace(place.id)
                        cardPresented = true
                    }
                    .accessibilityLabel(place.displayName)
                    .accessibilityAddTraits(state.selectedID == place.id ? .isSelected : [])
                    .accessibilityIdentifier("marker.\(place.id)")
                    .accessibilityFocused($focusedPlace, equals: place.id)
                }
            }
        }
    }
    private func failure(_ error: String) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                Text("Не удалось открыть пакет Мира").font(.title2.bold())
                Text(error).font(.callout)
                Button("Повторить") { Task { await state.load() } }.buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("package.retry")
                Text("При появлении связи проверьте обновление приложения. Повреждённую установку можно переустановить. Ошибка пакета в этой версии требует исправленного выпуска.")
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.0"
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
                Text("Vieža \(version) (\(build))").font(.caption)
                Button("Скопировать сведения об ошибке") { UIPasteboard.general.string = "Vieža \(version) (\(build)) by.mir \(error)" }
            }.padding(28)
        }.accessibilityIdentifier("package.error")
    }
}

/// Deterministic screen offsets preserve the original geographic projection as the leader-line endpoint.
enum MarkerLayout {
    static func positions(places: [Place], projected: [String: CGPoint], castle: CGRect?,
                          size: CGSize, bounds: CGRect? = nil, allowsSideOffsets: Bool = false,
                          protectsSilhouette: Bool = false) -> [String: CGPoint] {
        var result: [String: CGPoint] = [:]
        for place in places {
            guard let point = projected[place.id] else { continue }
            if allowsSideOffsets, let castle {
                let restaurant = place.id == "poi.mir.004" && !protectsSilhouette
                let others = Array(result.values)
                let preferred = CGPoint(x: point.x, y: max(bounds?.minY ?? 90, point.y - 48))
                let belowCastle = restaurant ? restaurantPosition(anchor: point, castle: castle, size: size, bounds: bounds,
                                                                      otherMarkers: others) : nil
                result[place.id] = belowCastle ?? position(near: preferred, anchor: point, size: size, bounds: bounds,
                                                              avoiding: castle, otherMarkers: others,
                                                              protectsSilhouette: protectsSilhouette)
                continue
            }
            if place.id == "poi.mir.004", let castle {
                result[place.id] = restaurantPosition(anchor: point, castle: castle, size: size, bounds: bounds,
                                                      otherMarkers: Array(result.values))
                continue
            }
            let preferred = CGPoint(x: point.x, y: max(bounds?.minY ?? 90, point.y - 48))
            var marker = preferred
            for _ in 0..<8 {
                if result.values.allSatisfy({ hypot($0.x-marker.x, $0.y-marker.y) >= 54 }) { break }
                marker.y -= 54
            }
            if bounds.map({ $0.contains(marker) }) ?? (marker.y > 80 && marker.y < size.height - 150) {
                result[place.id] = marker
            }
        }
        return result
    }

    private static func position(near preferred: CGPoint, anchor: CGPoint, size: CGSize, bounds: CGRect?, avoiding castle: CGRect,
                                 otherMarkers: [CGPoint], protectsSilhouette: Bool) -> CGPoint? {
        let margin: CGFloat = protectsSilhouette ? 36 : 30
        let clearance = castle.insetBy(dx: -margin, dy: -margin)
        let offsets: [CGFloat] = [0, -54, 54, -108, 108, -162, 162]
        let xs = offsets.map { preferred.x + $0 } + [clearance.minX, clearance.maxX]
        let ys = offsets.map { preferred.y + $0 } + [clearance.minY, clearance.maxY]
        let candidates = xs.flatMap { x in
            ys.map { y in CGPoint(x: x, y: y) }
        }
        let available = candidates.filter { marker in
            (bounds.map { $0.contains(marker) } ?? (marker.x >= 24 && marker.x <= size.width - 24
                && marker.y >= 90 && marker.y <= size.height - 150))
                && !(marker.x > clearance.minX && marker.x < clearance.maxX
                     && marker.y > clearance.minY && marker.y < clearance.maxY)
                && separated(marker, from: otherMarkers)
        }
        // Keep leaders from nearby off-castle places on the same side of the castle when space permits.
        let clear = available.filter { marker in
            if protectsSilhouette { return entry(from: marker, to: anchor, in: castle.insetBy(dx: -4, dy: -4)) == nil }
            return max(anchor.x, marker.x) <= castle.minX || min(anchor.x, marker.x) >= castle.maxX
                || max(anchor.y, marker.y) <= castle.minY || min(anchor.y, marker.y) >= castle.maxY
        }
        return (clear.isEmpty ? available : clear).min { lhs, rhs in
            hypot(lhs.x - preferred.x, lhs.y - preferred.y) < hypot(rhs.x - preferred.x, rhs.y - preferred.y)
        }
    }

    static func leaderEnd(from marker: CGPoint, to ground: CGPoint, protecting castle: CGRect?, isCastle: Bool) -> CGPoint? {
        guard let castle, let t = entry(from: marker, to: ground, in: castle.insetBy(dx: -4, dy: -4)) else { return ground }
        guard isCastle else { return nil }
        return CGPoint(x: marker.x + (ground.x - marker.x) * t, y: marker.y + (ground.y - marker.y) * t)
    }

    private static func entry(from start: CGPoint, to end: CGPoint, in box: CGRect) -> CGFloat? {
        var lower: CGFloat = 0
        var upper: CGFloat = 1
        for (origin, delta, minimum, maximum) in [(start.x, end.x - start.x, box.minX, box.maxX),
                                                   (start.y, end.y - start.y, box.minY, box.maxY)] {
            if delta == 0 {
                guard (minimum...maximum).contains(origin) else { return nil }
                continue
            }
            let a = (minimum - origin) / delta
            let b = (maximum - origin) / delta
            lower = max(lower, min(a, b))
            upper = min(upper, max(a, b))
            if lower > upper { return nil }
        }
        return lower
    }

    static func restaurantPosition(anchor: CGPoint, castle: CGRect, size: CGSize, bounds: CGRect? = nil,
                                   otherMarkers: [CGPoint]) -> CGPoint? {
        let left = bounds?.minX ?? 24
        let right = bounds?.maxX ?? (size.width - 24)
        let top = bounds?.minY ?? 90
        let bottom = bounds?.maxY ?? (size.height - 128)
        guard right >= left, bottom >= top else { return nil }
        let clearance: CGFloat = 30 // 22 pt radius and 8 pt of free space.
        let x = min(right, max(left, anchor.x - 24))
        let y = max(top, anchor.y + 38, castle.maxY + clearance)
        let below = CGPoint(x: x, y: y)
        if y <= bottom, separated(below, from: otherMarkers) { return below }

        // For a very tight crop, try the sides or the space above. The list is available if none fits.
        let sideY = min(bottom, max(top, anchor.y))
        let above = CGPoint(x: x, y: min(bottom, castle.minY - clearance))
        let candidates = [CGPoint(x: max(left, castle.maxX + clearance), y: sideY),
                          CGPoint(x: min(right, castle.minX - clearance), y: sideY), above]
        return candidates.first { marker in
            marker.x >= left && marker.x <= right && marker.y >= top && marker.y <= bottom
                && separated(marker, from: otherMarkers)
        }
    }

    private static func separated(_ marker: CGPoint, from others: [CGPoint]) -> Bool {
        others.allSatisfy { hypot($0.x - marker.x, $0.y - marker.y) >= 54 }
    }
}

struct ExplorePanel: View {
    let panel: ExploreState.Panel
    @Bindable var state: ExploreState
    var embeddedCamera = false
    var visit: VisitCardActions?
    @Environment(\.dismiss) private var dismiss
    @State private var cardDetent: PresentationDetent = .medium

    private var previewsPlace: Bool { panel == .places && state.listCardPreviewID != nil }
    private var usesLargePanel: Bool { panel == .camera || (state.usesWalk && panel == .places) }
    private var detents: Set<PresentationDetent> {
        usesLargePanel && !previewsPlace ? [.large] : [.medium, .large]
    }

    @ViewBuilder var body: some View {
        if embeddedCamera {
            VStack(spacing: 0) {
                HStack {
                    Text("Ракурс").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Готово", action: closeCamera)
                        .frame(minHeight: 44)
                        .accessibilityHidden(state.panel != .camera)
                        .accessibilityIdentifier("camera.close")
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                Divider()
                camera
            }
            .background(ivory.ignoresSafeArea())
        } else {
            NavigationStack {
                Group {
                    switch panel {
                    case .places: places
                    case .layers: layers
                    case .camera: camera
                    case .sources:
                        if let catalogue = state.catalogue { SourcesView(sources: catalogue.sources) }
                    }
                }
                .navigationTitle(panel == .places ? "Места" : panel == .layers ? "Что показать" : panel == .camera ? "Ракурс" : "Источники")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { dismiss() }
                            .accessibilityIdentifier(panel == .camera ? "camera.close" : "explore.panel.done")
                    }
                }
            }
            .presentationDetents(detents, selection: Binding(
                get: { usesLargePanel && !previewsPlace ? .large : cardDetent },
                set: { if !usesLargePanel || previewsPlace { cardDetent = $0 } }
            ))
            .presentationDragIndicator(.visible)
        }
    }
    private func closeCamera() {
        state.panel = nil
    }
    private var places: some View {
        List {
            ForEach(state.visible) { place in
                NavigationLink {
                    if let catalogue = state.catalogue {
                        PlaceCard(place: place, catalogue: catalogue, visit: visit)
                            .onAppear {
                                state.selectMapPlace(place.id)
                                if !state.isGuidedMap && state.mapFocusID == place.id {
                                    cardDetent = .medium
                                    state.listCardPreviewID = place.id
                                }
                            }
                            .onDisappear {
                                if state.listCardPreviewID == place.id { state.listCardPreviewID = nil }
                            }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(place.displayName, systemImage: place.symbol)
                        if place.id == visit?.walk?.parkingID {
                            Text("Пешие шаги к замку").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 8)
                }.accessibilityIdentifier("place.\(place.id)")
            }
            if state.visible.filter({ $0.category != nil }).isEmpty {
                Text(state.categories.isEmpty ? "Все категории выключены" : "В выбранных категориях пока нет проверенных мест")
                Button("Выбрать категории") { state.panel = .layers }
            }
        }.listStyle(.plain)
    }
    private var camera: some View {
        ScrollViewReader { proxy in
          ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if state.usesTabletop {
                    Button {
                        state.tabletopRequested = true
                        state.panel = nil
                    } label: {
                        Label("Поставить Мир на стол", systemImage: "arkit")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("camera.tabletop")
                    .id("camera-top")
                }
                if state.sceneSource == .artCity {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Освещение").font(.headline)
                        HStack {
                            ForEach(state.lightingOptions) { phase in
                                Button(state.lightingTitle(phase)) {
                                    state.timeOfDay = phase
                                    state.panel = nil
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityAddTraits(state.timeOfDay == phase ? .isSelected : [])
                                .accessibilityIdentifier("camera.light.\(state.lightingID(phase))")
                                .disabled(phase == .night && state.nightLighting == nil)
                            }
                        }
                    }
                }
                if state.reviewsMirSquare {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 125))]) {
                        ForEach(CityViewpoint.squareReviewViews) { cityCameraButton($0) }
                        Button("Подход в движении") {
                            closeCamera()
                            state.reviewGalleryApproach()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("city.camera.gallery-motion")
                    }
                }
                if state.usesCenterExperience {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Масштаб").font(.headline)
                        ViewThatFits(in: .horizontal) {
                            HStack { scaleOptions }
                            VStack(alignment: .leading) { scaleOptions }
                        }
                    }
                }
                if state.offersStreetDetailViews {
                    HStack {
                        Button("Обзор") { proxy.scrollTo("angles", anchor: .top) }
                            .accessibilityIdentifier("camera.jump.overview")
                        Button("Улицы") { proxy.scrollTo("streets", anchor: .top) }
                            .accessibilityIdentifier("camera.jump.streets")
                        Button("Замок") { proxy.scrollTo("castle", anchor: .top) }
                            .accessibilityIdentifier("camera.jump.castle")
                    }
                    .buttonStyle(.bordered)
                }
                if state.sceneSource.supportsCityViews {
                    Text("Улицы Мира").font(.headline).id("streets")
                    let mainViews = state.sceneSource.usesExpandedOrbit
                        ? CityViewpoint.streets + [.square] : CityViewpoint.streets
                    let artViews: [CityViewpoint] = state.usesCenterExperience ? [.squareClose, .ragnedaFront, .litStreet] : [.litStreet]
                    let streetViews: [CityViewpoint] = state.offersStreetDetailViews ? [.mainStreet, .kirovaStreet, .moskovskayaStreet] : []
                    let galleryViews: [CityViewpoint] = state.usesMirQuarter && !state.reviewsMirSquare ? [.mirumGallery] : []
                    let viewpoints = state.sceneSource == .artCity ? mainViews + artViews + streetViews + galleryViews : mainViews
                    if state.usesCenterExperience {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], alignment: .leading) {
                            ForEach(viewpoints) { cityCameraButton($0) }
                        }
                    } else {
                        ForEach(viewpoints) { cityCameraButton($0) }
                    }
                }
                Text("Азимут").font(.headline).id("angles")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], spacing: 16) {
                    ForEach(0..<8) { index in
                        Button("\(index * 45)°") {
                            state.cityViewpoint = nil
                            state.azimuth = Float(index) * .pi / 4
                            closeCamera()
                        }.buttonStyle(.bordered).frame(minHeight: 44)
                    }
                }
                if state.usesHorizonExperience {
                    cityCameraButton(.horizonOutlook)
                }
                if !state.usesCenterExperience {
                    Text("Масштаб").font(.headline)
                    scaleOptions
                }
                Text(MapInteraction.allowsFreePan
                     ? "Один палец вращает карту, два перемещают её. Сведите пальцы для отдаления."
                     : "Поворот и масштаб также доступны жестами на миниатюре.").font(.footnote)
                if state.sceneSource.supportsCityViews {
                    Text("Замок крупным планом").font(.headline).id("castle")
                    if state.usesParkExperience {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], alignment: .leading) {
                            ForEach([CityViewpoint.parkGate, .parkShore, .parkGrove, .pondCastle]
                                    + CityViewpoint.parkAerialViews) { cityCameraButton($0) }
                        }
                    }
                    if state.offersStreetDetailViews {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], alignment: .leading) {
                            ForEach([CityViewpoint.courtyard, .courtWell, .gatePassage, .castlePark, .castleMoat]) { cityCameraButton($0) }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 125))], spacing: 12) {
                        ForEach(CityViewpoint.castleViews) { viewpoint in
                            Button(viewpoint.title) {
                                state.cityViewpoint = viewpoint
                                closeCamera()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("city.camera.\(viewpoint.rawValue)")
                        }
                    }
                    if state.sceneSource.usesExpandedOrbit {
                        Button(CityViewpoint.southeastTower.title) {
                            state.cityViewpoint = .southeastTower
                            closeCamera()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("city.camera.southeastTower")
                    }
                    if state.sceneSource == .artCity && !state.usesParkExperience {
                        Button(CityViewpoint.pondCastle.title) {
                            state.cityViewpoint = .pondCastle
                            state.panel = nil
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("city.camera.pondCastle")
                    }
                }
            }.padding(24)
          }
          .onChange(of: state.panel) { previous, current in
              if embeddedCamera, previous == .camera, current == nil {
                  proxy.scrollTo("camera-top", anchor: .top)
              }
          }
        }
    }
    @ViewBuilder private var scaleOptions: some View {
        Button("Общий план") {
            state.cityViewpoint = nil
            state.clearMapNavigation()
            state.distance = state.usesParkExperience ? 650 : 550
            closeCamera()
        }.buttonStyle(.bordered)
        if state.usesCenterExperience, state.cityViewpoint?.allowsStreetGestures == true {
            Button("Ближе") { state.streetCameraScale = 1; closeCamera() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("camera.street.near")
            Button("Дальше") { state.streetCameraScale = 3.6; closeCamera() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("camera.street.far")
        } else {
            Button("Ближе") { state.cityViewpoint = nil; state.clearMapNavigation(); state.distance = 350; closeCamera() }.buttonStyle(.bordered)
            if state.usesCenterExperience {
                Button("Издалека") { state.cityViewpoint = nil; state.clearMapNavigation(); state.distance = 950; closeCamera() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("camera.far")
            }
        }
    }
    private func cityCameraButton(_ viewpoint: CityViewpoint) -> some View {
        Button(viewpoint.title) {
            if state.reviewsMirSquare { state.cancelGalleryReviewApproach() }
            state.cityViewpoint = viewpoint
            closeCamera()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("city.camera.\(viewpoint.rawValue)")
    }
    private var layers: some View {
        List {
            ForEach(PlaceCategory.mirCategories) { category in
                Toggle(isOn: Binding(get: { state.categories.contains(category) }, set: { state.setCategory(category, enabled: $0) })) {
                    HStack {
                        Label(category.title, systemImage: category.symbol)
                        Spacer()
                        Text("\(state.catalogue?.pois.filter { $0.category == category }.count ?? 0)").monospacedDigit()
                    }
                }.accessibilityIdentifier("category.\(category.rawValue)")
            }
            Text("Замок остаётся ориентиром. Для категорий с нулём места ещё проверяются.").font(.footnote)
        }
    }
}

struct PlaceCard: View {
    let place: Place
    let catalogue: Catalogue
    var visit: VisitCardActions?
    var showPalace: (() -> Void)?
    var inlineHistory = false
    var showInMiniature: (() -> Void)?
    var planNesvizhWalk: (() -> Void)?
    var walkStop: NesvizhWalk.Step?
    @State private var mapError = false
    @AccessibilityFocusState private var headingFocused: Bool
    private var day: String { Fact.minskDay(Date()) }
    private var isVisitCastle: Bool { visit != nil && place.id == "story.mir.castle" }
    private var isWalkParking: Bool { visit != nil && place.id == (visit?.walk?.parkingID ?? "poi.mir.005") }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(place.displayName).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("card.\(place.id)").accessibilityFocused($headingFocused)
                if isWalkParking, let visit { parkingWalk(visit) }
                if isVisitCastle, let visit { castleVisit(visit) }
                if let planNesvizhWalk {
                    Button("Пешая прогулка отсюда", systemImage: "figure.walk", action: planNesvizhWalk)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("nesvizh.walk.parking")
                }
                if let walkStop {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Подход и посещение").font(.headline).accessibilityAddTraits(.isHeader)
                        Text(walkStop.accessNote).font(.subheadline)
                        Link("Официальная информация", destination: walkStop.officialSource)
                    }
                    .accessibilityIdentifier("nesvizh.walk.card.access")
                }
                if let showPalace {
                    Button(action: showPalace) {
                        Label("К дворцу", systemImage: "viewfinder").foregroundStyle(.white)
                    }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("nesvizh.card.palace")
                }
                if let showInMiniature {
                    Button("Показать на миниатюре", systemImage: "viewfinder", action: showInMiniature)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("nesvizh.card.focus")
                }
                if let text = place.text {
                    if inlineHistory {
                        Text(text)
                    } else {
                    NavigationLink("История") {
                        ScrollView { VStack(alignment: .leading, spacing: 20) {
                            Text(place.displayName).font(.title.bold())
                            Text(text)
                            source(place.sourceId)
                        }.padding() }.navigationTitle("История")
                    }.accessibilityIdentifier("open.history")
                    }
                }
                if !isVisitCastle {
                    ForEach(Array(place.facts.enumerated()), id: \.offset) { _, fact in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(fact.status(on: day)).font(.subheadline.bold())
                            if let value = fact.value { Text(value) }
                            if fact.key == "opening_hours", fact.state == "conflict" {
                                Text("Расписание уточняйте у заведения перед посещением.")
                            }
                            if let checked = fact.checkedOn { Text("Проверка \(checked)").font(.caption) }
                            if let review = fact.reviewBy { Text("Повторная сверка до \(review)").font(.caption) }
                            ForEach(fact.sourceIds, id: \.self) { source($0) }
                        }
                    }
                }
                if place.facts.isEmpty { Text("Нет проверенных сведений о часах и условиях посещения.") }
                if !isVisitCastle && !isWalkParking {
                    Button("Маршрут", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        guard let route = place.route, route.allowed(on: day, sources: catalogue.sources) else { return }
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: route.position.lat, longitude: route.position.lon)))
                        item.name = place.displayName
                        mapError = !item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(place.route?.allowed(on: day, sources: catalogue.sources) != true)
                    .accessibilityIdentifier("route")
                    if place.route?.allowed(on: day, sources: catalogue.sources) != true {
                        Text("Вход для маршрута пока не проверен").accessibilityIdentifier("route.unavailable")
                    }
                    if mapError { Text("Не удалось открыть Карты. Карточка остаётся доступна.") }
                }
                source(place.sourceId)
                NavigationLink("Все источники и права") { SourcesView(sources: catalogue.sources) }
                Text(inlineHistory ? "Точка на карте обозначает объект. Вход нужно подтвердить отдельно."
                     : "Координата OSM обозначает объект. Точность положения и условия входа требуют проверки.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { headingFocused = true }
    }

    private func parkingWalk(_ visit: VisitCardActions) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(visit.walk?.followsTerrain == true ? "Пешая прогулка" : "Пешком к замку")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let walk = visit.walk {
                Label("Около \(walk.approximateMetres) м · \(walk.destinationTitle)", systemImage: "figure.walk")
                Text(walk.accessNote).font(.subheadline).foregroundStyle(.secondary)
                Text(walk.destinationNote).font(.subheadline).foregroundStyle(.secondary)
                Button("Открыть пешие шаги", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath",
                       action: visit.startWalk)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!visit.mapAvailable)
                    .accessibilityIdentifier("walk.start")
                DisclosureGroup("Источники пешего подхода") {
                    ForEach(walk.sourceIDs, id: \.self) { source($0) }
                    ForEach(walk.wayIDs, id: \.self) { way in
                        if let url = URL(string: "https://www.openstreetmap.org/way/\(way)") {
                            Link("OpenStreetMap · дорожка \(way.formatted(.number.grouping(.never)))", destination: url)
                        }
                    }
                }.font(.footnote)
            } else {
                Text("Пешеходные дорожки от этой стоянки пока не подтверждены.")
                    .accessibilityIdentifier("walk.unavailable")
            }
        }
    }

    private func castleVisit(_ visit: VisitCardActions) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Посещение").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("visit.castle")
            if let walk = visit.walk {
                Text(walk.destinationNote).font(.subheadline).foregroundStyle(.secondary)
            }
            let facts = place.facts.filter { $0.key == "opening_hours" } + place.facts.filter { $0.key != "opening_hours" }
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: 4) {
                    Text(visitFactTitle(fact)).font(.subheadline.bold())
                    if let value = fact.value { Text(value).font(.subheadline) }
                    Text(fact.status(on: day)).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let walk = visit.walk {
                Text("Где поесть").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("visit.cafes")
                ForEach(walk.dining) { option in
                    if let place = catalogue.pois.first(where: { $0.id == option.id }) {
                        Button { visit.showCafe(place) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Label(place.displayName, systemImage: place.symbol).font(.headline)
                                Text(option.kind + " · " + option.address)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!visit.mapAvailable)
                        .accessibilityHint("Показать место на карте")
                        .accessibilityIdentifier("visit.cafe.\(place.id)")
                    }
                }
                DisclosureGroup("Источники адресов заведений") {
                    ForEach(Set(walk.dining.flatMap(\.sourceIDs)).sorted(), id: \.self) { source($0) }
                }.font(.footnote)
            }
            DisclosureGroup("Источники сведений о посещении") {
                ForEach(Set(place.facts.flatMap(\.sourceIds)).sorted(), id: \.self) { source($0) }
            }.font(.footnote)
        }
    }

    private func visitFactTitle(_ fact: Fact) -> String {
        switch fact.key {
        case "opening_hours": "Обычные часы работы"
        case "wheelchair": "Доступность"
        case "access": "Подъезд"
        default: "Условия"
        }
    }
    @ViewBuilder private func source(_ id: String) -> some View {
        if let item = catalogue.sources.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.attribution).font(.caption.bold())
                Text("Источник на \(item.asOf)").font(.caption)
                if let url = URL(string: item.url) { Link(item.url, destination: url).font(.caption).textSelection(.enabled) }
            }
        }
    }
}

struct SourcesView: View {
    let sources: [Source]
    var body: some View {
        List {
            Text("Сведения сохранены на устройстве. Для открытия сайтов нужна связь.")
            ForEach(sources) { source in
                Section(source.attribution) {
                    Text("Дата источника \(source.asOf)")
                    Text(source.rights).font(.footnote)
                    if let url = URL(string: source.url) { Link(source.url, destination: url).font(.footnote) }
                }
            }
        }.navigationTitle("Источники")
    }
}
