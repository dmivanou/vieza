import AVFoundation
import RealityKit
import SwiftUI

struct NesvizhView: View {
    private enum Focus {
        case overview, wideOverview, cityOverview, townHall, palace, courtyard, arcade, squareContext, townHallQuarter, palacePark, parkPaths(NesvizhOrbit), place(Place)

        var title: String {
            switch self {
            case .overview: "Общий план"
            case .wideOverview: "Весь Несвиж"
            case .cityOverview: "Город крупнее"
            case .townHall: "Ратуша"
            case .palace: "Дворец"
            case .courtyard: "Двор дворца"
            case .arcade: "Торговые ряды крупно"
            case .squareContext: "Площадь и кварталы"
            case .townHallQuarter: "Дворы Белорусской улицы"
            case .palacePark: "Дворцовый парк"
            case .parkPaths: "Парковые дорожки"
            case .place(let place): place.displayName
            }
        }

        var detail: NesvizhOrbit? {
            switch self {
            case .courtyard: .courtyard
            case .arcade: .arcade
            case .parkPaths(let camera): camera
            default: nil
            }
        }
    }
    private enum Sheet: Identifiable {
        case places, card(Place), cluster([Place]), walk
        var id: String {
            switch self {
            case .places: "places"
            case .card(let place): place.id
            case .cluster(let places): "cluster.\(places[0].id)"
            case .walk: "walk"
            }
        }
    }

    let returnToDestinations: () -> Void
    var initialLandmark: NesvizhLandmark?
    @State private var catalogue: Catalogue?
    @State private var map: NesvizhMap?
    @State private var error: String?
    @State private var reload = 0
    @State private var sheet: Sheet?
    @State private var previewCardID: String?
    @State private var cardDetent: PresentationDetent = .medium
    @State private var focusAfterDismiss: Focus?
    @State private var focus: Focus = .overview
    @State private var walk: NesvizhWalk?
    @State private var session: NesvizhWalkSession?
    @State private var planAfterDismiss: NesvizhWalk.Plan?
    @State private var layers: Set<PlaceCategory> = []
    @State private var placeSearch = ""
    @State private var azimuth: Float = 0
    @State private var zoom: Float = 1
    @State private var mapPanTarget: SIMD3<Float>?
    @State private var quarterReview: NesvizhQuarterCamera? = NesvizhQuarterCamera.reviewEnabled ? .front : nil
    @State private var reviewSweep: Float = 0
    @State private var reviewTurn: Task<Void, Never>?
    @State private var timeOfDay: NesvizhTimeOfDay = .day
    @State private var audio: NesvizhAudio?
    @AppStorage("nesvizh.ambience.enabled") private var soundEnabled = true
    @GestureState private var drag: Float = 0
    @GestureState private var walkDrag: CGSize = .zero
    @GestureState private var pinch: Float = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase

    private var angle: Int {
        let degrees = Int(((azimuth + drag) * 180 / .pi).truncatingRemainder(dividingBy: 360).rounded())
        return (degrees + 360) % 360
    }

    private var showsCardPreview: Bool { sheet != nil && previewCardID != nil && session == nil }

