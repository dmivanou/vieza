#if VIEZA_BELARUS_ATLAS
import SwiftUI

struct BelarusAtlasView: View {
    @Binding var atlas: BelarusAtlas?
    @Binding var pose: BelarusAtlasPose
    @Binding var selection: DestinationPicker.City?
    let showList: () -> Void
    let open: (DestinationPicker.City) -> Void
    #if VIEZA_ATLAS_PLACES
    let openPlace: (AtlasDestinationPlace) -> Void
    #endif

    @State private var loadFailed = false
    @State private var retry = 0
    @ScaledMetric(relativeTo: .callout) private var labelWidth = 76.0
    @ScaledMetric(relativeTo: .callout) private var labelHeight = 34.0

    #if VIEZA_ATLAS_PLACES
    private var testsMovedCenter: Bool {
        ProcessInfo.processInfo.arguments.contains("--atlas-route-qa-center")
    }
    #endif

    private var mapAccessibilityValue: String {
        #if VIEZA_ATLAS_PLACES
        if testsMovedCenter, let center = pose.target {
            return "\(pose.description), X \(Int(center.x.rounded())), Z \(Int(center.z.rounded()))"
        }
        #endif
        return pose.description
    }

    var body: some View {
        VStack(spacing: 0) {
            if let atlas {
                Text("Беларусь")
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                map(atlas)
                controls
            } else if loadFailed {
                ContentUnavailableView {
                    Label("Карта недоступна", systemImage: "map")
                } actions: {
                    Button("Повторить") { loadFailed = false; retry += 1 }
                    Button("Открыть список", action: showList)
                }
            } else {
                ProgressView("Загружаем карту Беларуси")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(spruce)
        .task(id: retry) {
            guard atlas == nil else { return }
            do {
                let loadedAtlas = try await BelarusAtlas.load()
                #if VIEZA_ATLAS_GEOGRAPHY
                if let testPose = BelarusAtlasGeography.evidencePose() { pose = testPose }
                #endif
                #if VIEZA_ATLAS_PLACES
                if testsMovedCenter { pose.target = SIMD3(16, 0, -11) }
                #endif
                atlas = loadedAtlas
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { loadFailed = true }
            }
        }
    }

    private func map(_ atlas: BelarusAtlas) -> some View {
        GeometryReader { viewport in
            let size = viewport.size
            let visual = pose.orbit(atlas: atlas, size: size)
            let label = CGSize(width: min(labelWidth, max(60, size.width / 2 - 12)), height: min(66, max(46, labelHeight)))
            #if VIEZA_ATLAS_GEOGRAPHY
            let cityPointHints = pose.scale < 1.54 ? (atlas.geography?.cities ?? []).compactMap {
                SceneProjection.point(world: $0.xyz, cameraTransform: visual.transform,
                                      horizontalFOV: visual.horizontalFOV, size: size)
            } : []
            #else
            let cityPointHints: [CGPoint] = []
            #endif
            #if VIEZA_ATLAS_PLACES
            let previousOffsets = pose.pinchMarkerOffsets ?? [:]
            let stabilizesNeighborPair = true
            #else
            let previousOffsets: [DestinationPicker.City: CGPoint] = [:]
            let stabilizesNeighborPair = false
            #endif
            #if VIEZA_ATLAS_FORTRESS
            let brest = pose.scale < 1.54 ? atlas.geography?.cities.first(where: { $0.id == "brest" }).flatMap {
                SceneProjection.point(world: $0.xyz, cameraTransform: visual.transform,
                                      horizontalFOV: visual.horizontalFOV, size: size)
            } : nil
            #else
            let brest: CGPoint? = nil
            #endif
            #if VIEZA_ATLAS_MINSK
            let minsk = pose.scale < 1.54 ? atlas.geography?.cities.first(where: { $0.id == "minsk" }).flatMap {
                SceneProjection.point(world: $0.xyz, cameraTransform: visual.transform,
                                      horizontalFOV: visual.horizontalFOV, size: size)
            } : nil
            #else
            let minsk: CGPoint? = nil
            #endif
            let markers = BelarusAtlasMarkerLayout.place(atlas.markers, orbit: visual, viewport: size,
                                                        labelSize: label, miniatureBounds: atlas.miniatureBounds,
                                                        preferredUncoveredPoints: cityPointHints, previousOffsets: previousOffsets,
                                                        stabilizesNeighborPair: stabilizesNeighborPair, brestCityPoint: brest,
                                                        minskCityPoint: minsk)
            #if VIEZA_ATLAS_PLACES
            let offsets = Dictionary(uniqueKeysWithValues: markers.map { marker in
                let x = ((marker.center.x - marker.anchor.x) * 2).rounded() / 2
                let y = ((marker.center.y - marker.anchor.y) * 2).rounded() / 2
                return (marker.city, CGPoint(x: x, y: y))
            })
            #endif
            ZStack {
                BelarusAtlasSurface(model: atlas.model, orbit: visual, viewport: size, value: mapAccessibilityValue)
                #if VIEZA_ATLAS_GEOGRAPHY
                if let geography = atlas.geography {
                    BelarusAtlasGeographyOverlay(geography: geography, orbit: visual, viewport: size, scale: pose.scale,
                                                markerSize: label, markers: markers, miniatureBounds: atlas.miniatureBounds)
                }
                #endif
                leaders(markers)
                LidaMarkerLayout {
                    ForEach(markers) { marker in
                        let city = marker.city
                        Button { selection = city } label: {
                            Text(city.markerTitle)
                                .font((city.markerLineCount == 2 ? Font.caption2 : .callout).weight(.semibold))
                                .lineLimit(city.markerLineCount)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.72)
                                .padding(.horizontal, 6)
                                .frame(width: label.width, height: min(label.height, labelHeight))
                                .foregroundStyle(selection == city ? ivory : spruce)
                                .background(selection == city ? spruce : ivory, in: .rect(cornerRadius: 11))
                                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(spruce, lineWidth: 1) }
                                .frame(height: label.height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == city ? .isSelected : [])
                        .accessibilityLabel(city.title)
                        .accessibilityHint("Выбирает направление")
                        .accessibilityIdentifier("destination.atlas.marker." + city.rawValue)
                        .layoutValue(key: LidaMarkerCenter.self, value: marker.center)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(BelarusAtlasNavigation { movement in
                switch movement {
                case .rotate(let delta):
                    pose.rotate(Float(delta) * 0.009)
                case .zoom(let factor):
                    #if VIEZA_ATLAS_PLACES
                    pose.pinchMarkerOffsets = offsets
                    #endif
                    pose.zoom(factor)
                case .translate(let delta):
                    guard let movement = MapFootprint.mirroredMovement(delta, in: size, camera: visual.transform,
                        horizontalFOV: visual.horizontalFOV, height: visual.target.y) else { return }
                    #if VIEZA_ATLAS_PLACES
                    if pose.pinchMarkerOffsets != nil { pose.pinchMarkerOffsets = offsets }
                    #endif
                    let from = SIMD2(visual.target.x, visual.target.z)
                    let to = atlas.footprint.moving(from: from, toward: from + movement)
                    pose.target = SIMD3(to.x, visual.target.y, to.y)
                }
            })
            .clipped()
        }
    }

    private func leaders(_ markers: [BelarusAtlasMarkerLayout.Marker]) -> some View {
        let path = Path { path in
            for marker in markers {
                path.move(to: marker.leaderAnchor)
                path.addLine(to: marker.center)
            }
        }
        return ZStack {
            path.stroke(ivory, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            path.stroke(spruce, style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
            ForEach(markers.filter { $0.anchor == $0.leaderAnchor }) { marker in
                Circle()
                    .fill(spruce)
                    .overlay { Circle().strokeBorder(ivory, lineWidth: 1) }
                    .frame(width: 7, height: 7)
                    .position(marker.anchor)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var controls: some View {
        VStack(spacing: 8) {
            #if VIEZA_ATLAS_MINIATURES
            if let selection {
                #if VIEZA_ATLAS_PLACES
                BelarusAtlasCityCard(city: selection, open: { open(selection) }, openPlace: openPlace)
                #else
                BelarusAtlasCityCard(city: selection) { open(selection) }
                #endif
            } else {
                choosePrompt
            }
            #else
            HStack {
                if let selection {
                    Text(selection.title)
                        .font(.system(.title3, design: .serif, weight: .bold))
                        .accessibilityIdentifier("destination.atlas.selection")
                    Spacer()
                    Button { open(selection) } label: {
                        Label("Открыть", systemImage: "arrow.up.right")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(ivory)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 44)
                            .background(spruce, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Открыть \(selection.title)")
                    .accessibilityIdentifier("destination.atlas.open")
                } else {
                    choosePrompt
                }
            }
            #endif
            HStack(spacing: 6) {
                button("Повернуть влево", symbol: "rotate.left", id: "left") { pose.rotate(-.pi / 6) }
                button("Повернуть вправо", symbol: "rotate.right", id: "right") { pose.rotate(.pi / 6) }
                Spacer(minLength: 2)
                button("Отдалить карту", symbol: "minus.magnifyingglass", id: "out") { pose.zoom(1 / 1.35) }
                    .disabled(pose.scale <= 1)
                button("Приблизить карту", symbol: "plus.magnifyingglass", id: "in") { pose.zoom(1.35) }
                    .disabled(pose.scale >= 5)
                button("Сбросить ракурс", symbol: "arrow.counterclockwise", id: "reset") { pose = .init() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(ivory)
    }

    private var choosePrompt: some View {
        Text("Выберите направление").font(.callout)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func button(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.white.opacity(0.46), in: .rect(cornerRadius: 12))
        .accessibilityIdentifier("destination.atlas.control." + id)
    }
}
#endif
