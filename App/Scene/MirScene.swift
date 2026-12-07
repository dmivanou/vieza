import SwiftUI
import RealityKit
import Combine
import OSLog

struct MirScene: UIViewRepresentable {
    let scene: SceneAsset
    let places: [Place]
    @Bindable var state: ExploreState
    let active: Bool
    let generation: Int
    let streetScale: Float
    let galleryProgress: Float?
    let gesturesBlocked: Bool
    let reduceMotion: Bool
    func makeCoordinator() -> Coordinator { Coordinator(state: state, generation: generation) }
    func makeUIView(context: Context) -> ARView {
        let view = SceneView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(MirTimeOfDay.day.background)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain]
        context.coordinator.attach(view, data: scene)
        if state.usesCenterExperience {
            view.onWindowChange = { [weak coordinator = context.coordinator] window in
                coordinator?.connectPinch(to: window)
            }
        }
        return view
    }
    func updateUIView(_ view: ARView, context: Context) {
        view.isHidden = !active
        context.coordinator.places = places
        context.coordinator.gesturesBlocked = gesturesBlocked
        context.coordinator.setParkMotionActive(active && !reduceMotion)
        context.coordinator.updateCamera(streetScale: streetScale, galleryProgress: galleryProgress)
    }
    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        coordinator.subscription?.cancel()
        coordinator.subscription = nil
        coordinator.connectPinch(to: nil)
        (view as? SceneView)?.onWindowChange = nil
        coordinator.markerAnchors.removeAll()
        coordinator.camera.removeFromParent()
        view.scene.anchors.removeAll()
        if coordinator.mounted {
            if coordinator.state.profiling { SceneProfile.unmounted(coordinator.state.sceneSource) }
            let state = coordinator.state
            let generation = coordinator.generation
            Task { @MainActor in state.updateSceneMount(false, generation: generation) }
        }
    }

    private final class SceneView: ARView {
        var onWindowChange: ((UIWindow?) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?(window)
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let state: ExploreState
        let generation: Int
        var mounted = false
        weak var view: ARView?
        let camera = PerspectiveCamera()
        private let light = DirectionalLight()
        private let walkingRibbon = RouteRibbon()
        private var westCastleSurfaces: [MirCastleMaterials.Surface] = []
        private var westCastleAmount: Float = 0
        private var reviewShadow: DirectionalLightComponent.Shadow?
        private var usesDetailShadows = false
        private var appliedTimeOfDay: MirTimeOfDay?
        private var skyEnvironments: [MirTimeOfDay: EnvironmentResource] = [:]
        private struct LocalLight {
            let light: SpotLight
            let lumens: Float
            let position: SIMD3<Float>
            let isCenter: Bool
            var gain: Float = 0
        }
        private var localLights: [LocalLight] = []
        private var desiredLights: Set<Int> = []
        private var lightSelectionEye: SIMD3<Float>?
        private var lightTransitionPending = false
        private static let spotlightLimit = 7
        private let lightLogger = Logger(subsystem: "by.dima.vieza", category: "Lighting")
        private var overlayMeshes: [(entity: Entity, materials: [any RealityKit.Material])] = []
        private var pondReflection: Entity?
        private var pondReflectionOpacity: Float = 0
        private var terrainCorners: [SIMD3<Float>] = []
        private var centerDayParkFixtures: [Entity] = []
        private var parkMotion: MirParkMotion?
        private var pondRenderer: MirPondRenderer?
        private var usesStaticPond: Bool {
            #if targetEnvironment(simulator)
            if #available(iOS 26.0, *) { return false }
            return state.usesTabletop && state.pondAssets != nil
            #else
            return false
            #endif
        }
        private var parkMotionActive = false
        private var motionReportInterval: TimeInterval = 0
        #if DEBUG
        private var renderProbe: SceneRenderProbe?
        private var streetDayProbe: LayerRenderProbe?
        private var streetNightProbe: LayerRenderProbe?
        #endif
        var markerAnchors: [String: Entity] = [:]
        private var castleCorners: [SIMD3<Float>] = []
        private var expandedCityOrbit: CityOrbitFraming?
        private var mapOrbit: (target: SIMD3<Float>, distance: Float)?
        private var previousProjection: ProjectionInput?

        private struct ProjectionInput: Equatable {
            let cameraTransform: simd_float4x4
            let size: CGSize
            let fov: Float
            let markerIDs: [String]
            let walkVisible: Bool
            let timeOfDay: MirTimeOfDay
            let cloudsRequested: Bool
        }
        var places: [Place] = []
        var subscription: Cancellable?
        var gesturesBlocked = false
        private lazy var scenePinch: UIPinchGestureRecognizer = {
            let recognizer = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            return recognizer
        }()
        var lastSize: CGSize = .zero
        init(state: ExploreState, generation: Int) {
            self.state = state
            self.generation = generation
        }

        func attach(_ view: ARView, data: SceneAsset) {
            self.view = view
            let root = AnchorEntity(world: .zero)
            do {
                switch data {
                case .prototype(let mesh):
                    try installPrototype(mesh, in: root)
                case .blender(let model):
                    try installBlender(model, in: root)
                }
                camera.camera.fieldOfViewInDegrees = 48
                camera.camera.fieldOfViewOrientation = .horizontal
                root.addChild(camera)
                root.addChild(walkingRibbon.root)
                light.light.intensity = 2600
                reviewShadow = light.shadow
                light.look(at: .zero, from: SIMD3(-200, 400, 200), relativeTo: nil)
                root.addChild(light)
                installNightLayer(in: root)
                if let layers = state.centerLayers {
                    root.addChild(layers.day)
                    root.addChild(layers.night)
                    centerDayParkFixtures = ["CenterParkGlobes", "CenterParkPosts"].compactMap {
                        layers.day.findEntity(named: $0)
                    }
                    installLights(layers.fixtures, isCenter: true, in: root)
                }
                if let quarter = state.mirQuarterLayers {
                    root.addChild(quarter.geometry)
                    root.addChild(quarter.night)
                }
                if let gate = state.gateLayer { root.addChild(gate) }
                if SceneAtmosphere.isEnabled { installApproachLights(in: root) }
                if let landscape = state.landscapeLayer { root.addChild(landscape) }
                if let layers = state.streetLayers {
                    root.addChild(layers.day)
                    root.addChild(layers.night)
                    #if DEBUG
                    if state.arguments.contains("-qa-streets-frames") {
                        streetDayProbe = LayerRenderProbe(layers.day)
                        streetNightProbe = LayerRenderProbe(layers.night)
                    }
                    #endif
                }
                if let layers = state.parkLayers {
                    root.addChild(layers.park)
                    root.addChild(layers.night)
                    if pondRenderer != nil || usesStaticPond {
                        layers.night.findEntity(named: "ParkReflections")?.isEnabled = false
                    }
                    let bounds = layers.park.visualBounds(relativeTo: nil)
                    terrainCorners += boxCorners(minimum: bounds.min, maximum: bounds.max)
                }
                view.scene.addAnchor(root)
                if let horizon = state.horizonLayer {
                    view.scene.addAnchor(horizon.anchor)
                    camera.camera.far = max(camera.camera.far, horizon.maximumDrawDistance)
                }
                mounted = true
                if state.profiling { SceneProfile.mounted(state.sceneSource) }
                Task { @MainActor in state.updateSceneMount(true, generation: generation) }
                let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
                pan.maximumNumberOfTouches = 1
                view.addGestureRecognizer(pan)
                if state.mapFootprint != nil {
                    view.addGestureRecognizer(OverviewPan(touches: 2, canStart: { [weak self] point in
                        self?.canTranslateMap(at: point) ?? false
                    }, move: { [weak self] delta in self?.translateMap(by: delta) }))
                }
                if !state.usesCenterExperience { connectPinch(to: view) }
                subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                    guard let self, let view = self.view else { return }
                    if self.lastSize != view.bounds.size { self.lastSize = view.bounds.size; self.updateCamera() }
                    if !view.isHidden {
                        self.stepLightBudget(delta: Float(event.deltaTime))
                        self.pondRenderer?.step(delta: event.deltaTime, animated: self.parkMotionActive)
                        self.stepParkMotion(event.deltaTime)
                    }
                    self.project()
                }
                updateCamera()
            } catch {
                Task { @MainActor in
                    if state.sceneGeneration == generation { state.closeScene(error: error.localizedDescription) }
                }
            }
        }
        private func installPrototype(_ data: SceneData, in root: AnchorEntity) throws {
            for layer in data.meshes {
                var mesh = MeshDescriptor(name: layer.id)
                mesh.positions = MeshBuffers.Positions(layer.positions.map { SIMD3($0[0], $0[1], $0[2]) })
                mesh.primitives = .triangles(layer.triangles)
                let resource = try MeshResource.generate(from: [mesh])
                let material = SimpleMaterial(color: UIColor(red: CGFloat(layer.color[0]), green: CGFloat(layer.color[1]), blue: CGFloat(layer.color[2]), alpha: 1), roughness: 0.9, isMetallic: false)
                let entity = ModelEntity(mesh: resource, materials: [material])
                entity.name = layer.id
                root.addChild(entity)
            }
            // Keep the map surface legible at every azimuth, including the sun's reflection angle.
            let groundMaterial = UnlitMaterial(color: UIColor(red: 0.37, green: 0.47, blue: 0.31, alpha: 1))
            let ground = ModelEntity(
                mesh: .generatePlane(width: 1600, depth: 1600),
                materials: [groundMaterial]
            )
            ground.position.y = -0.05
            root.addChild(ground)
            let controls = try JSONDecoder().decode(AlignmentData.self, from: PackageReader.data("alignment", ext: "json"))
            for point in controls.points {
                let entity = Entity()
                entity.name = point.proposedModelNode
                entity.position = SIMD3(Float(point.expectedSceneXZ[0]), 0, Float(point.expectedSceneXZ[1]))
                root.addChild(entity)
            }
            for place in state.catalogue?.places ?? [] {
                if state.arguments.contains("-qa-missing-anchor") && place.id == "poi.mir.001" { continue }
                let anchor = Entity()
                anchor.name = "place_" + place.id.replacingOccurrences(of: ".", with: "_")
                let coordinate = place.position.sceneXZ
                anchor.position = SIMD3(Float(coordinate.x), place.category == nil ? 36 : 6, Float(coordinate.y))
                root.addChild(anchor)
                markerAnchors[place.id] = anchor
            }
        }

        private func installBlender(_ model: Entity, in root: AnchorEntity) throws {
            let alignment = try JSONDecoder().decode(AlignmentData.self, from: PackageReader.data("alignment", ext: "json"))
            for control in alignment.points {
                guard let anchor = model.findEntity(named: control.proposedModelNode) else {
                    throw ContentFailure(code: "USDZ_CONTROL_\(control.id)")
                }
                let point = anchor.position(relativeTo: nil)
                let expected = control.expectedSceneXZ
                guard abs(point.x - Float(expected[0])) < 0.02,
                      abs(point.z - Float(expected[1])) < 0.02 else {
                    throw ContentFailure(code: "USDZ_ALIGNMENT_\(control.id)")
                }
            }

            let anchors: [String: (name: String, height: Float)] = [
                "story.mir.castle": ("anchor_mir_castle", 31),
                "poi.mir.001": ("anchor_mir_001", 0),
                "poi.mir.004": ("anchor_mir_004", 0)
            ]
            for place in state.catalogue?.places ?? [] {
                if state.arguments.contains("-qa-missing-anchor"), place.id == "poi.mir.001" { continue }
                guard let spec = anchors[place.id] else {
                    if state.usesPilotCatalogue, !state.arguments.contains("-qa-candidates") {
                        let coordinate = place.position.sceneXZ
                        let marker = Entity()
                        marker.position = SIMD3(Float(coordinate.x), 0, Float(coordinate.y))
                        root.addChild(marker)
                        markerAnchors[place.id] = marker
                    }
                    continue
                }
                guard let anchor = model.findEntity(named: spec.name) else { continue }
                let point = anchor.position(relativeTo: nil)
                let expected = place.position.sceneXZ
                guard abs(point.y - spec.height) < 0.02,
                      abs(point.x - Float(expected.x)) < 0.02,
                      abs(point.z - Float(expected.y)) < 0.02 else {
                    throw ContentFailure(code: "USDZ_POI_\(place.id)")
                }
                markerAnchors[place.id] = anchor
            }
            root.addChild(model)
            MirCastleMaterials.setCastleTwoSided(in: model)
            if state.usesMirQuarter { westCastleSurfaces = MirCastleMaterials.exteriorSurfaces(in: model) }
            castleCorners = boundsOfCastle(in: model)
            if state.usesCenterExperience {
                let bounds = model.visualBounds(relativeTo: nil)
                terrainCorners = boxCorners(minimum: bounds.min, maximum: bounds.max)
            }
            if state.usesParkExperience {
                if let assets = state.pondAssets {
                    if usesStaticPond {
                        // CoreRE's dynamic material pipeline is unstable on the iOS 18 simulator.
                        root.addChild(assets.root)
                    } else {
                        do {
                            pondRenderer = try MirPondRenderer(assets: assets)
                            root.addChild(assets.root)
                        } catch {
                            lightLogger.error("Pond renderer: \(error.localizedDescription, privacy: .public)")
                            #if VIEZA_SCENE_REFINEMENT
                            root.addChild(assets.root)
                            #endif
                        }
                    }
                }
                parkMotion = MirParkMotion(model: model, root: root, review: state.arguments.contains("-qa-park-motion"),
                                           legacyRipples: pondRenderer == nil && !usesStaticPond)
            }
            if state.sceneSource.usesExpandedOrbit {
                try configureExpandedCityOrbit(in: model)
            }
            #if DEBUG
            if state.arguments.contains("-qa-art-probe") || state.arguments.contains("-qa-night-probe") {
                renderProbe = SceneRenderProbe(model: model)
            }
            #endif
        }

        private func boundsOfCastle(in model: Entity) -> [SIMD3<Float>] {
            // The mobile USDZ batches the castle by material and retains the two surveyed towers.
            let parts = model.children.filter(MirCastleMaterials.isCastlePart)
            guard let first = parts.first else {
                for child in model.children {
                    let corners = boundsOfCastle(in: child)
                    if !corners.isEmpty { return corners }
                }
                return []
            }
            let initial = first.visualBounds(relativeTo: nil)
            var minimum = initial.min
            var maximum = initial.max
            for part in parts.dropFirst() {
                let bound = part.visualBounds(relativeTo: nil)
                minimum = simd_min(minimum, bound.min)
                maximum = simd_max(maximum, bound.max)
            }
            return boxCorners(minimum: minimum, maximum: maximum)
        }

        private func configureExpandedCityOrbit(in model: Entity) throws {
            var market: [SIMD3<Float>] = []
            var castleApproach = castleCorners
            func collect(_ entity: Entity) {
                let name = entity.name.lowercased()
                if entity.components[ModelComponent.self] != nil {
                    if name.hasPrefix("mesh_market_town_") {
                        let box = entity.visualBounds(relativeTo: nil)
                        market += boxCorners(minimum: box.min, maximum: box.max)
                    } else if name.hasPrefix("mesh_city_and_west_frontages_")
                        || name.hasPrefix("mesh_05_neighbourhood_city_") {
                        let box = entity.visualBounds(relativeTo: nil)
                        castleApproach += boxCorners(minimum: box.min, maximum: box.max)
                    }
                }
                for child in entity.children { collect(child) }
            }
            collect(model)
            guard !market.isEmpty, !castleCorners.isEmpty, castleApproach.count > castleCorners.count,
                  let near = CityOrbitFraming.Region(points: castleApproach),
                  let overview = CityOrbitFraming.Region(points: castleApproach + market) else {
                throw ContentFailure(code: "USDZ_CITY_BOUNDS")
            }
            expandedCityOrbit = CityOrbitFraming(overview: overview, near: near, castleCorners: castleCorners)
            camera.camera.far = max(camera.camera.far, 4 * overview.distance)
        }

        private func boxCorners(minimum: SIMD3<Float>, maximum: SIMD3<Float>) -> [SIMD3<Float>] {
            [minimum.x, maximum.x].flatMap { x in
                [minimum.y, maximum.y].flatMap { y in
                    [minimum.z, maximum.z].map { z in SIMD3(x, y, z) }
                }
            }
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            guard !state.isGuidedMap, !gesturesBlocked else { return }
            let translation = gesture.translation(in: view)
            if let viewpoint = state.cityViewpoint {
                guard state.usesCenterExperience, viewpoint.allowsStreetGestures else { return }
                state.streetCameraYaw += Float(translation.x) * 0.005
            } else {
                state.azimuth += Float(translation.x) * 0.007
            }
            gesture.setTranslation(.zero, in: view)
            updateCamera()
        }
        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.state == .began || gesture.state == .changed else { return }
            if MapInteraction.allowsFreePan, state.cityViewpoint == nil,
               (state.mapTarget != nil || state.mapFocusID != nil), let mapOrbit {
                state.mapDistance = min(1_400, max(30, mapOrbit.distance / Float(gesture.scale)))
            } else if state.cityViewpoint == nil {
                state.distance = min(1000, max(210, state.distance / Float(gesture.scale)))
            } else {
                state.streetCameraScale = min(4.1, max(0.40, state.streetCameraScale / Float(gesture.scale)))
            }
            gesture.scale = 1
            updateCamera()
        }

        private func canTranslateMap(at point: CGPoint) -> Bool {
            guard let view, !view.isHidden, !gesturesBlocked, !state.isGuidedMap,
                  state.cityViewpoint == nil, state.mapFootprint != nil else { return false }
            return view.bounds.contains(point)
        }

        private func translateMap(by delta: CGPoint) {
            guard let view, let orbit = mapOrbit, let footprint = state.mapFootprint, !gesturesBlocked,
                  state.cityViewpoint == nil, !state.isGuidedMap,
                  let displacement = MapFootprint.mirroredMovement(delta, in: view.bounds.size,
                      camera: camera.transformMatrix(relativeTo: nil), horizontalFOV: camera.camera.fieldOfViewInDegrees,
                      height: orbit.target.y) else { return }
            let start = SIMD2(orbit.target.x, orbit.target.z)
            let target = footprint.moving(from: start, toward: start + displacement)
            guard target != start else { return }
            state.panMap(to: SIMD3(target.x, orbit.target.y, target.y), distance: orbit.distance)
            updateCamera()
        }

        func connectPinch(to surface: UIView?) {
            guard scenePinch.view !== surface else { return }
            scenePinch.view?.removeGestureRecognizer(scenePinch)
            surface?.addGestureRecognizer(scenePinch)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view, !view.isHidden, !gesturesBlocked else { return false }
            let allowsZoom = state.cityViewpoint == nil
                || (state.usesCenterExperience && state.cityViewpoint?.allowsStreetGestures == true)
            return allowsZoom && view.bounds.contains(gestureRecognizer.location(in: view))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            state.usesCenterExperience
        }
        func updateCamera(streetScale: Float? = nil, galleryProgress: Float? = nil) {
            updateArtLighting()
            if let walk = state.walk, walk.followsTerrain, let index = state.walkStepIndex {
                walkingRibbon.update(walk, index: index)
            } else {
                walkingRibbon.hide()
            }
            if let guided = guidedCamera {
                camera.camera.fieldOfViewInDegrees = guided.fov
                camera.look(at: guided.target, from: guided.eye, relativeTo: nil)
                updatePondReflection(from: guided.eye)
                parkMotion?.updateCamera(eye: guided.eye, phase: state.timeOfDay)
                pondRenderer?.updateCamera(eye: guided.eye, phase: state.timeOfDay)
                selectLocalLights(from: guided.eye)
                state.atmosphere.cameraMoved(eye: guided.eye, toward: guided.target,
                                            allowsTraffic: SceneAtmosphere.isEnabled)
                project()
                return
            }
            if let viewpoint = state.cityViewpoint {
                let pose = viewpoint.camera
                var eye = pose.eye
                var target = pose.target
                var fov = pose.horizontalFOV
                if viewpoint == .mirumApproach, let progress = galleryProgress ?? state.reviewGalleryProgress {
                    let end = CityViewpoint.mirumThreshold.camera
                    eye += (end.eye - eye) * progress
                    target += (end.target - target) * progress
                    fov += (end.horizontalFOV - fov) * progress
                } else if state.usesCenterExperience, viewpoint.allowsStreetGestures {
                    eye = target + (eye - target) * (streetScale ?? state.streetCameraScale)
                    eye.y = max(1.6, eye.y)
                    let yaw = simd_quatf(angle: state.streetCameraYaw, axis: SIMD3<Float>(0, 1, 0))
                    target = eye + yaw.act(target - eye)
                }
                camera.camera.fieldOfViewInDegrees = fov
                camera.look(at: target, from: eye, relativeTo: nil)
                updatePondReflection(from: eye)
                parkMotion?.updateCamera(eye: eye, phase: state.timeOfDay)
                pondRenderer?.updateCamera(eye: eye, phase: state.timeOfDay)
                selectLocalLights(from: eye)
                if state.usesCenterExperience {
                    state.atmosphere.cameraMoved(eye: eye, toward: target, allowsTraffic: viewpoint.allowsStreetGestures)
                }
                project()
                return
            }
            camera.camera.fieldOfViewInDegrees = CityOrbitFraming.horizontalFOV
            let a = state.azimuth
            let orbit: (target: SIMD3<Float>, distance: Float)
            if let pivot = state.mapTarget, let distance = state.mapDistance {
                orbit = (pivot, distance)
            } else if let place = state.focusedMapPlace, let anchor = markerAnchors[place.id] {
                let castle = place.id == "story.mir.castle"
                let target = castle ? CityViewpoint.castleCenter : anchor.position(relativeTo: nil)
                let focusDistance: Float = castle ? 235 : 105
                let scale = MapInteraction.allowsFreePan ? 1 : state.distance / 650
                orbit = (target, state.mapDistance ?? focusDistance * scale)
            } else if let expandedCityOrbit {
                // Favour the distant castle at the default west overview. Explicit close and wide presets retain their scale.
                let overviewScale: Float = state.distance < 650
                    ? max(0, (state.distance - 550) / 100)
                    : max(0, (950 - state.distance) / 300)
                let viewport = view?.bounds.size ?? .zero
                let aspect = viewport.height / max(1, viewport.width)
                let approach = Float(60 + min(16, max(0, aspect - 1.7) * 35))
                let nominal = state.distance - approach * state.westOverviewWeight * overviewScale
                orbit = expandedCityOrbit.camera(at: nominal, azimuth: a, viewport: viewport)
            } else {
                let townCenter = SIMD3<Float>(-65, 0, -5)
                // Below the town's near preset, keep the castle inside the portrait viewport.
                let focus = castleCorners.isEmpty ? 0 : max(0, min(1, (350 - state.distance) / 140))
                orbit = (townCenter + (CityViewpoint.castleCenter - townCenter) * focus, state.distance)
            }
            let (target, d) = orbit
            mapOrbit = orbit
            let from = target + d * CityOrbitFraming.direction(azimuth: a)
            camera.look(at: target, from: from, relativeTo: nil)
            updatePondReflection(from: from)
            parkMotion?.updateCamera(eye: from, phase: state.timeOfDay)
            pondRenderer?.updateCamera(eye: from, phase: state.timeOfDay)
            selectLocalLights(from: from)
            if state.usesCenterExperience {
                state.atmosphere.cameraMoved(eye: from, toward: target, allowsTraffic: true)
            }
            project()
        }

        private var guidedCamera: (target: SIMD3<Float>, eye: SIMD3<Float>, fov: Float)? {
            if let id = state.cafePreviewID,
               let marker = markerAnchors[id] {
                let target = marker.position(relativeTo: nil)
                return (target, target + SIMD3(-22, 72, 54), 48)
            }
            guard let walk = state.walk, let step = state.walkStep else { return nil }
            if let pose = step.camera {
                return (pose.targetPosition, pose.eyePosition, pose.horizontalFOV)
            }
            if step.pointIndex == 0 || step.pointIndex == walk.points.count - 1 {
                let pose = step.pointIndex == 0 ? walk.overviewCamera : walk.arrivalCamera
                return (pose.targetPosition, pose.eyePosition, pose.horizontalFOV)
            }
            let current = walk.points[step.pointIndex].scenePosition
            let next = walk.points[step.pointIndex + 1].scenePosition
            let direction = simd_normalize(SIMD3(next.x - current.x, 0, next.z - current.z))
            let side = SIMD3(direction.z, 0, -direction.x)
            let target = current + direction * 7
            let eye = current - direction * 25 + side * 11 + SIMD3(0, 28, 0)
            return (target, eye, 60)
        }

        private func updateArtLighting() {
            guard state.sceneSource == .artCity, let view else { return }
            let phase = state.timeOfDay
            let changedPhase = appliedTimeOfDay != phase
            if changedPhase {
                appliedTimeOfDay = phase
                state.horizonLayer?.update(phase: phase)
                if phase != .day, skyEnvironments[phase] == nil {
                    skyEnvironments[phase] = MirSky.environment(for: phase, brighterNight: state.usesCenterExperience,
                                                                park: state.usesParkExperience)
                }
                if let sky = skyEnvironments[phase] {
                    view.environment.background = .skybox(sky)
                } else {
                    view.environment.background = .color(phase.background)
                }
                view.environment.lighting.resource = skyEnvironments[phase]
                view.environment.lighting.intensityExponent = phase == .night && state.usesCenterExperience ? 0.18 : phase.skyIntensity
                switch phase {
                case .day:
                    light.light.intensity = 2600
                    light.light.color = .white
                    light.look(at: .zero, from: [-200, 400, 200], relativeTo: nil)
                case .sunset:
                    light.light.intensity = state.usesParkExperience ? 1530 : 1680
                    light.light.color = UIColor(red: 1, green: 0.82, blue: 0.65, alpha: 1)
                    light.look(at: .zero, from: [-410, 66, -125], relativeTo: nil)
                case .night:
                    light.light.intensity = state.usesCenterExperience ? 285 : 120
                    light.light.color = UIColor(red: 0.57, green: 0.69, blue: 1, alpha: 1)
                    light.look(at: .zero, from: [120, 340, -190], relativeTo: nil)
                }
                updateNightLayer(phase)
                if let centerNight = state.centerLayers?.night {
                    centerNight.isEnabled = phase != .day
                    centerNight.components.set(OpacityComponent(opacity: phase == .sunset ? 0.35 : 1))
                    for fixture in centerDayParkFixtures { fixture.isEnabled = phase == .day }
                }
                if let quarterNight = state.mirQuarterLayers?.night {
                    quarterNight.isEnabled = phase != .day
                    quarterNight.components.set(OpacityComponent(opacity: phase == .sunset ? 0.35 : 1))
                }
                if let streetNight = state.streetLayers?.night {
                    streetNight.isEnabled = phase != .day
                    streetNight.components.set(OpacityComponent(opacity: phase == .sunset ? 0.35 : 1))
                }
                if let parkNight = state.parkLayers?.night {
                    parkNight.isEnabled = phase != .day
                    parkNight.components.set(OpacityComponent(opacity: phase == .sunset ? 0.36 : 1))
                }
            }
            if state.usesMirQuarter {
                let west = phase == .night ? state.westOverviewWeight : 0
                let amount = (west * 16).rounded() / 16
                if amount != westCastleAmount {
                    westCastleAmount = amount
                    for surface in westCastleSurfaces { surface.applyNightFill(amount) }
                }
            }
            // The wide orbit keeps the review light. A single shadow map is
            // reserved for the close cameras, where contact shadows are legible.
            let usesShadows = phase != .night && state.cityViewpoint != nil
                && !state.arguments.contains("-qa-art-baseline-light")
            guard changedPhase || usesDetailShadows != usesShadows else { return }
            usesDetailShadows = usesShadows
            light.shadow = usesShadows
                ? DirectionalLightComponent.Shadow(shadowProjection: .automatic(maximumDistance: 420), depthBias: 1)
                : (phase == .night ? nil : reviewShadow)
        }

        func setParkMotionActive(_ enabled: Bool) {
            guard let parkMotion else { return }
            #if DEBUG
            let running = enabled && !state.arguments.contains("-qa-park-reduced")
            #else
            let running = enabled
            #endif
            guard running != parkMotionActive else { return }
            parkMotionActive = running
            if !running { parkMotion.pause() }
            reportParkMotion()
        }

        private func stepParkMotion(_ delta: TimeInterval) {
            guard let parkMotion else { return }
            if parkMotionActive { parkMotion.step(delta) }
            #if DEBUG
            guard state.arguments.contains("-qa-park-motion") else { return }
            motionReportInterval += delta
            if motionReportInterval >= 0.28 {
                motionReportInterval = 0
                reportParkMotion()
            }
            #endif
        }

        private func reportParkMotion() {
            #if DEBUG
            guard let parkMotion, state.arguments.contains("-qa-park-motion") else { return }
            let steps = pondRenderer?.framesRendered ?? parkMotion.framesRendered
            let water = pondRenderer == nil ? parkMotion.pondCount : 1
            let renderer = pondRenderer.map { pond in
                pond.hasRendered ? "pond23,gpu:\(Int((pond.gpuMilliseconds * 10).rounded()))" : "pond-pending"
            } ?? "legacy"
            let value = "|park,water:\(water),steps:\(steps),birds:\(parkMotion.birdsVisible),active:\(parkMotionActive),\(renderer)"
            guard state.parkMotionMeasurement != value else { return }
            Task { @MainActor [weak self] in
                guard let self, self.state.sceneGeneration == self.generation else { return }
                self.state.parkMotionMeasurement = value
            }
            #endif
        }

        private func installNightLayer(in root: AnchorEntity) {
            guard let lighting = state.nightLighting else { return }
            func collect(_ entity: Entity) {
                if entity.name == "PondReflection" {
                    pondReflection = entity
                    entity.isEnabled = false
                    return
                }
                if let component = entity.components[ModelComponent.self] {
                    overlayMeshes.append((entity, component.materials))
                }
                for child in entity.children { collect(child) }
            }
            collect(lighting.overlay)
            root.addChild(lighting.overlay)
            installLights(lighting.fixtures, isCenter: false, in: root)
        }

        private func installLights(_ fixtures: [NightSceneLighting.Fixture], isCenter: Bool, in root: AnchorEntity) {
            for fixture in fixtures {
                let spot = fixture.makeLight()
                spot.isEnabled = false
                root.addChild(spot)
                localLights.append(LocalLight(light: spot, lumens: fixture.intensityLumens,
                                              position: spot.position(relativeTo: nil), isCenter: isCenter))
            }
        }

        private func installApproachLights(in root: AnchorEntity) {
            let fixtures: [NightSceneLighting.Fixture] = [
                .init(id: "Pond shoreline", position: [-34, 5, 72], target: [-3, 0, 46],
                      colorSRGB: [1, 0.8, 0.60], intensityLumens: 12600, radiusMetres: 58,
                      innerAngleDegrees: 28, outerAngleDegrees: 54),
                .init(id: "Entry path", position: [-70, 5, 0], target: [-44, 1, -13],
                      colorSRGB: [1, 0.76, 0.50], intensityLumens: 14200, radiusMetres: 50,
                      innerAngleDegrees: 25, outerAngleDegrees: 53),
                .init(id: "Gate passage", position: [-32, 4, -24], target: [-18, 1.6, -18],
                      colorSRGB: [1, 0.83, 0.60], intensityLumens: 7200, radiusMetres: 27,
                      innerAngleDegrees: 20, outerAngleDegrees: 47),
            ]
            installLights(fixtures, isCenter: false, in: root)
        }

        private var sunsetFixtureGain: Float { SceneAtmosphere.isEnabled ? 0.29 : 0.07 }

        private func updateNightLayer(_ phase: MirTimeOfDay) {
            state.nightLighting?.overlay.isEnabled = phase != .day
            if state.centerLayers == nil {
                for entry in localLights {
                    entry.light.isEnabled = phase != .day
                    entry.light.light.intensity = entry.lumens * (phase == .sunset ? sunsetFixtureGain : 1)
                }
            } else if phase == .day {
                desiredLights.removeAll()
                lightSelectionEye = nil
                lightTransitionPending = false
                for index in localLights.indices {
                    localLights[index].gain = 0
                    localLights[index].light.isEnabled = false
                }
            } else {
                lightTransitionPending = true
            }
            guard phase != .day else { return }
            for mesh in overlayMeshes {
                guard var component = mesh.entity.components[ModelComponent.self] else { continue }
                component.materials = mesh.materials.map { original in
                    guard var pbr = original as? PhysicallyBasedMaterial, phase == .sunset else { return original }
                    pbr.emissiveIntensity *= SceneAtmosphere.isEnabled ? 0.33 : 0.15
                    return pbr
                }
                mesh.entity.components.set(component)
            }
        }

        private func selectLocalLights(from eye: SIMD3<Float>) {
            guard state.centerLayers != nil, state.timeOfDay != .day else { return }
            if let previous = lightSelectionEye, simd_distance_squared(eye, previous) < 12 * 12 { return }
            lightSelectionEye = eye
            // A small retain margin prevents toggling at a tie on slow pans.
            let ranked = localLights.indices.map { index in
                simd_distance(localLights[index].position, eye) - (desiredLights.contains(index) ? 8 : 0)
            }
            let nearest = ranked.indices.sorted {
                ranked[$0] == ranked[$1] ? $0 < $1 : ranked[$0] < ranked[$1]
            }.prefix(Self.spotlightLimit)
            let selection = Set(nearest)
            if desiredLights != selection {
                desiredLights = selection
                lightTransitionPending = true
            }
        }


        private func stepLightBudget(delta: Float) {
            guard lightTransitionPending else { return }
            let step = min(1, max(0, delta) / 0.32)
            let phaseScale: Float = state.timeOfDay == .sunset ? sunsetFixtureGain : 1
            for index in localLights.indices where !desiredLights.contains(index) && localLights[index].gain > 0 {
                let entry = localLights[index]
                let gain = max(0, entry.gain - step)
                localLights[index].gain = gain
                entry.light.light.intensity = entry.lumens * gain * phaseScale
                entry.light.isEnabled = gain > 0
            }
            var active = localLights.filter { $0.light.isEnabled }.count
            for index in desiredLights.sorted() where active <= Self.spotlightLimit {
                let entry = localLights[index]
                if entry.gain == 0 {
                    guard active < Self.spotlightLimit else { continue }
                    active += 1
                }
                let gain = min(1, entry.gain + step)
                localLights[index].gain = gain
                entry.light.light.intensity = entry.lumens * gain * phaseScale
                entry.light.isEnabled = gain > 0
            }
            lightTransitionPending = localLights.indices.contains { index in
                localLights[index].gain != (desiredLights.contains(index) ? 1 : 0)
            }
            if !lightTransitionPending, state.arguments.contains("-qa-atmosphere") {
                let center = localLights.filter { $0.isCenter && $0.light.isEnabled }.count
                lightLogger.info("local budget active=\(active) center=\(center)")
            }
        }

        private func updatePondReflection(from eye: SIMD3<Float>) {
            guard pondRenderer == nil, !usesStaticPond, let pondReflection else { return }
            var opacity: Float = 0
            if state.timeOfDay == .night {
                // Match the authored reflection near the southern shore and at low elevation.
                let offset = eye - SIMD3<Float>(20, 0, 75)
                let horizontal = SIMD2(offset.x, offset.z)
                let distance = max(1, simd_length(horizontal))
                let south = simd_normalize(SIMD2<Float>(35, 75))
                let alignment = simd_dot(horizontal / distance, south)
                let elevation = abs(offset.y) / distance
                opacity = simd_smoothstep(0.45, 0.93, alignment)
                    * (1 - simd_smoothstep(0.20, 0.43, elevation))
            }
            guard opacity != pondReflectionOpacity else { return }
            pondReflectionOpacity = opacity
            pondReflection.isEnabled = opacity > 0
            if opacity > 0 {
                pondReflection.components.set(OpacityComponent(opacity: opacity))
            }
        }

        func project() {
            guard let view, view.bounds.width > 0 else { return }
            // RealityKit can publish the world transform after the orbit state changes.
            // Cache the actual transform so the following frame can refresh the projection.
            let input = ProjectionInput(cameraTransform: camera.transformMatrix(relativeTo: nil),
                                        size: view.bounds.size, fov: camera.camera.fieldOfViewInDegrees,
                                        markerIDs: places.map(\.id), walkVisible: state.walkStepIndex != nil,
                                        timeOfDay: state.timeOfDay,
                                        cloudsRequested: state.usesCenterExperience && state.cityViewpoint == nil && state.distance > 650)
            guard previousProjection != input else { return }
            previousProjection = input
            let toCamera = simd_inverse(input.cameraTransform)
            func screenPoint(_ point: SIMD3<Float>) -> CGPoint? {
                SceneProjection.point(world: point, worldToCamera: toCamera, horizontalFOV: input.fov, size: input.size)
            }

            var result: [String: CGPoint] = [:]
            for place in places {
                guard let anchor = markerAnchors[place.id], anchor.parent != nil else { continue }
                if let screen = screenPoint(anchor.position(relativeTo: nil)),
                   view.bounds.insetBy(dx: 24, dy: 70).contains(screen) {
                    result[place.id] = screen
                }
            }
            let castle = screenBounds(castleCorners.compactMap(screenPoint))
            let walkProjection: [CGPoint?]
            if input.walkVisible, let walk = state.walk {
                if walk.followsTerrain {
                    walkProjection = [walk.points.first, walk.points.last].map { point in
                        point.flatMap { screenPoint($0.scenePosition) }
                    }
                } else {
                    walkProjection = walk.points.map { screenPoint($0.scenePosition) }
                }
            } else {
                walkProjection = []
            }
            let cloudCeiling = input.cloudsRequested
                ? terrainCorners.compactMap(screenPoint).map(\.y).min() ?? 0 : 0
            #if DEBUG
            let needsRenderProbe = renderProbe != nil
            #else
            let needsRenderProbe = false
            #endif
            guard state.projected != result || state.castleProjection != castle
                    || state.cloudCeiling != cloudCeiling || state.walkProjection != walkProjection
                    || needsRenderProbe else { return }
            Task { @MainActor [weak self] in
                guard let self, self.state.sceneGeneration == self.generation,
                      self.previousProjection == input else { return }
                if self.state.projected != result { self.state.projected = result }
                if self.state.castleProjection != castle { self.state.castleProjection = castle }
                if self.state.walkProjection != walkProjection { self.state.walkProjection = walkProjection }
                if self.state.cloudCeiling != cloudCeiling { self.state.cloudCeiling = cloudCeiling }
                #if DEBUG
                if self.state.arguments.contains("-qa-city-overview"),
                   let castle, let city = self.screenBounds(CityOrbitFraming.marketCorners.compactMap(screenPoint)),
                   let previous = self.previousOverviewCastle(size: input.size) {
                    let values = [castle.minX, castle.minY, castle.width, castle.height,
                                  city.minX, city.minY, city.width, city.height, previous.width, previous.height]
                    self.state.overviewMeasurement = values.map { String(Double($0)) }.joined(separator: ",")
                }
                if let probe = self.renderProbe, let view = self.view {
                    let snapshot = probe.snapshot(
                        transform: input.cameraTransform, viewport: input.size, fov: input.fov,
                        lightIntensity: self.light.light.intensity, shadow: self.light.shadow,
                        hasEnvironment: view.environment.lighting.resource != nil)
                    if self.state.arguments.contains("-qa-night-probe") {
                        let lights = self.localLights.filter { $0.light.isEnabled }.count
                        let reflection = Int((self.pondReflectionOpacity * 100).rounded())
                        var measurement = snapshot + "|\(input.timeOfDay.rawValue),\(lights),\(reflection)"
                        if self.state.arguments.contains("-qa-horizon"), let horizon = self.state.horizonLayer {
                            measurement += "|horizon,\(horizon.meshCount)"
                        }
                        if self.state.usesCenterExperience && self.state.arguments.contains("-qa-atmosphere") {
                            measurement += "|center,cloud:\(Int(cloudCeiling)),traffic:\(self.state.atmosphere.nearTraffic)"
                        }
                        if self.state.arguments.contains("-qa-streets-frames") {
                            let day = self.streetDayProbe?.meshes ?? 0
                            let night = self.streetNightProbe?.meshes ?? 0
                            let emission = self.streetNightProbe?.emissive ?? 0
                            let soft = self.streetNightProbe?.softAlpha ?? 0
                            let texture = self.streetDayProbe?.baseColor ?? 0
                            let visible = self.state.streetLayers?.night.isEnabled == true
                            measurement += "|streets,\(day),\(night),\(emission),\(soft),\(texture),\(visible)"
                        }
                        self.state.overviewMeasurement = measurement
                    } else {
                        self.state.overviewMeasurement = snapshot
                    }
                }
                #endif
            }
        }

        private func screenBounds(_ points: [CGPoint]) -> CGRect? {
            guard let first = points.first else { return nil }
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { rect, point in
                rect.union(CGRect(origin: point, size: .zero))
            }
        }

        #if DEBUG
        private func previousOverviewCastle(size: CGSize) -> CGRect? {
            guard let old = expandedCityOrbit?.overview else { return nil }
            let azimuth = state.azimuth
            let direction = CityOrbitFraming.direction(azimuth: azimuth)
            let right = SIMD3(cos(azimuth), 0, -sin(azimuth))
            let up = simd_cross(direction, right)
            let eye = old.center + old.distance * direction
            let camera = simd_float4x4(columns: (SIMD4(right, 0), SIMD4(up, 0), SIMD4(direction, 0), SIMD4(eye, 1)))
            let toCamera = simd_inverse(camera)
            return screenBounds(castleCorners.compactMap {
                SceneProjection.point(world: $0, worldToCamera: toCamera,
                                      horizontalFOV: CityOrbitFraming.horizontalFOV, size: size)
            })
        }
        #endif
    }
}