    var body: some View {
        VStack(spacing: 0) {
            header.foregroundStyle(spruce)
            mapContent
                .accessibilityHidden(sheet != nil)
            footer.foregroundStyle(spruce)
        }
        .background(ivory)
        .task(id: reload) { await load() }
        .onChange(of: timeOfDay) { _, _ in syncAudio(reason: "time") }
        .onChange(of: soundEnabled) { _, _ in syncAudio(reason: "mute") }
        .onChange(of: sheet?.id) { _, id in syncAudio(reason: id == nil ? "map-return" : "card") }
        .onChange(of: scenePhase) { _, phase in
            syncAudio(reason: phase == .active ? "foreground" : "background")
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) {
            audio?.interruption($0)
        }
        .onDisappear {
            reviewTurn?.cancel()
            leaveAudio()
        }
        .sheet(item: $sheet, onDismiss: applyFocusAfterDismiss) { presentation in
            if let catalogue {
                NavigationStack {
                    Group {
                        switch presentation {
                        case .places: places(catalogue)
                        case .card(let place): card(place, catalogue: catalogue)
                        case .cluster(let places): nearbyPlaces(places, catalogue: catalogue)
                        case .walk:
                            if let walk {
                                NesvizhWalkPlanner(walk: walk) {
                                    planAfterDismiss = $0
                                    sheet = nil
                                }
                            }
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Готово") { sheet = nil }
                                .accessibilityIdentifier("nesvizh.sheet.done")
                        }
                    }
                }
                .presentationDetents(showsCardPreview ? [.medium, .large] : [.large], selection: Binding(
                    get: { showsCardPreview ? cardDetent : .large },
                    set: { if showsCardPreview { cardDetent = $0 } }
                ))
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var header: some View {
        HStack {
            Button {
                leaveAudio()
                returnToDestinations()
            } label: {
                Label("Несвиж", systemImage: "chevron.left")
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .frame(minHeight: 48)
            }
            .accessibilityLabel("К выбору города")
            .accessibilityIdentifier("destinations.back")
            Spacer()
            if NesvizhMap.usesAtmosphere { atmosphereMenu }
            Menu {
                if let session {
                    Button("Ближе", systemImage: "plus.magnifyingglass") { self.session?.changeZoom(by: 0.72) }
                        .accessibilityIdentifier("nesvizh.walk.zoom-in")
                    Button("Дальше", systemImage: "minus.magnifyingglass") { self.session?.changeZoom(by: 1 / 0.72) }
                        .accessibilityIdentifier("nesvizh.walk.zoom-out")
                    if session.step.role == .church || session.isLast {
                        let bridges = walk?.bridges.filter { session.plan.wayIDs.contains($0.id) } ?? []
                        ForEach(bridges) { bridge in
                            Button(bridge.title, systemImage: "viewfinder") { self.session?.focus(on: bridge) }
                                .accessibilityIdentifier("nesvizh.walk.bridge.\(bridge.id)")
                        }
                    }
                } else {
                    browseCameraOptions
                }
            } label: {
                Group {
                    if dynamicType.isAccessibilitySize {
                        Label("Ракурс", systemImage: "viewfinder").labelStyle(.iconOnly)
                    } else {
                        Label("Ракурс", systemImage: "viewfinder")
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(map == nil)
            .accessibilityValue(session.map { "Масштаб \(Int((100 / $0.zoom).rounded())) процентов" }
                ?? (focus.detail == nil && adjustableCamera(for: focus) == nil ? "\(angle)°" : focus.title))
            .accessibilityIdentifier("nesvizh.camera")
        }
        .padding(.horizontal, 18)
    }

    @ViewBuilder private var browseCameraOptions: some View {
        if quarterReview != nil {
            ForEach(NesvizhQuarterCamera.allCases, id: \.self) { shot in
                Button(shot.rawValue) {
                    reviewTurn?.cancel()
                    quarterReview = shot
                    reviewSweep = 0
                }
                .accessibilityIdentifier("nesvizh.quarter.review.\(shot.rawValue)")
            }
            Button("Поворот на 180°") {
                reviewTurn?.cancel()
                quarterReview = .front
                reviewSweep = 0
                reviewTurn = Task { await animateReviewTurn() }
            }
            .accessibilityIdentifier("nesvizh.quarter.review.sweep")
        } else {
            standardCameraOptions
        }
    }

    @ViewBuilder private var standardCameraOptions: some View {
        Button("0° · Юг") { setAngle(0) }.accessibilityIdentifier("nesvizh.angle.0")
        Button("90° · Восток") { setAngle(90) }.accessibilityIdentifier("nesvizh.angle.90")
        Button("180° · Север") { setAngle(180) }.accessibilityIdentifier("nesvizh.angle.180")
        Button("270° · Запад") { setAngle(270) }.accessibilityIdentifier("nesvizh.angle.270")
        if map?.cityFraming != nil {
            let alternate: Focus = map?.baseFraming != nil ? .cityOverview : .wideOverview
            Button(alternate.title, systemImage: "map") { changeFocus(alternate) }
                .accessibilityIdentifier("nesvizh.focus.wide-overview")
        }
        #if VIEZA_NESVIZH_QUARTER
        Button(Focus.townHallQuarter.title, systemImage: "building.2") { changeFocus(.townHallQuarter) }
            .accessibilityIdentifier("nesvizh.focus.town-hall-quarter")
        #endif
        #if VIEZA_NESVIZH_HORIZON
        Section("Детали") {
            Button(Focus.courtyard.title, systemImage: "building.columns") { changeFocus(.courtyard) }
                .accessibilityIdentifier("nesvizh.focus.courtyard")
            Button(Focus.arcade.title, systemImage: "storefront") { changeFocus(.arcade) }
                .accessibilityIdentifier("nesvizh.focus.arcade")
        }
        #endif
        if let map, let catalogue, !map.viewpoints.isEmpty {
            Button(Focus.squareContext.title, systemImage: "map") { changeFocus(.squareContext) }
                .accessibilityIdentifier("nesvizh.focus.square-context")
            Menu("Парк", systemImage: "tree") {
                Button(Focus.palacePark.title) { changeFocus(.palacePark) }
                    .accessibilityIdentifier("nesvizh.focus.palace-park")
                if let paths = map.parkPaths {
                    Button(Focus.parkPaths(paths).title) { changeFocus(.parkPaths(paths)) }
                        .accessibilityIdentifier("nesvizh.focus.park-paths")
                }
            }
            .accessibilityIdentifier("nesvizh.park-views")
            Menu("Памятники", systemImage: "building.columns") {
                ForEach(map.viewpoints, id: \.id) { viewpoint in
                    if let place = catalogue.pois.first(where: { $0.id == viewpoint.id }) {
                        Button(place.displayName) { changeFocus(.place(place)) }
                            .accessibilityIdentifier("nesvizh.focus.\(place.id)")
                    }
                }
            }
            .accessibilityIdentifier("nesvizh.monuments")
        }
        Section("Масштаб") {
            Button("Ратуша крупно", systemImage: "clock") { changeFocus(.townHall) }
                .accessibilityIdentifier("nesvizh.focus.town-hall")
            if focus.detail == nil {
                Button("Ближе", systemImage: "plus.magnifyingglass") { zoom = zoomLimit(zoom * 0.72) }
                Button("Дальше", systemImage: "minus.magnifyingglass") { zoom = zoomLimit(zoom / 0.72) }
            }
        }
    }

    private var atmosphereMenu: some View {
        Menu {
            ForEach(NesvizhTimeOfDay.allCases) { phase in
                Button(phase.title, systemImage: phase == timeOfDay ? "checkmark" : phase.symbol) {
                    timeOfDay = phase
                }
                .accessibilityIdentifier("nesvizh.time.\(phase.rawValue)")
            }
            Section {
                Button(soundEnabled ? "Выключить звуки" : "Включить звуки",
                       systemImage: soundEnabled ? "speaker.slash" : "speaker.wave.2") {
                    soundEnabled.toggle()
                }
                .disabled(audio == nil)
                .accessibilityIdentifier("nesvizh.sound")
            }
        } label: {
            Label(timeOfDay.title, systemImage: timeOfDay.symbol)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .disabled(map == nil)
        .accessibilityLabel("Время суток")
        .accessibilityValue(timeOfDay.title)
        .accessibilityIdentifier("nesvizh.atmosphere")
    }

    @ViewBuilder private var mapContent: some View {
        if let map, let catalogue {
            GeometryReader { viewport in
                let mapSize = CGSize(width: viewport.size.width,
                                     height: viewport.size.height * (showsCardPreview ? 0.57 : 1))
                let region = switch focus {
                case .overview, .wideOverview, .cityOverview, .courtyard, .arcade, .parkPaths: map.overview
                case .townHall, .townHallQuarter: map.townHall
                case .palace: map.palace
                case .squareContext: map.townHall
                case .palacePark: map.palacePark
                case .place(let place): map.region(for: place)
                }
                let selected: String? = switch focus {
                case .overview, .wideOverview, .cityOverview, .courtyard, .arcade, .squareContext, .townHallQuarter, .palacePark, .parkPaths: nil
                case .townHall: NesvizhLandmark.townHall.id
                case .palace: NesvizhLandmark.palace.id
                case .place(let place): place.id
                }
                let detail = focus.detail
                let viewpoint = viewpoint(for: focus)
                let preset = adjustableCamera(for: focus)
                let scale = zoomLimit(zoom / pinch)
                let overviewOrbit = switch focus {
                case .overview:
                    map.baseFraming?.orbit(in: mapSize, azimuth: azimuth + drag, scale: scale)
                        ?? map.cityFraming?.orbit(in: mapSize, azimuth: azimuth + drag, scale: scale)
                case .cityOverview:
                    map.cityFraming?.orbit(in: mapSize, azimuth: azimuth + drag, scale: scale)
                case .townHallQuarter:
                    NesvizhQuarterCamera.front.orbit(at: azimuth + drag).scaled(scale)
                default: Optional<NesvizhOrbit>.none
                }
                let baseOrbit = quarterReview?.orbit(sweptBy: reviewSweep)
                    ?? session?.orbit(in: viewport.size, magnification: pinch, translation: walkDrag)
                    ?? detail ?? preset?.scaled(scale) ?? overviewOrbit
                    ?? NesvizhOrbit(target: region.target, distance: region.distance(in: mapSize) * scale,
                                    azimuth: azimuth + drag)
                let selectedPlace: Bool = if case .place = focus { true } else { false }
                let nativeNavigation = MapInteraction.allowsFreePan && session == nil && quarterReview == nil
                let usesSelectedAzimuth = nativeNavigation && selectedPlace && preset != nil
                let orbit = NesvizhOrbit(target: nativeNavigation ? mapPanTarget ?? baseOrbit.target : baseOrbit.target,
                    distance: baseOrbit.distance, azimuth: usesSelectedAzimuth ? azimuth : baseOrbit.azimuth,
                    pitch: baseOrbit.pitch, horizontalFOV: baseOrbit.horizontalFOV)
                let sceneValue = quarterReview.map { "\($0.rawValue) \(Int((reviewSweep * 180 / .pi).rounded()))°" }
                    ?? session.map { $0.showsOverview ? "Весь путь" : $0.step.title }
                    ?? (detail == nil ? "Масштаб \(Int((100 / scale).rounded())) процентов" : focus.title)
                let overviewShowsHorizon: Bool = switch focus {
                case .overview, .wideOverview, .cityOverview: true
                default: false
                }
                let allowsTranslation = nativeNavigation && detail == nil && sheet == nil
                let allowsRotation = allowsTranslation && (preset == nil || selectedPlace)
                NesvizhRenderedMap(orbit: orbit, map: map,
                                   visible: quarterReview == nil && session == nil && detail == nil
                                   ? mapPlaces(in: catalogue, selected: selected) : [],
                                   selected: session == nil ? selected : nil,
                                   selectedAnchor: session == nil ? viewpoint?.targetUSD : nil,
                                   sceneValue: sceneValue, phase: timeOfDay, audio: audio, walk: session,
                                   active: scenePhase == .active,
                                   animatesWater: scenePhase == .active && !reduceMotion,
                                   showsHorizon: overviewShowsHorizon && session == nil && quarterReview == nil,
                                   tonesDistance: SceneAtmosphere.isEnabled
                                   || (session == nil && overviewOrbit != nil && map.baseFraming == nil),
                                   rotate: allowsRotation ? { delta in
                    azimuth = (azimuth + Float(delta) * 0.009).truncatingRemainder(dividingBy: 2 * .pi)
                } : nil, translate: allowsTranslation ? { delta in
                    translateMap(by: delta, from: orbit.target)
                } : nil, zoom: allowsTranslation ? { scale in
                    zoom = zoomLimit(zoom / scale)
                } : nil) { places in
                    if let place = places.first {
                        sheet = places.count == 1 ? .card(place) : .cluster(places)
                    }
                }
                .frame(height: mapSize.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .updating($drag) { value, drag, _ in
                            if !nativeNavigation && session == nil { drag = Float(value.translation.width) * 0.009 }
                        }
                        .updating($walkDrag) { value, translation, _ in
                            if session != nil { translation = value.translation }
                        }
                        .onEnded { value in
                            if session != nil {
                                session?.moveMap(by: value.translation, in: viewport.size)
                            } else if !nativeNavigation {
                                azimuth = (azimuth + Float(value.translation.width) * 0.009)
                                    .truncatingRemainder(dividingBy: 2 * .pi)
                            }
                        },
                    including: session != nil || (!nativeNavigation && detail == nil && preset == nil) ? .all : .none
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($pinch) { value, pinch, _ in
                            if !nativeNavigation { pinch = Float(value.magnification) }
                        }
                        .onEnded { value in
                            let scale = 1 / Float(value.magnification)
                            if session != nil {
                                session?.changeZoom(by: scale)
                            } else if !nativeNavigation {
                                zoom = zoomLimit(zoom * scale)
                            }
                        },
                    including: session != nil || (!nativeNavigation && detail == nil) ? .all : .none
                )
            }
        } else {
            VStack(spacing: 14) {
                if let error {
                    Text("Миниатюра недоступна").font(.headline)
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Button("Повторить") { reload += 1 }.buttonStyle(.bordered)
                } else {
                    Text("Открываем Несвиж…").font(.headline)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            if let session, let catalogue {
                NesvizhWalkPanel(session: session, move: { self.session?.move(to: $0) },
                                 toggleOverview: { self.session?.toggleOverview() },
                                 openPlace: {
                    if let place = catalogue.places.first(where: { $0.id == session.step.placeID }) {
                        sheet = .card(place)
                    }
                }, finish: { self.session = nil })
            } else {
                mapTools
            }
            Text("© OpenStreetMap contributors")
                .font(.caption)
                .padding(.bottom, 5)
        }
    }

    private var mapTools: some View {
        VStack(spacing: 0) {
            if MapInteraction.focusesPlaces, case .place(let place) = focus {
                Label(place.displayName, systemImage: place.symbol)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(place.displayName)
                    .accessibilityIdentifier("nesvizh.focused-place")
            }
            if map != nil, let story = initialFocusedStory {
                Label(story.displayName, systemImage: story.symbol)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(story.displayName)
                    .accessibilityIdentifier("nesvizh.atlas.focus")
            }
            if walk != nil && map != nil {
                Button {
                    sheet = .walk
                } label: {
                    Label("Пешая прогулка", systemImage: "figure.walk")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nesvizh.walk.plan")
                Divider()
            }
            HStack(spacing: 0) {
                Button {
                    azimuth = 0
                    changeFocus(.overview)
                } label: {
                    Label("Обзор", systemImage: "map")
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .contentShape(Rectangle())
                }
                .disabled(map == nil)
                .accessibilityValue(focus.title)
                .accessibilityIdentifier("nesvizh.overview")
                Divider().frame(height: 22)
                if NesvizhMap.usesAtmosphere, let catalogue {
                    layerMenu(catalogue)
                    Divider().frame(height: 22)
                }
                Button {
                    placeSearch = ""
                    sheet = .places
                } label: {
                    Label("Места", systemImage: "mappin.and.ellipse")
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .contentShape(Rectangle())
                }
                .disabled(catalogue == nil)
                .accessibilityIdentifier("nesvizh.places")
            }
            .font(.headline)
            .buttonStyle(.plain)
        }
    }

    private func layerMenu(_ catalogue: Catalogue) -> some View {
        Menu {
            ForEach(PlaceCategory.nesvizhCategories) { category in
                let count = catalogue.pois.count { $0.category == category }
                if count > 0 {
                    Button {
                        if !layers.insert(category).inserted { layers.remove(category) }
                    } label: {
                        Label("\(category.title) · \(count)", systemImage: layers.contains(category) ? "checkmark" : category.symbol)
                    }
                    .accessibilityAddTraits(layers.contains(category) ? .isSelected : [])
                    .accessibilityIdentifier("nesvizh.layer.\(category.rawValue)")
                }
            }
        } label: {
            Label("Слои", systemImage: "square.3.layers.3d")
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
        }
        .accessibilityValue(layers.count.formatted())
        .accessibilityIdentifier("nesvizh.layers")
    }

    private func mapPlaces(in catalogue: Catalogue, selected: String?) -> [Place] {
        if let selected { return catalogue.places.filter { $0.id == selected } }
        let original = NesvizhLandmark.allCases.compactMap { landmark in
            catalogue.stories.first { $0.id == landmark.id }
        }
        let monuments = Set(map?.viewpoints.map(\.id) ?? [])
        return original + catalogue.pois.filter { monuments.contains($0.id) || $0.category.map(layers.contains) == true }
    }

    @ViewBuilder
    private func places(_ catalogue: Catalogue) -> some View {
        if NesvizhMap.usesAtmosphere {
            List {
                let stories = catalogue.stories.filter(matchesSearch)
                if !stories.isEmpty {
                    Section("Истории") { ForEach(stories) { placeRow($0, catalogue: catalogue) } }
                }
                ForEach(PlaceCategory.nesvizhCategories) { category in
                    let rows = catalogue.pois.filter { $0.category == category && matchesSearch($0) }
                    if !rows.isEmpty {
                        Section(category.title) { ForEach(rows) { placeRow($0, catalogue: catalogue) } }
                    }
                }
                if !catalogue.places.contains(where: matchesSearch) {
                    ContentUnavailableView.search(text: placeSearch)
                }
            }
            .searchable(text: $placeSearch, prompt: "Название места")
            .navigationTitle("Места")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            legacyPlaces(catalogue)
        }
    }

    private func legacyPlaces(_ catalogue: Catalogue) -> some View {
        List {
            Section("Истории") {
                ForEach(catalogue.stories) { place in
                    NavigationLink(place.displayName) { card(place, catalogue: catalogue) }
                        .accessibilityIdentifier("place.\(place.id)")
                }
            }
            Section("Места из редакционного каталога") {
                ForEach(catalogue.pois) { place in
                    NavigationLink {
                        card(place, catalogue: catalogue)
                    } label: {
                        Label(place.displayName, systemImage: place.symbol)
                    }
                    .accessibilityIdentifier("place.\(place.id)")
                }
            }
        }
        .navigationTitle("Места")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func matchesSearch(_ place: Place) -> Bool {
        let query = placeSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || place.displayName.localizedStandardContains(query)
            || place.searchAliases?.contains { $0.localizedStandardContains(query) } == true
    }

    private func nearbyPlaces(_ places: [Place], catalogue: Catalogue) -> some View {
        List(places) { placeRow($0, catalogue: catalogue) }
            .navigationTitle("Места рядом")
            .navigationBarTitleDisplayMode(.inline)
    }

    private func placeRow(_ place: Place, catalogue: Catalogue) -> some View {
        NavigationLink {
            card(place, catalogue: catalogue)
        } label: {
            if ["Парковка", "Туалет", "Магазин"].contains(place.displayName) {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(place.displayName)
                        Text("\(place.position.lat, format: .number.precision(.fractionLength(5)))° с. ш. · \(place.position.lon, format: .number.precision(.fractionLength(5)))° в. д.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: place.symbol)
                }
            } else {
                Label(place.displayName, systemImage: place.symbol)
            }
        }
        .accessibilityIdentifier("place.\(place.id)")
    }

    private func card(_ place: Place, catalogue: Catalogue) -> some View {
        PlaceCard(place: place, catalogue: catalogue,
                  showPalace: session == nil && place.id == NesvizhLandmark.townHall.id && map != nil ? requestPalace : nil,
                  inlineHistory: true,
                  showInMiniature: session == nil && NesvizhMap.usesAtmosphere && map != nil
                    ? { requestFocus(.place(place)) } : nil,
                  planNesvizhWalk: session == nil && map != nil && place.id == walk?.mainPlan.steps.first?.placeID
                    ? { sheet = .walk } : nil,
                  walkStop: session?.step.placeID == place.id ? session?.step : nil)
            .onAppear {
                if MapInteraction.focusesPlaces && session == nil && map != nil {
                    cardDetent = .medium
                    previewCardID = place.id
                    if case .place(let current) = focus, current.id == place.id { return }
                    changeFocus(.place(place))
                }
            }
            .onDisappear {
                if previewCardID == place.id { previewCardID = nil }
            }
    }

    private func requestPalace() { requestFocus(.palace) }

    private func requestFocus(_ focus: Focus) {
        focusAfterDismiss = focus
        sheet = nil
    }

    private func applyFocusAfterDismiss() {
        previewCardID = nil
        if let plan = planAfterDismiss, let map {
            planAfterDismiss = nil
            focusAfterDismiss = nil
            session = NesvizhWalkSession(plan: plan, origin: map.anchors.origin, bridges: walk?.bridges ?? [])
        }
        guard let next = focusAfterDismiss else { return }
        focusAfterDismiss = nil
        changeFocus(next)
    }

    private func changeFocus(_ focus: Focus) {
        let animate = !reduceMotion && focus.detail == nil && self.focus.detail == nil
            && adjustableCamera(for: focus) == nil && adjustableCamera(for: self.focus) == nil
        withAnimation(animate ? .easeInOut(duration: 0.8) : nil) {
            zoom = 1
            mapPanTarget = nil
            if case .townHallQuarter = focus { azimuth = NesvizhQuarterCamera.front.orbit.azimuth }
            if MapInteraction.focusesPlaces, case .place = focus, let camera = adjustableCamera(for: focus) {
                azimuth = camera.azimuth
            }
            self.focus = focus
        }
    }

    private func translateMap(by delta: SIMD2<Float>, from target: SIMD3<Float>) {
        guard let footprint = map?.baseFraming?.footprint else { return }
        let point = mapPanTarget ?? target
        let start = SIMD2(point.x, point.z)
        let movement = footprint.moving(from: start, toward: start + delta)
        if movement != start { mapPanTarget = SIMD3(movement.x, point.y, movement.y) }
    }

    private func viewpoint(for focus: Focus) -> NesvizhFocuses.Viewpoint? {
        guard case .place(let place) = focus else { return nil }
        return map?.viewpoints.first { $0.id == place.id }
    }

    private func zoomLimit(_ scale: Float) -> Float {
        adjustableCamera(for: focus) == nil ? min(max(scale, 0.20), 2.4) : min(max(scale, 0.70), 1.7)
    }

    private func animateReviewTurn() async {
        let start = ProcessInfo.processInfo.systemUptime
        while !Task.isCancelled {
            let progress = min(1, (ProcessInfo.processInfo.systemUptime - start) / 3)
            reviewSweep = Float(progress) * .pi
            guard progress < 1 else { return }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func adjustableCamera(for focus: Focus) -> NesvizhOrbit? {
        if case .squareContext = focus { return .squareContext }
        return viewpoint(for: focus)?.orbit(scale: 1)
    }

    private func setAngle(_ degrees: Float) {
        azimuth = degrees * .pi / 180
        if focus.detail != nil || adjustableCamera(for: focus) != nil { changeFocus(.overview) }
    }

    private var initialFocusedStory: Place? {
        switch (initialLandmark, focus) {
        case (.palace?, .palace), (.townHall?, .townHall):
            return catalogue?.stories.first { $0.id == initialLandmark?.id }
        default:
            return nil
        }
    }

    private func syncAudio(reason: String) {
        audio?.sync(active: map != nil && sheet == nil && scenePhase == .active, enabled: soundEnabled,
                    phase: timeOfDay, reason: reason)
    }

    private func leaveAudio() {
        audio?.sync(active: false, enabled: soundEnabled, phase: timeOfDay, reason: "map-exit")
    }

    private func load() async {
        error = nil
        do {
            let data = try PackageReader.checkedSceneBytes(name: NesvizhMap.catalogueName, extension: "json")
            let catalogue = try PackageReader.decode(data)
            guard catalogue.packageId == "by.nesvizh", NesvizhLandmark.allCases.allSatisfy({ landmark in
                catalogue.stories.contains { $0.id == landmark.id }
            }) else { throw ContentFailure(code: "NESVIZH_CATALOGUE") }
            self.catalogue = catalogue
            #if VIEZA_NESVIZH_WALK
            if NesvizhMap.usesBase {
                walk = try NesvizhWalk.load(in: catalogue, sceneResource: NesvizhMap.resourceName)
            } else {
                walk = try? NesvizhWalk.load(in: catalogue, sceneResource: NesvizhMap.resourceName)
            }
            #endif
            let anchors = try NesvizhAnchors.load()
            let baseFraming = NesvizhMap.usesBase
                ? try NesvizhBaseFraming.load(sceneResource: NesvizhMap.resourceName, anchors: anchors)
                : nil
            let url = try await PackageReader.blenderURL(name: NesvizhMap.resourceName, forceBadHash: false)
            let model = try await Entity(contentsOf: url)
            let gate: Entity?
            if MapInteraction.focusesPlaces {
                let gateURL = try await PackageReader.blenderURL(name: "Nesvizh-gate-39", forceBadHash: false)
                gate = try await Entity(contentsOf: gateURL)
            } else {
                gate = nil
            }
            #if VIEZA_SCENE_REFINEMENT
            let landscapeURL = try await PackageReader.blenderURL(name: "Nesvizh-landscape-40", forceBadHash: false)
            let landscape: Entity? = try await Entity(contentsOf: landscapeURL)
            let water = try? await NesvizhMap.installRefinedWater(in: model)
            #else
            let landscape: Entity? = nil
            let water: RefinedWaterAssets? = nil
            #endif
            #if VIEZA_NESVIZH_QUARTER
            #if VIEZA_NESVIZH_QUARTER_PARKING
            let yardsResource = "NesvizhYardsParking"
            #else
            let yardsResource = "NesvizhYards"
            #endif
            let yardsURL = try await PackageReader.blenderURL(name: yardsResource, forceBadHash: false)
            let yards = try await Entity(contentsOf: yardsURL)
            model.addChild(yards)
            #endif
            #if VIEZA_NESVIZH_CONTEXT
            let horizon = try await NesvizhHorizonLayer.load()
            #else
            let horizon: NesvizhHorizonLayer? = nil
            #endif
            var lighting: Entity?
            if NesvizhMap.usesAtmosphere {
                let lightURL = try await PackageReader.blenderURL(name: NesvizhMap.lightResourceName, forceBadHash: false)
                let local = try await Entity(contentsOf: lightURL)
                if SceneAtmosphere.isEnabled {
                    let causewayURL = try await PackageReader.blenderURL(name: "Nesvizh-causeway-lights-41", forceBadHash: false)
                    local.addChild(try await Entity(contentsOf: causewayURL))
                }
                local.isEnabled = false
                lighting = local
            }
            try Task.checkCancellation()
            let viewpoints = NesvizhMap.usesLandmarks ? try NesvizhFocuses.load(in: catalogue).places : []
            let parkPaths = NesvizhMap.usesLandmarks ? try NesvizhFocuses.loadParkCamera() : nil
            let loadedMap = try NesvizhMap(model: model, anchors: anchors, localLights: lighting,
                                           viewpoints: viewpoints, parkPaths: parkPaths, walk: walk, baseFraming: baseFraming,
                                           horizon: horizon, gateLayer: gate, landscapeLayer: landscape, water: water)
            if initialLandmark == .palace {
                focus = .palace
                zoom = 0.72
            }
            if initialLandmark == .townHall { focus = .townHall }
            map = loadedMap
            if NesvizhMap.usesAtmosphere {
                audio = try? NesvizhAudio(anchors: anchors)
                syncAudio(reason: "map-entry")
            }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
