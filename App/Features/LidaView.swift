#if VIEZA_LIDA
import SwiftUI
import simd

struct LidaView: View {
    let returnToDestinations: () -> Void
    var initialLandmark: LidaLandmark?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scene: LidaScene?
    @State private var loadError = false
    @State private var retry = 0
    @State private var orbit = LidaScene.fallbackOverview
    @State private var overviewBeforeFocus: NesvizhOrbit?
    #if VIEZA_LIDA_CHURCH_SQUARE
    @State private var phaseBeforeFocus: LidaPhase?
    #endif
    @State private var selected: LidaLandmark?
    @State private var showsPlaces = false
    #if VIEZA_LIDA_CONNECTIONS
    @State private var orbitBeforeConnections: NesvizhOrbit?
    @State private var connectionsOverview: NesvizhOrbit?
    @State private var selectedConnection: LidaConnections.Spot?
    #endif
    #if VIEZA_LIDA_COURTYARD
    private struct CourtyardSession {
        let previousOrbit: NesvizhOrbit
        let previousPhase: LidaPhase
        var viewpoint: LidaCourtyard.Viewpoint
    }

    @State private var courtyardSession: CourtyardSession?
    #endif
    #if VIEZA_LIDA_QUARTER
    @State private var overviewBeforeQuarter: NesvizhOrbit?
    @State private var orbitBeforePlace: NesvizhOrbit?
    @State private var selectedQuarterPlace: LidaQuarterPlace?
    #endif
    #if VIEZA_LIDA_LIGHT
    @State private var phase: LidaPhase = .day
    @State private var orbitBeforeShore: NesvizhOrbit?
    #endif
    #if VIEZA_LIDA_WEST
    @ScaledMetric(relativeTo: .caption2) private var gateLabelWidth = 111.0
    @ScaledMetric(relativeTo: .caption2) private var gateLabelHeight = 23.0
    #endif

