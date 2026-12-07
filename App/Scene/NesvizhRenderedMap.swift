import Combine
import RealityKit
import SwiftUI
import simd

struct NesvizhRenderedMap: View, Animatable {
    var orbit: NesvizhOrbit
    let map: NesvizhMap
    let visible: [Place]
    let selected: String?
    let selectedAnchor: SIMD3<Float>?
    let sceneValue: String
    let phase: NesvizhTimeOfDay
    let audio: NesvizhAudio?
    let walk: NesvizhWalkSession?
    let active: Bool
    let animatesWater: Bool
    let showsHorizon: Bool
    let tonesDistance: Bool
    let rotate: ((CGFloat) -> Void)?
    let translate: ((SIMD2<Float>) -> Void)?
    let zoom: ((Float) -> Void)?
    let open: ([Place]) -> Void

    var animatableData: AnimatablePair<AnimatablePair<Float, Float>, AnimatablePair<Float, Float>> {
        get { .init(.init(orbit.target.x, orbit.target.y), .init(orbit.target.z, orbit.distance)) }
        set {
            orbit = NesvizhOrbit(target: SIMD3(newValue.first.first, newValue.first.second, newValue.second.first),
                                 distance: newValue.second.second, azimuth: orbit.azimuth,
                                 pitch: orbit.pitch, horizontalFOV: orbit.horizontalFOV)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let markers = markers(in: geometry.size)
            ZStack {
                NesvizhRenderSurface(model: map.model, gateLayer: map.gateLayer, landscapeLayer: map.landscapeLayer,
                                     water: map.water, active: active, animatesWater: animatesWater,
                                     camera: orbit, localLights: map.localLights,
                                     phase: phase,
                                     focusesMonument: selectedAnchor != nil && selected == "poi.nesvizh.osm.node.974408122",
                                     audio: audio, walk: walk, usesBaseBackdrop: map.baseFraming != nil,
                                     horizon: map.horizon, showsHorizon: showsHorizon,
                                     rotate: rotate, translate: translate, zoom: zoom,
                                     markerAt: { point in
                    if let marker = markers.first(where: {
                        abs($0.center.x - point.x) <= 23 && abs($0.center.y - point.y) <= 23
                    }) { open(marker.group.places) }
                })
                    .accessibilityLabel("Миниатюра Несвижа")
                    .accessibilityValue(sceneValue)
                    .accessibilityIdentifier("nesvizh.scene")
                if tonesDistance, let framing = map.cityFraming {
                    NesvizhDistanceTone(orbit: orbit, size: geometry.size, subjects: framing.subjects, phase: phase,
                                        palace: map.palace.target, hall: map.townHall.target)
                }
                if SceneAtmosphere.isEnabled, showsHorizon, let base = map.baseFraming, orbit.distance > 650 {
                    let transform = simd_inverse(orbit.transform)
                    let ceiling = base.subjects.compactMap {
                        SceneProjection.point(world: $0, worldToCamera: transform,
                                              horizontalFOV: orbit.horizontalFOV, size: geometry.size)?.y
                    }.min() ?? 0
                    MirClouds(distance: orbit.distance, ceiling: ceiling,
                              phase: MirTimeOfDay(rawValue: phase.rawValue) ?? .day, animates: animatesWater)
                }
                if let walk {
                    let transform = simd_inverse(orbit.transform)
                    let current = walk.index > 0 && !walk.isLast ? walk.step.pointIndex : nil
                    WalkWaypoints(start: projectedWalkPoint(0, walk: walk, transform: transform, size: geometry.size),
                                  end: projectedWalkPoint(walk.points.count - 1, walk: walk, transform: transform, size: geometry.size),
                                  current: current.flatMap {
                        projectedWalkPoint($0, walk: walk, transform: transform, size: geometry.size)
                    })
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
                Canvas { context, _ in
                    for marker in markers {
                        let leader = Path {
                            $0.move(to: marker.anchor)
                            $0.addLine(to: marker.center)
                        }
                        context.stroke(leader, with: .color(.white), lineWidth: 3)
                        context.stroke(leader, with: .color(spruce), lineWidth: 1.25)
                    }
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                if SceneAtmosphere.isEnabled {
                    MarkerLayout {
                        ForEach(markers) { marker in
                            positionedMarker(marker)
                                .layoutValue(key: MarkerCenter.self, value: marker.center)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    ForEach(markers) { marker in
                        if MapInteraction.allowsFreePan {
                            markerButton(marker)
                                .allowsHitTesting(false)
                                .accessibilityAction { open(marker.group.places) }
                                .position(marker.center)
                        } else {
                            markerButton(marker)
                                .position(marker.center)
                        }
                    }
                }
            }
            .clipped()
        }
    }

    private func markerButton(_ marker: Marker) -> some View {
        let place = marker.group.single
        let focused = selected != nil && place?.id == selected
        return Button {
            if !MapInteraction.allowsFreePan { open(marker.group.places) }
        } label: {
            markerGlyph(marker, focused: focused)
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(place?.displayName ?? "Места рядом")
        .accessibilityValue(place == nil ? marker.group.places.count.formatted() : "")
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityIdentifier(place.map { "marker.\($0.id)" } ?? "marker.cluster.\(marker.id)")
    }

    private func positionedMarker(_ marker: Marker) -> some View {
        let place = marker.group.single
        let focused = selected != nil && place?.id == selected
        return ZStack {
            markerGlyph(marker, focused: focused)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            MarkerControl(label: place?.displayName ?? "Места рядом",
                          value: place == nil ? marker.group.places.count.formatted() : nil,
                          identifier: place.map { "marker.\($0.id)" } ?? "marker.cluster.\(marker.id)",
                          selected: focused, action: { open(marker.group.places) })
        }
        .frame(width: 46, height: 46)
    }

    private func markerGlyph(_ marker: Marker, focused: Bool) -> some View {
        Group {
            if let place = marker.group.single {
                Image(systemName: NesvizhLandmark(placeID: place.id)?.symbol ?? place.symbol)
                    .font(.footnote.weight(.semibold))
            } else {
                Text(marker.group.places.count.formatted())
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .frame(width: 31, height: 31)
        .background(marker.group.single?.category == .cafe ? Color.brown : spruce, in: Circle())
        .overlay { Circle().strokeBorder(ivory, lineWidth: focused ? 4 : 2) }
    }

    private struct MarkerControl: UIViewRepresentable {
        let label: String
        let value: String?
        let identifier: String
        let selected: Bool
        let action: () -> Void

        // UIKit owns both activation and the accessibility frame during sheet
        // dismissal. The surrounding SwiftUI layout has full-map bounds.
        final class Control: UIButton {
            var activateMarker: (() -> Void)?

            override var accessibilityFrame: CGRect {
                get { UIAccessibility.convertToScreenCoordinates(bounds, in: self) }
                set { super.accessibilityFrame = newValue }
            }

            override func accessibilityActivate() -> Bool {
                guard let activateMarker else { return false }
                activateMarker()
                return true
            }

            @objc func tapMarker() { activateMarker?() }
        }

        func makeUIView(context: Context) -> Control {
            let view = Control(frame: .zero)
            view.isAccessibilityElement = true
            view.addTarget(view, action: #selector(Control.tapMarker), for: .touchUpInside)
            return view
        }

        func updateUIView(_ view: Control, context: Context) {
            view.activateMarker = action
            view.accessibilityLabel = label
            view.accessibilityValue = value
            view.accessibilityIdentifier = identifier
            view.accessibilityTraits = selected ? [.button, .selected] : [.button]
        }
    }

    private func projectedWalkPoint(_ index: Int, walk: NesvizhWalkSession, transform: simd_float4x4, size: CGSize) -> CGPoint? {
        SceneProjection.point(world: walk.points[index], worldToCamera: transform,
                              horizontalFOV: orbit.horizontalFOV, size: size)
    }

    private struct Marker: Identifiable {
        let group: NesvizhMarkerGroup
        let center: CGPoint
        var anchor: CGPoint { group.anchor }
        var id: String { group.id }
    }

    private struct MarkerCenter: LayoutValueKey {
        static let defaultValue = CGPoint.zero
    }

    private struct MarkerLayout: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            proposal.replacingUnspecifiedDimensions()
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for button in subviews {
                let center = button[MarkerCenter.self]
                button.place(at: CGPoint(x: bounds.minX + center.x, y: bounds.minY + center.y),
                             anchor: .center, proposal: ProposedViewSize(width: 46, height: 46))
            }
        }
    }

    private func markers(in size: CGSize) -> [Marker] {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 24, dy: 24)
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        let transform = simd_inverse(orbit.transform)
        let projected: [(place: Place, anchor: CGPoint)] = visible.compactMap { place in
            let world = place.id == selected ? selectedAnchor ?? map.markerAnchor(for: place) : map.markerAnchor(for: place)
            guard let anchor = SceneProjection.point(world: world, worldToCamera: transform,
                                                     horizontalFOV: orbit.horizontalFOV, size: size),
                  CGRect(origin: .zero, size: size).contains(anchor) else { return nil }
            return (place, anchor)
        }
        let groups = NesvizhMarkerGroup.group(projected)
        var result: [Marker] = []
        var placed: [NesvizhMarkerLayout.Placement] = []
        for (index, marker) in groups.enumerated() {
            let focused = marker.single?.id == selected && selected != nil
            let preferred = CGPoint(x: marker.anchor.x + (focused ? 55 : 0), y: marker.anchor.y - (focused ? 33 : 22))
            let remaining = groups.dropFirst(index + 1)
            let pending = remaining.filter { $0.single.map { $0.category == nil } == true }.map(\.anchor)
            if let center = NesvizhMarkerLayout.center(anchor: marker.anchor, preferred: preferred, in: bounds,
                                                       avoiding: placed, protecting: pending) {
                result.append(.init(group: marker, center: center))
                placed.append(.init(anchor: marker.anchor, center: center))
            }
        }
        return result
    }
}

struct NesvizhMarkerGroup: Identifiable {
    private(set) var places: [Place]
    private(set) var anchor: CGPoint
    var single: Place? { places.count == 1 ? places.first : nil }
    var id: String { places[0].id }

    static func group(_ projected: [(place: Place, anchor: CGPoint)]) -> [Self] {
        var landmarks: [Self] = []
        var areas: [Self] = []
        for (place, point) in projected {
            if place.category == nil {
                landmarks.append(Self(places: [place], anchor: point))
            } else if let index = areas.firstIndex(where: { hypot($0.anchor.x - point.x, $0.anchor.y - point.y) < 42 }) {
                let count = CGFloat(areas[index].places.count)
                let previous = areas[index].anchor
                areas[index].anchor = CGPoint(x: (previous.x * count + point.x) / (count + 1),
                                             y: (previous.y * count + point.y) / (count + 1))
                areas[index].places.append(place)
            } else {
                areas.append(Self(places: [place], anchor: point))
            }
        }
        return landmarks + areas
    }
}

enum NesvizhMarkerLayout {
    struct Placement {
        let anchor: CGPoint
        let center: CGPoint
    }

    // The visible 31-point badge, its line stroke, and a little visual clearance.
    private static let clearance: CGFloat = 19
    private static let step: CGFloat = 49
    private static let offsets: [CGPoint] = [
        .zero, CGPoint(x: 0, y: -step), CGPoint(x: -step, y: 0), CGPoint(x: step, y: 0),
        CGPoint(x: 0, y: step), CGPoint(x: -step, y: -step), CGPoint(x: step, y: -step),
        CGPoint(x: 0, y: -2 * step), CGPoint(x: -2 * step, y: 0), CGPoint(x: 2 * step, y: 0),
        CGPoint(x: -step, y: step), CGPoint(x: step, y: step), CGPoint(x: 0, y: 2 * step)
    ]

    static func center(anchor: CGPoint, preferred: CGPoint, in bounds: CGRect,
                       avoiding placed: [Placement], protecting pending: [CGPoint]) -> CGPoint? {
        var fallback: CGPoint?
        var clearOfLeaders: CGPoint?
        for offset in offsets {
            let point = CGPoint(x: min(max(preferred.x + offset.x, bounds.minX), bounds.maxX),
                                y: min(max(preferred.y + offset.y, bounds.minY), bounds.maxY))
            let leader = Placement(anchor: anchor, center: point)
            guard pending.allSatisfy({ hypot($0.x - point.x, $0.y - point.y) >= clearance }),
                  placed.allSatisfy({ other in
                (abs(other.center.x - point.x) >= 48 || abs(other.center.y - point.y) >= 48)
                    && !passesThroughBadge(other.center, leader: leader)
            }) else { continue }
            if placed.allSatisfy({ !passesThroughBadge(point, leader: $0) }) {
                if pending.allSatisfy({ distance($0, from: leader) >= 4 }) { return point }
                if clearOfLeaders == nil { clearOfLeaders = point }
            }
            if fallback == nil { fallback = point }
        }
        return clearOfLeaders ?? fallback
    }

    private static func passesThroughBadge(_ badge: CGPoint, leader: Placement) -> Bool {
        distance(badge, from: leader) < clearance
    }

    private static func distance(_ point: CGPoint, from leader: Placement) -> CGFloat {
        let dx = leader.center.x - leader.anchor.x
        let dy = leader.center.y - leader.anchor.y
        let lengthSquared = dx * dx + dy * dy
        let x = point.x - leader.anchor.x
        let y = point.y - leader.anchor.y
        let fraction = lengthSquared > 0 ? min(1, max(0, (x * dx + y * dy) / lengthSquared)) : 0
        return hypot(x - fraction * dx, y - fraction * dy)
    }
}

private final class NesvizhMapSurfaceView: ARView {
    let navigation = MapTouchRecognizer()
    let markerTap = UITapGestureRecognizer()
    var markerAt: ((CGPoint) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        navigation.view?.removeGestureRecognizer(navigation)
        markerTap.view?.removeGestureRecognizer(markerTap)
        // The marker buttons and the RealityKit surface share the window.
        if navigation.mapSurface != nil {
            window?.addGestureRecognizer(navigation)
            window?.addGestureRecognizer(markerTap)
        }
    }

    @objc func tapMarker() {
        if markerTap.state == .ended { markerAt?(markerTap.location(in: self)) }
    }
}

private struct NesvizhRenderSurface: UIViewRepresentable {
    let model: Entity
    let gateLayer: Entity?
    let landscapeLayer: Entity?
    let water: RefinedWaterAssets?
    let active: Bool
    let animatesWater: Bool
    let camera: NesvizhOrbit
    let localLights: Entity?
    let phase: NesvizhTimeOfDay
    let focusesMonument: Bool
    let audio: NesvizhAudio?
    let walk: NesvizhWalkSession?
    let usesBaseBackdrop: Bool
    let horizon: NesvizhHorizonLayer?
    let showsHorizon: Bool
    let rotate: ((CGFloat) -> Void)?
    let translate: ((SIMD2<Float>) -> Void)?
    let zoom: ((Float) -> Void)?
    let markerAt: (CGPoint) -> Void

    @MainActor final class Coordinator {
        let camera = PerspectiveCamera()
        var lighting: NesvizhLighting?
        let route = RouteRibbon()
        var waterRenderer: RefinedWaterRenderer?
        var birds: MirParkMotion?
        var active = true
        var animatesWater = false
        var waterUpdates: Cancellable?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NesvizhMapSurfaceView {
        let view = NesvizhMapSurfaceView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        if MapInteraction.allowsFreePan {
            view.navigation.mapSurface = view
            view.navigation.delegate = view.navigation
            view.markerTap.delegate = view.navigation
            view.markerTap.cancelsTouchesInView = false
            view.markerTap.require(toFail: view.navigation)
            view.markerTap.addTarget(view, action: #selector(NesvizhMapSurfaceView.tapMarker))
            updateNavigation(in: view)
        }
        view.environment.background = .color(UIColor(red: 0.90, green: 0.91, blue: 0.86, alpha: 1))
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain]
        let root = AnchorEntity(world: .zero)
        root.addChild(model)
        if let gateLayer { root.addChild(gateLayer) }
        if let landscapeLayer { root.addChild(landscapeLayer) }
        if let water {
            root.addChild(water.root)
            installWaterRenderer(water, coordinator: context.coordinator)
        }
        if SceneAtmosphere.isEnabled {
            context.coordinator.birds = MirParkMotion(model: model, root: root, review: false,
                                                      legacyRipples: false, nesvizh: true)
        }
        startFrameUpdates(in: view, coordinator: context.coordinator)
        let lens = context.coordinator.camera
        lens.camera.fieldOfViewOrientation = .horizontal
        lens.camera.fieldOfViewInDegrees = camera.horizontalFOV
        lens.camera.far = 12_000
        root.addChild(lens)
        if let localLights {
            context.coordinator.lighting = NesvizhLighting(local: localLights, root: root, usesBaseBackdrop: usesBaseBackdrop)
        } else {
            let light = DirectionalLight()
            light.light.intensity = 1_400
            light.look(at: .zero, from: SIMD3(-250, 380, 210), relativeTo: nil)
            root.addChild(light)
        }
        root.addChild(context.coordinator.route.root)
        if let horizon { view.scene.addAnchor(horizon.anchor) }
        view.scene.addAnchor(root)
        lens.transform = Transform(matrix: camera.transform)
        horizon?.update(visible: showsHorizon, phase: phase)
        context.coordinator.lighting?.update(phase, orbit: camera, focusesMonument: focusesMonument,
                                             includesHorizon: showsHorizon && horizon != nil, view: view)
        context.coordinator.route.update(walk)
        audio?.cameraMoved(camera)
        return view
    }

    func updateUIView(_ view: NesvizhMapSurfaceView, context: Context) {
        if MapInteraction.allowsFreePan { updateNavigation(in: view) }
        if SceneAtmosphere.isEnabled { view.isHidden = !active }
        context.coordinator.active = active
        context.coordinator.animatesWater = animatesWater
        context.coordinator.waterRenderer?.update(eye: camera.eye, phase: phase)
        context.coordinator.birds?.updateCamera(eye: camera.eye, phase: MirTimeOfDay(rawValue: phase.rawValue) ?? .day)
        if !animatesWater { context.coordinator.birds?.pause() }
        let lens = context.coordinator.camera
        lens.camera.fieldOfViewInDegrees = camera.horizontalFOV
        lens.transform = Transform(matrix: camera.transform)
        horizon?.update(visible: showsHorizon, phase: phase)
        context.coordinator.lighting?.update(phase, orbit: camera, focusesMonument: focusesMonument,
                                             includesHorizon: showsHorizon && horizon != nil, view: view)
        context.coordinator.route.update(walk)
        audio?.cameraMoved(camera)
    }

    private func installWaterRenderer(_ water: RefinedWaterAssets, coordinator: Coordinator) {
        #if targetEnvironment(simulator)
        guard #available(iOS 26.0, *) else { return }
        #endif
        guard let renderer = try? RefinedWaterRenderer(assets: water) else { return }
        coordinator.waterRenderer = renderer
        renderer.update(eye: camera.eye, phase: phase)
    }

    private func startFrameUpdates(in view: ARView, coordinator: Coordinator) {
        guard coordinator.waterRenderer != nil || coordinator.birds != nil else { return }
        coordinator.active = active
        coordinator.animatesWater = animatesWater
        coordinator.birds?.updateCamera(eye: camera.eye, phase: MirTimeOfDay(rawValue: phase.rawValue) ?? .day)
        coordinator.waterUpdates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak coordinator] event in
            guard let coordinator, coordinator.active || !SceneAtmosphere.isEnabled else { return }
            coordinator.waterRenderer?.step(event.deltaTime, animated: coordinator.animatesWater)
            if coordinator.animatesWater { coordinator.birds?.step(event.deltaTime) }
        }
    }

    private func updateNavigation(in view: NesvizhMapSurfaceView) {
        let enabled = rotate != nil || translate != nil || zoom != nil
        if view.navigation.isEnabled != enabled { view.navigation.isEnabled = enabled }
        if view.markerTap.isEnabled != enabled { view.markerTap.isEnabled = enabled }
        view.markerAt = enabled ? markerAt : nil
        view.navigation.move = { [weak view] movement in
            switch movement {
            case .rotate(let delta): rotate?(delta)
            case .zoom(let scale): zoom?(scale)
            case .translate(let delta):
                guard let view, let point = MapFootprint.mirroredMovement(delta, in: view.bounds.size,
                    camera: camera.transform, horizontalFOV: camera.horizontalFOV, height: camera.target.y) else { return }
                translate?(point)
            }
        }
    }

    static func dismantleUIView(_ view: NesvizhMapSurfaceView, coordinator: Coordinator) {
        coordinator.waterUpdates?.cancel()
        coordinator.waterUpdates = nil
        view.navigation.mapSurface = nil
        view.navigation.view?.removeGestureRecognizer(view.navigation)
        view.markerTap.view?.removeGestureRecognizer(view.markerTap)
        view.navigation.move = nil
        view.markerAt = nil
        view.scene.anchors.removeAll()
    }
}