    var body: some View {
        ZStack {
            Color(red: 0.59, green: 0.64, blue: 0.655).ignoresSafeArea()
            GeometryReader { viewport in
                if let scene {
                    #if VIEZA_LIDA_CONNECTIONS
                    LidaMapSurface(scene: scene, phase: phase, showsShore: isAtShore,
                                   showsConnections: showsConnections && !isAtShore && !isShowingCourtyard,
                                   connectionLeg: selectedConnection.map { $0.id == .parking ? 0 : 1 },
                                   grillFocus: !isShowingCourtyard && (selectedConnection?.id == .grill
                                       || selectedQuarterPlace?.id == "grill1323"),
                                   showsCourtyard: isShowingCourtyard,
                                   orbit: orbit, viewport: viewport.size, value: mapValue,
                                   animatesWater: scenePhase == .active && !reduceMotion, isActive: scenePhase == .active,
                                   move: moveMap)
                    #elseif VIEZA_LIDA_LIGHT
                    LidaMapSurface(scene: scene, phase: phase, showsShore: orbitBeforeShore != nil,
                                   orbit: orbit, viewport: viewport.size, value: mapValue,
                                   animatesWater: scenePhase == .active && !reduceMotion, isActive: scenePhase == .active,
                                   move: moveMap)
                    #else
                    LidaMapSurface(scene: scene, orbit: orbit, viewport: viewport.size, value: mapValue,
                                   animatesWater: scenePhase == .active && !reduceMotion, isActive: scenePhase == .active,
                                   move: moveMap)
                    #endif
                    let markers = visibleMarkers(in: viewport.size)
                    #if VIEZA_LIDA_WEST
                    if let label = westGateLabel(in: viewport.size, markers: markers.map { ($0.center, $0.anchor) }) {
                        westGateAnnotation(label)
                    }
                    #endif
                    landmarkLeaders(markers)
                    LidaMarkerLayout {
                        ForEach(markers, id: \.landmark) { marker in
                            pin(marker.landmark)
                                .layoutValue(key: LidaMarkerCenter.self, value: marker.center)
                        }
                    }
                    #if VIEZA_LIDA_QUARTER
                    quarterPins(in: viewport.size, landmarks: markers.map { ($0.center, $0.anchor) })
                    #endif
                    #if VIEZA_LIDA_CONNECTIONS
                    if showsConnections, !isShowingCourtyard, selectedConnection == nil, !isAtShore,
                       let connections = scene.connections {
                        LidaConnectionPins(connections: connections, orbit: orbit, size: viewport.size,
                                           castle: scene.castleBounds, facades: scene.quarter?.facadeBounds ?? [],
                                           select: selectConnection)
                    }
                    #endif
                } else {
                    loadStatus
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .foregroundStyle(spruce)
        .sheet(isPresented: $showsPlaces) { places }
        .task(id: retry) {
            do {
                let loaded = try await LidaScene.load()
                orbit = loaded.overview
                #if VIEZA_LIDA_CITY_BLOCKS
                if ProcessInfo.processInfo.arguments.contains("--lida-blocks-courtyard"),
                   let courtyard = try? LidaScene.qaCourtyardCamera() {
                    orbit = courtyard
                }
                #endif
                scene = loaded
                if let initialLandmark { select(initialLandmark) }
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { loadError = true }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: returnToDestinations) {
                Label("Лида", systemImage: "chevron.left")
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(ivory, in: Capsule())
            }
            .accessibilityLabel("К выбору города")
            .accessibilityIdentifier("destinations.back")
            Spacer()
            if scene != nil {
                #if VIEZA_LIDA_LIGHT
                phaseMenu
                #endif
                if !isShowingCourtyard {
                    if !isAtShore { viewMenu }
                    #if VIEZA_LIDA_NIGHT
                    if isAtShore { shoreViews } else { placesButton }
                    #else
                    placesButton.disabled(isAtShore)
                    #endif
                }
                #if VIEZA_LIDA_COURTYARD
                if isShowingCourtyard { courtyardViews }
                #endif
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
    }

    private var placesButton: some View {
        Button { showsPlaces = true } label: {
            Label("Места", systemImage: "list.bullet")
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(ivory, in: Capsule())
        }
        .accessibilityIdentifier("lida.places")
    }

    #if VIEZA_LIDA_NIGHT
    private var shoreViews: some View {
        Menu {
            if let original = scene?.shore {
                Button("Основной берег") { orbit = original }
                    .accessibilityIdentifier("lida.shore.original")
            }
            Button("Восточный берег") { orbit = LidaScene.easternShore }
                .accessibilityIdentifier("lida.shore.east")
        } label: {
            Label("Ракурс", systemImage: "viewfinder")
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(ivory, in: Capsule())
        }
        .accessibilityLabel("Ракурс у озера")
        .accessibilityIdentifier("lida.shore.views")
    }
    #endif

    private var isAtShore: Bool {
        #if VIEZA_LIDA_LIGHT
        orbitBeforeShore != nil
        #else
        false
        #endif
    }

    private var isShowingCourtyard: Bool {
        #if VIEZA_LIDA_COURTYARD
        courtyardSession != nil
        #else
        false
        #endif
    }

    private var courtyardMapTitle: String? {
        #if VIEZA_LIDA_COURTYARD
        courtyardSession.map { "Двор замка, \($0.viewpoint.title)" }
        #else
        nil
        #endif
    }

    private var courtyardAction: (() -> Void)? {
        #if VIEZA_LIDA_COURTYARD
        scene?.courtyard == nil ? nil : openCourtyard
        #else
        nil
        #endif
    }

    #if VIEZA_LIDA_COURTYARD
    private var courtyardViewpoints: [LidaCourtyard.Viewpoint] {
        let viewpoints = scene?.courtyard?.viewpoints ?? []
        #if VIEZA_LIDA_CASTLE_REVISION
        if scene?.castleRevision != nil && ProcessInfo.processInfo.arguments.contains("--lida-gallery-camera") {
            return viewpoints + [.gallery]
        }
        #endif
        return viewpoints
    }

    private var courtyardViews: some View {
        Menu {
            ForEach(courtyardViewpoints) { viewpoint in
                Button(viewpoint.title, systemImage: courtyardSession?.viewpoint == viewpoint ? "checkmark" : "viewfinder") {
                    selectCourtyardView(viewpoint)
                }
                .accessibilityIdentifier("lida.courtyard.view.\(viewpoint.rawValue)")
            }
        } label: {
            Label("Ракурс двора", systemImage: "viewfinder")
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(ivory, in: Capsule())
        }
        .accessibilityIdentifier("lida.courtyard.views")
    }

    private func courtyardFooter(_ session: CourtyardSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Двор Лидского замка")
                .font(.system(.headline, design: .serif))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("lida.courtyard.title")
            Text(session.viewpoint.title)
                .font(.subheadline)
                .accessibilityIdentifier("lida.courtyard.viewpoint")
            Button(selectedConnection?.id == .gate ? "К западным воротам" : "К карточке замка",
                   systemImage: "arrow.uturn.backward", action: closeCourtyard)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .accessibilityIdentifier("lida.courtyard.back")
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ivory, in: .rect(cornerRadius: 18))
    }

    private func openCourtyard() {
        guard let courtyard = scene?.courtyard, courtyardSession == nil else { return }
        courtyardSession = CourtyardSession(previousOrbit: orbit, previousPhase: phase, viewpoint: .reverse)
        orbit = courtyard.reverse
    }

    private func selectCourtyardView(_ viewpoint: LidaCourtyard.Viewpoint) {
        let pose: NesvizhOrbit?
        #if VIEZA_LIDA_CASTLE_REVISION
        if viewpoint == .gallery {
            pose = scene?.castleRevision?.gallery
        } else {
            pose = scene?.courtyard?.camera(viewpoint)
        }
        #else
        pose = scene?.courtyard?.camera(viewpoint)
        #endif
        guard let pose else { return }
        courtyardSession?.viewpoint = viewpoint
        orbit = pose
    }

    private func closeCourtyard() {
        guard let session = courtyardSession else { return }
        orbit = session.previousOrbit
        phase = session.previousPhase
        courtyardSession = nil
    }
    #endif

    private var hasFocus: Bool {
        #if VIEZA_LIDA_CONNECTIONS
        selected != nil || selectedQuarterPlace != nil || selectedConnection != nil
        #elseif VIEZA_LIDA_QUARTER
        selected != nil || selectedQuarterPlace != nil
        #else
        selected != nil
        #endif
    }

    #if VIEZA_LIDA_LIGHT
    private var phaseMenu: some View {
        Menu {
            ForEach(LidaPhase.allCases) { item in
                Button(item.title, systemImage: phase == item ? "checkmark" : item.symbol) { phase = item }
                    .accessibilityIdentifier("lida.phase.\(item.rawValue)")
            }
        } label: {
            Image(systemName: phase.symbol)
                .frame(width: 46, height: 46)
                .background(ivory, in: Circle())
        }
        .accessibilityLabel("Время суток")
        .accessibilityValue(phase.title)
        .accessibilityIdentifier("lida.phase")
    }

    private func toggleShore() {
        if let previous = orbitBeforeShore {
            orbit = previous
            orbitBeforeShore = nil
        } else if let shore = scene?.shore {
            orbitBeforeShore = orbit
            orbit = shore
        }
    }
    #endif

    private var viewMenu: some View {
        Menu {
            if !hasFocus {
                Button("Со стороны озера") { turn(degrees: 0) }
                    .accessibilityIdentifier("lida.view.0")
                Button("С востока") { turn(degrees: 90) }
                    .accessibilityIdentifier("lida.view.90")
                Button("Со стороны сквера") { turn(degrees: 180) }
                    .accessibilityIdentifier("lida.view.180")
                Button("Со стороны ворот") { turn(degrees: 270) }
                    .accessibilityIdentifier("lida.view.270")
                #if VIEZA_LIDA_CASTLE_STREET
                if overviewBeforeQuarter != nil && ProcessInfo.processInfo.arguments.contains("--lida-street-qa-cameras") {
                    Button("191°") { turn(degrees: 191) }
                        .accessibilityIdentifier("lida.quarter.qa.191")
                    Button("254°") { turn(degrees: 254) }
                        .accessibilityIdentifier("lida.quarter.qa.254")
                }
                #endif
                Divider()
            }
            #if VIEZA_LIDA_QUARTER
            if scene?.quarter != nil {
                Button("Квартал у замка", systemImage: "building.2.crop.circle", action: openQuarter)
                    .accessibilityIdentifier("lida.view.quarter")
            }
            #endif
            #if VIEZA_LIDA_CONNECTIONS
            if !showsConnections, scene?.connections != nil {
                Button("Связь с западными воротами", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                       action: openConnections)
                    .accessibilityIdentifier("lida.connections.view")
            }
            #endif
            Button("Ближе", systemImage: "plus.magnifyingglass") { adjustZoom(by: 1.32) }
                .accessibilityIdentifier("lida.zoom.in")
            Button("Дальше", systemImage: "minus.magnifyingglass") { adjustZoom(by: 1 / 1.32) }
                .accessibilityIdentifier("lida.zoom.out")
            Button("Сбросить ракурс", systemImage: "arrow.counterclockwise") { resetView() }
                .accessibilityIdentifier("lida.view.reset")
        } label: {
            Image(systemName: "viewfinder")
                .frame(width: 46, height: 46)
                .background(ivory, in: Circle())
        }
        .accessibilityLabel("Ракурс")
        .accessibilityIdentifier("lida.views")
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if !isShowingCourtyard { browsingFooter }
            #if VIEZA_LIDA_COURTYARD
            if let courtyardSession {
                courtyardFooter(courtyardSession)
            }
            #endif
            Text("© OpenStreetMap contributors")
                .font(.caption2)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(ivory, in: Capsule())
                .accessibilityLabel("Источники карты. OpenStreetMap contributors")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    @ViewBuilder private var browsingFooter: some View {
        #if VIEZA_LIDA_CONNECTIONS
        if showsConnections, !isAtShore, let connections = scene?.connections {
            LidaConnectionControls(connections: connections, selected: selectedConnection,
                                   select: selectConnection,
                                   back: selectedConnection == nil ? closeConnections : closeConnection,
                                   showCourtyard: courtyardAction)
        }
        #endif
        #if VIEZA_LIDA_QUARTER
        if let selectedQuarterPlace {
            LidaQuarterPlaceCard(place: selectedQuarterPlace,
                returnTitle: overviewBeforeQuarter == nil ? "В обзор" : "В квартал", close: closeQuarterPlace)
                .id(selectedQuarterPlace.id)
        } else if overviewBeforeQuarter != nil, !showsConnections, !hasFocus, !isAtShore {
            Button("В обзор", systemImage: "arrow.uturn.backward", action: closeQuarter)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(ivory, in: Capsule())
                .buttonStyle(.plain)
                .accessibilityIdentifier("lida.quarter.back")
        }
        #endif
        if let selected {
            VStack(alignment: .leading, spacing: 9) {
                Text(selected.title)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .accessibilityIdentifier("lida.focus.title")
                    .accessibilityAddTraits(.isHeader)
                Text(selected.subtitle).font(.subheadline)
                #if VIEZA_LIDA_COURTYARD
                if selected == .castle, let courtyardAction {
                    Button(action: courtyardAction) {
                        Label("Показать двор", systemImage: "building.2")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ivory)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(spruce, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lida.courtyard.open.castle")
                }
                #endif
                Button("В обзор", systemImage: "arrow.uturn.backward", action: showOverview)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("lida.overview")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ivory, in: .rect(cornerRadius: 18))
        }
        #if VIEZA_LIDA_LIGHT
        if !hasFocus, !showsConnections, scene?.shore != nil {
            Button(action: toggleShore) {
                Label(isAtShore ? "В обзор" : "К озеру", systemImage: isAtShore ? "arrow.uturn.backward" : "water.waves")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(ivory, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(isAtShore ? "lida.shore.back" : "lida.shore.open")
        }
        #endif
    }

    @ViewBuilder private var loadStatus: some View {
        if loadError {
            VStack(spacing: 12) {
                Text("Миниатюра недоступна").font(.headline)
                Button("Повторить") {
                    loadError = false
                    retry += 1
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
            .background(ivory, in: .rect(cornerRadius: 16))
        } else {
            ProgressView("Открываем Лиду…")
                .padding(16)
                .background(ivory, in: .rect(cornerRadius: 16))
        }
    }

    private var places: some View {
        NavigationStack {
            List {
                #if VIEZA_LIDA_CONNECTIONS
                if let connections = scene?.connections {
                    Section {
                        Button("Связь с западными воротами", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                               action: openConnections)
                            .accessibilityIdentifier("lida.connections.open")
                    } footer: {
                        Text(connections.guidance)
                    }
                }
                #endif
                #if VIEZA_LIDA_QUARTER
                if let quarter = scene?.quarter {
                    LidaQuarterCatalogue(places: quarter.places, openQuarter: openQuarter) { place in
                        selectQuarterPlace(place)
                        showsPlaces = false
                    }
                }
                #endif
                Section("Ориентиры") {
                    ForEach(LidaLandmark.allCases) { landmark in
                        Button {
                            select(landmark)
                            showsPlaces = false
                        } label: {
                            Label(landmark.title, systemImage: landmark.symbol)
                        }
                        .accessibilityIdentifier("lida.place.\(landmark.id)")
                    }
                }
            }
            .navigationTitle("Места Лиды")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { showsPlaces = false }
                }
            }
        }
    }

    private func pin(_ landmark: LidaLandmark) -> some View {
        Button { select(landmark) } label: {
            Image(systemName: landmark.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(ivory)
                .frame(width: 36, height: 36)
                .background(spruce, in: Circle())
                .overlay { Circle().strokeBorder(ivory, lineWidth: 2) }
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(landmark.title)
        .accessibilityIdentifier("lida.marker.\(landmark.id)")
    }

    #if VIEZA_LIDA_WEST
    private func westGateLabel(in size: CGSize, markers: [(center: CGPoint, anchor: CGPoint?)]) -> LidaWestApproach.GateLabel? {
        guard !showsConnections, !isShowingCourtyard else { return nil }
        #if VIEZA_LIDA_QUARTER
        guard overviewBeforeQuarter == nil else { return nil }
        #endif
        guard !hasFocus, !isAtShore, let scene, let west = scene.westApproach else { return nil }
        let projection = simd_inverse(orbit.transform)
        let castle = scene.castleBounds.project(worldToCamera: projection, horizontalFOV: orbit.horizontalFOV, size: size)
        return west.gateLabel(azimuth: orbit.azimuth, worldToCamera: projection, horizontalFOV: orbit.horizontalFOV,
                              size: size, labelSize: CGSize(width: min(gateLabelWidth, size.width * 0.43), height: gateLabelHeight),
                              visibleBounds: CGRect(origin: .zero, size: size).insetBy(dx: 14, dy: 85),
                              castle: castle, markers: markers)
    }

    private func westGateAnnotation(_ label: LidaWestApproach.GateLabel) -> some View {
        ZStack {
            Path { path in
                path.move(to: label.anchor)
                path.addLine(to: label.leaderEnd)
            }
            .stroke(ivory.opacity(0.8), lineWidth: 1)
            .accessibilityHidden(true)
            Text("Западные ворота")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ivory)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: label.frame.width, height: label.frame.height)
                .background(spruce.opacity(0.85), in: Capsule())
                .overlay { Capsule().strokeBorder(ivory.opacity(0.32), lineWidth: 0.75) }
                .accessibilityIdentifier("lida.west.gate.label")
                .position(x: label.frame.midX, y: label.frame.midY)
        }
        .opacity(label.opacity)
        .allowsHitTesting(false)
    }
    #endif

    private typealias LandmarkMarker = (landmark: LidaLandmark, anchor: CGPoint?, center: CGPoint)

    private func landmarkLeaders(_ markers: [LandmarkMarker]) -> some View {
        let standard = Path { path in
            for marker in markers where !hasGroundLeader(marker.landmark) {
                if let anchor = marker.anchor {
                    path.move(to: anchor)
                    path.addLine(to: marker.center)
                }
            }
        }
        let contrast = Path { path in
            for marker in markers where hasGroundLeader(marker.landmark) {
                if let anchor = marker.anchor {
                    path.move(to: anchor)
                    path.addLine(to: marker.center)
                }
            }
        }
        return ZStack {
            standard.stroke(ivory, lineWidth: 2)
            contrast.stroke(spruce, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            contrast.stroke(ivory, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            ForEach(markers.filter { hasGroundLeader($0.landmark) }, id: \.landmark) { marker in
                if let anchor = marker.anchor {
                    Circle()
                        .fill(ivory)
                        .overlay { Circle().strokeBorder(spruce, lineWidth: 1) }
                        .frame(width: 7, height: 7)
                        .position(anchor)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func hasGroundLeader(_ landmark: LidaLandmark) -> Bool {
        #if VIEZA_LIDA_CHURCH_SQUARE
        scene?.churchSquare != nil && landmark != .castle
        #else
        false
        #endif
    }

    private func visibleMarkers(in size: CGSize) -> [LandmarkMarker] {
        guard !hasFocus, !isAtShore, !showsConnections, !isShowingCourtyard, let scene else { return [] }
        let window = CGRect(origin: .zero, size: size)
        let pinBounds = window.insetBy(dx: 26, dy: 64)
        let projection = simd_inverse(orbit.transform)
        let castle = scene.castleBounds.project(worldToCamera: projection,
                                                horizontalFOV: orbit.horizontalFOV, size: size)
        #if VIEZA_LIDA_WEST
        let approach = scene.westApproach?.screenRegions(azimuth: orbit.azimuth, worldToCamera: projection,
                                                        horizontalFOV: orbit.horizontalFOV, size: size) ?? []
        #else
        let approach: [LidaCastleSilhouette] = []
        #endif
        #if VIEZA_LIDA_NIGHT
        let pavement = phase == .day ? [] : (scene.lighting?.lights ?? []).compactMap { fixture -> CGRect? in
            guard fixture.id == "memorial_west" || fixture.id == "memorial_east" else { return nil }
            let target = SIMD3(fixture.target[0], fixture.target[1], fixture.target[2])
            return LidaMarkerPlacement.litPavement(around: target, worldToCamera: projection,
                                                    horizontalFOV: orbit.horizontalFOV, size: size)
        }
        #else
        let pavement: [CGRect] = []
        #endif
        #if VIEZA_LIDA_CHURCH_SQUARE
        let localSites: [(LidaLandmark, LidaCastleSilhouette)] = scene.churchSquare.map { district in
            [(LidaLandmark.church, district.markerBounds.church), (.gediminas, district.markerBounds.gediminas)]
                .map { landmark, bounds in
                    (landmark, bounds.project(worldToCamera: projection, horizontalFOV: orbit.horizontalFOV, size: size))
                }
        } ?? []
        #endif
        let candidates: [(LidaLandmark, CGPoint)] = LidaLandmark.allCases.compactMap { landmark in
            var position = scene.markers[landmark]
            #if VIEZA_LIDA_CHURCH_SQUARE
            if let district = scene.churchSquare {
                if landmark == .church { position = district.churchEntrance }
                if landmark == .gediminas { position = district.monumentBase }
            }
            #endif
            guard let position,
                  let anchor = SceneProjection.point(world: position, worldToCamera: projection,
                                                     horizontalFOV: orbit.horizontalFOV, size: size),
                  window.insetBy(dx: 8, dy: 34).contains(anchor) else { return nil }
            return (landmark, anchor)
        }
        #if VIEZA_LIDA_CASTLE_STREET
        var facades = overviewBeforeQuarter != nil && scene.castleStreet != nil
            ? quarterFacadeSilhouettes(in: size, projection: projection) : []
        #else
        let facades: [LidaCastleSilhouette] = []
        #endif
        #if VIEZA_LIDA_CHURCH_SQUARE
        facades += localSites.map { $0.1 }
        #endif
        var placed: [LidaMarkerPlacement.Pin] = []
        return candidates.enumerated().compactMap { index, candidate in
            let (landmark, anchor) = candidate
            let remaining = candidates.dropFirst(index + 1).map { $0.1 }
            #if VIEZA_LIDA_CHURCH_SQUARE
            let leaderObstacles = localSites.filter { $0.0 != landmark }.map { $0.1 }
            #else
            let leaderObstacles: [LidaCastleSilhouette] = []
            #endif
            guard let center = LidaMarkerPlacement.center(anchor: anchor, in: pinBounds,
                avoiding: castle, placed: placed, pending: remaining, pavement: pavement,
                approach: approach, facades: facades, leaderObstacles: leaderObstacles,
                separatesLeaders: hasGroundLeader(landmark)) else { return nil }
            placed.append(.init(anchor: anchor, center: center))
            if hasGroundLeader(landmark) { return (landmark, anchor, center) }
            #if VIEZA_LIDA_WEST
            let leader = (approach + facades).contains { $0.intersectsLeader(from: anchor, to: center) } ? nil : anchor
            return (landmark, leader, center)
            #else
            return (landmark, anchor, center)
            #endif
        }
    }

    private var mapValue: String {
        #if VIEZA_LIDA_CONNECTIONS
        let mode = courtyardMapTitle ?? (isAtShore ? "У озера" : selectedConnection?.id.title
            ?? (showsConnections ? "Связь с западными воротами" : nil)
            ?? selectedQuarterPlace?.title ?? selected?.title
            ?? (overviewBeforeQuarter == nil ? "Обзор" : "Квартал у замка"))
        #elseif VIEZA_LIDA_QUARTER
        let mode = isAtShore ? "У озера" : selectedQuarterPlace?.title ?? selected?.title
            ?? (overviewBeforeQuarter == nil ? "Обзор" : "Квартал у замка")
        #else
        let mode = isAtShore ? "У озера" : selected?.title ?? "Обзор"
        #endif
        let angle = (Int((orbit.azimuth * 180 / .pi).rounded()) + 360) % 360
        let position = "\(mode), \(angle)°, \(Int(orbit.distance.rounded())) м, X \(Int(orbit.target.x.rounded())), Z \(Int(orbit.target.z.rounded()))"
        #if VIEZA_LIDA_LIGHT
        return "\(position), \(phase.title)"
        #else
        return position
        #endif
    }

    private func select(_ landmark: LidaLandmark) {
        guard let center = scene?.markers[landmark] else { return }
        #if VIEZA_LIDA_CONNECTIONS
        closeConnections()
        #endif
        #if VIEZA_LIDA_QUARTER
        closeQuarterPlace()
        #endif
        if selected == nil {
            overviewBeforeFocus = orbit
            #if VIEZA_LIDA_CHURCH_SQUARE
            if landmark != .castle && scene?.churchSquare != nil { phaseBeforeFocus = phase }
            #endif
        }
        selected = landmark
        #if VIEZA_LIDA_CHURCH_SQUARE
        if landmark == .church, let churchSquare = scene?.churchSquare {
            orbit = churchSquare.churchFocus
            return
        }
        #endif
        orbit = landmark.focus(at: center)
    }

    private func showOverview() {
        orbit = overviewBeforeFocus ?? scene?.overview ?? LidaScene.fallbackOverview
        overviewBeforeFocus = nil
        #if VIEZA_LIDA_CHURCH_SQUARE
        if let phaseBeforeFocus {
            phase = phaseBeforeFocus
            self.phaseBeforeFocus = nil
        }
        #endif
        selected = nil
    }

    private func turn(degrees: Float) {
        orbit = NesvizhOrbit(target: orbit.target, distance: orbit.distance, azimuth: degrees * .pi / 180,
                             pitch: orbit.pitch, horizontalFOV: orbit.horizontalFOV)
    }

    private func adjustZoom(by factor: Float) {
        moveMap(.zoom(factor), size: .zero)
    }

    private func resetView() {
        #if VIEZA_LIDA_CONNECTIONS
        if showsConnections, let connections = scene?.connections {
            selectedConnection = nil
            connectionsOverview = nil
            orbit = connections.overview
            return
        }
        #endif
        overviewBeforeFocus = nil
        #if VIEZA_LIDA_CHURCH_SQUARE
        phaseBeforeFocus = nil
        #endif
        selected = nil
        #if VIEZA_LIDA_QUARTER
        selectedQuarterPlace = nil
        orbitBeforePlace = nil
        overviewBeforeQuarter = nil
        #endif
        orbit = scene?.overview ?? LidaScene.fallbackOverview
    }

    #if VIEZA_LIDA_QUARTER
    private func openQuarter() {
        guard let quarter = scene?.quarter else { return }
        #if VIEZA_LIDA_CONNECTIONS
        closeConnections()
        #endif
        closeQuarterPlace()
        if selected != nil { showOverview() }
        if overviewBeforeQuarter == nil { overviewBeforeQuarter = orbit }
        orbit = quarter.overview
        showsPlaces = false
    }

    private func closeQuarter() {
        guard let previous = overviewBeforeQuarter else { return }
        overviewBeforeQuarter = nil
        orbit = previous
    }

    private func selectQuarterPlace(_ place: LidaQuarterPlace) {
        #if VIEZA_LIDA_CONNECTIONS
        closeConnections()
        #endif
        if selected != nil { showOverview() }
        if orbitBeforePlace == nil { orbitBeforePlace = orbit }
        let startingView = overviewBeforeQuarter == nil ? scene?.quarter?.overview ?? orbit : orbit
        orbit = place.focus(from: startingView)
        selectedQuarterPlace = place
    }

    private func closeQuarterPlace() {
        guard let previous = orbitBeforePlace else { return }
        orbitBeforePlace = nil
        selectedQuarterPlace = nil
        orbit = previous
    }

    @ViewBuilder
    private func quarterPins(in size: CGSize, landmarks: [(center: CGPoint, anchor: CGPoint?)]) -> some View {
        if overviewBeforeQuarter != nil, !showsConnections, !hasFocus, !isAtShore, let scene, let quarter = scene.quarter {
            let projection = simd_inverse(orbit.transform)
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 26, dy: 80)
            let protected = scene.castleBounds.project(worldToCamera: projection,
                                                       horizontalFOV: orbit.horizontalFOV, size: size)
            let facades = quarterFacadeSilhouettes(in: size, projection: projection)
            let approach = scene.westApproach?.screenRegions(azimuth: orbit.azimuth, worldToCamera: projection,
                                                            horizontalFOV: orbit.horizontalFOV, size: size) ?? []
            #if VIEZA_LIDA_CASTLE_STREET
            let anchorBounds = bounds.insetBy(dx: scene.castleStreet == nil ? -10 : -22, dy: -10)
            #else
            let anchorBounds = bounds.insetBy(dx: -10, dy: -10)
            #endif
            let places = quarter.places.compactMap { place -> (LidaQuarterPlace, CGPoint)? in
                guard let anchor = SceneProjection.point(world: place.world, worldToCamera: projection,
                                                         horizontalFOV: orbit.horizontalFOV, size: size),
                      anchorBounds.contains(anchor) else { return nil }
                return (place, anchor)
            }
            let layout = placeQuarterPins(places, bounds: bounds, castle: protected,
                                          approach: approach, facades: facades, landmarks: landmarks)
            Path { path in
                for pin in layout {
                    guard let anchor = pin.anchor else { continue }
                    path.move(to: anchor)
                    path.addLine(to: pin.center)
                }
            }
            .stroke(ivory, lineWidth: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            LidaMarkerLayout {
                ForEach(layout, id: \.place.id) { pin in
                    Button { selectQuarterPlace(pin.place) } label: {
                        Image(systemName: quarterPinSymbol(for: pin.place))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(ivory)
                            .frame(width: 36, height: 36)
                            .background(spruce, in: RoundedRectangle(cornerRadius: 10))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(ivory, lineWidth: 2) }
                            .frame(width: 46, height: 46)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pin.place.title)
                    .accessibilityHint(pin.place.category.title)
                    .accessibilityIdentifier("lida.quarter.marker.\(pin.place.id)")
                    .layoutValue(key: LidaMarkerCenter.self, value: pin.center)
                }
            }
        }
    }

    private func quarterFacadeSilhouettes(in size: CGSize, projection: simd_float4x4) -> [LidaCastleSilhouette] {
        (scene?.quarter?.facadeBounds ?? []).map {
            $0.project(worldToCamera: projection, horizontalFOV: orbit.horizontalFOV, size: size)
        }
    }

    private func quarterPinSymbol(for place: LidaQuarterPlace) -> String {
        #if VIEZA_LIDA_CASTLE_STREET
        if scene?.castleStreet != nil && place.id == "big_smak" { return "takeoutbag.and.cup.and.straw" }
        #endif
        return place.category.symbol
    }

    private func placeQuarterPins(_ places: [(LidaQuarterPlace, CGPoint)], bounds: CGRect, castle: LidaCastleSilhouette,
                                  approach: [LidaCastleSilhouette], facades: [LidaCastleSilhouette],
                                  landmarks: [(center: CGPoint, anchor: CGPoint?)])
        -> [(place: LidaQuarterPlace, anchor: CGPoint?, center: CGPoint)] {
        var reserved = landmarks.map { LidaMarkerPlacement.Pin(anchor: $0.anchor ?? $0.center, center: $0.center) }
        return places.enumerated().compactMap { index, record in
            let (place, anchor) = record
            let pending = places.dropFirst(index + 1).map { $0.1 }
            guard let center = LidaMarkerPlacement.center(anchor: anchor, in: bounds, avoiding: castle,
                placed: reserved, pending: pending, approach: approach, facades: facades) else { return nil }
            reserved.append(.init(anchor: anchor, center: center))
            if approach.contains(where: { $0.intersectsLeader(from: anchor, to: center) }) {
                return (place, nil, center)
            }
            #if VIEZA_LIDA_CASTLE_STREET
            if scene?.castleStreet != nil {
                return (place, LidaCastleSilhouette.facadeLeaderEnd(from: center, to: anchor, avoiding: facades), center)
            }
            #endif
            return (place, anchor, center)
        }
    }
    #endif

    private var showsConnections: Bool {
        #if VIEZA_LIDA_CONNECTIONS
        orbitBeforeConnections != nil
        #else
        false
        #endif
    }

    #if VIEZA_LIDA_CONNECTIONS
    private func openConnections() {
        guard let connections = scene?.connections else { return }
        if !showsConnections {
            closeQuarterPlace()
            if selected != nil { showOverview() }
            orbitBeforeConnections = orbit
        }
        selectedConnection = nil
        connectionsOverview = nil
        orbit = connections.overview
        showsPlaces = false
    }

    private func closeConnections() {
        guard let previous = orbitBeforeConnections else { return }
        orbitBeforeConnections = nil
        connectionsOverview = nil
        selectedConnection = nil
        orbit = previous
    }

    private func selectConnection(_ spot: LidaConnections.Spot) {
        if connectionsOverview == nil { connectionsOverview = orbit }
        selectedConnection = spot
        orbit = spot.camera.orbit
    }

    private func closeConnection() {
        if let connectionsOverview { orbit = connectionsOverview }
        connectionsOverview = nil
        selectedConnection = nil
    }
    #endif

    private func moveMap(_ movement: MapTouchRecognizer.Movement, size: CGSize) {
        guard !isShowingCourtyard else { return }
        var target = orbit.target
        var distance = orbit.distance
        var azimuth = orbit.azimuth
        switch movement {
        case .rotate(let delta):
            azimuth = (azimuth + Float(delta) * 0.009).truncatingRemainder(dividingBy: 2 * .pi)
            if azimuth < 0 { azimuth += 2 * .pi }
        case .zoom(let factor):
            guard factor.isFinite, factor > 0 else { return }
            distance = min(3_250, max(12, distance / factor))
        case .translate(let delta):
            guard let scene, let movement = MapFootprint.mirroredMovement(delta, in: size, camera: orbit.transform,
                                                                          horizontalFOV: orbit.horizontalFOV, height: target.y)
            else { return }
            let point = SIMD2(target.x, target.z)
            let moved = scene.footprint.moving(from: point, toward: point + movement)
            target.x = moved.x
            target.z = moved.y
        }
        orbit = NesvizhOrbit(target: target, distance: distance, azimuth: azimuth,
                             pitch: orbit.pitch, horizontalFOV: orbit.horizontalFOV)
    }
}

struct LidaMarkerCenter: LayoutValueKey {
    static let defaultValue = CGPoint.zero
}

struct LidaMarkerLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let point = view[LidaMarkerCenter.self]
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                       anchor: .center, proposal: ProposedViewSize(width: 46, height: 46))
        }
    }
}
#endif
