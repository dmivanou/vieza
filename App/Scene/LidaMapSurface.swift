#if VIEZA_LIDA
import Combine
import RealityKit
import SwiftUI
import simd

struct LidaMapSurface: UIViewRepresentable {
    let scene: LidaScene
    #if VIEZA_LIDA_LIGHT
    let phase: LidaPhase
    let showsShore: Bool
    #endif
    #if VIEZA_LIDA_CONNECTIONS
    let showsConnections: Bool
    let connectionLeg: Int?
    let grillFocus: Bool
    let showsCourtyard: Bool
    #endif
    let orbit: NesvizhOrbit
    let viewport: CGSize
    let value: String
    let animatesWater: Bool
    let isActive: Bool
    let move: (MapTouchRecognizer.Movement, CGSize) -> Void

    @MainActor final class Coordinator {
        let camera = PerspectiveCamera()
        let navigation = MapTouchRecognizer()
        var updates: Cancellable?
        var water: LakeRenderer?
        var animatesWater = false
        var isActive = true
        var lastPose: Pose?
        #if VIEZA_LIDA_CONNECTIONS
        let connections = RouteRibbon()
        let connectionLegs = [RouteRibbon(), RouteRibbon()]
        #endif
        #if VIEZA_LIDA_LIGHT
        var lights: LidaLighting?
        #endif
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let coordinator = context.coordinator
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "lida.map"
        view.accessibilityLabel = "Карта Лиды"
        view.environment.background = .color(UIColor(red: 0.59, green: 0.64, blue: 0.655, alpha: 1))
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableAREnvironmentLighting]
        let navigation = coordinator.navigation
        navigation.mapSurface = view
        navigation.delegate = navigation
        navigation.cancelsTouchesInView = false
        view.addGestureRecognizer(navigation)

        let root = AnchorEntity(world: .zero)
        root.addChild(scene.model)
        root.addChild(coordinator.camera)
        #if VIEZA_LIDA_CONNECTIONS
        if let connections = scene.connections {
            coordinator.connections.showConnections(connections.segments)
            scene.model.addChild(coordinator.connections.root)
            for (renderer, segments) in zip(coordinator.connectionLegs, connections.legs) {
                renderer.showConnections(segments)
                scene.model.addChild(renderer.root)
            }
        }
        #endif
        let sun = DirectionalLight()
        sun.light.intensity = 2_900
        sun.light.color = UIColor(red: 1, green: 0.92, blue: 0.81, alpha: 1)
        sun.shadow = .init(shadowProjection: .automatic(maximumDistance: 165), depthBias: 1)
        sun.look(at: .zero, from: [-0.70, 0.82, 0.43], relativeTo: nil)
        root.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 420
        fill.light.color = UIColor(red: 0.80, green: 0.91, blue: 1, alpha: 1)
        fill.look(at: .zero, from: [0.70, 0.64, -0.70], relativeTo: nil)
        root.addChild(fill)
        #if VIEZA_LIDA_LIGHT
        if let manifest = scene.lighting {
            let lights = LidaLighting(manifest: manifest, root: root, key: sun, fill: fill)
            #if VIEZA_LIDA_NIGHT
            if let overlay = scene.lightOverlay { lights.attachOverlay(overlay, to: root) }
            #endif
            coordinator.lights = lights
        }
        #endif
        view.scene.addAnchor(root)
        if let surface = scene.model.findEntity(named: "WaterSurface") {
            #if VIEZA_LIDA_LIGHT
            let reflections = !ProcessInfo.processInfo.arguments.contains("--lida-no-reflection")
            #else
            let reflections = true
            #endif
            #if VIEZA_LIDA_SHORE_REVISION
            coordinator.water = try? LakeRenderer(surface: surface, reflectionEnabled: reflections,
                                                  reflectionGeometry: scene.castleRevision?.reflection,
                                                  additionalMasonry: scene.eastWallReflection)
            #elseif VIEZA_LIDA_CASTLE_REVISION
            coordinator.water = try? LakeRenderer(surface: surface, reflectionEnabled: reflections,
                                                  reflectionGeometry: scene.castleRevision?.reflection)
            #else
            coordinator.water = try? LakeRenderer(surface: surface, reflectionEnabled: reflections)
            #endif
        }
        if coordinator.water != nil {
            coordinator.updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak coordinator] event in
                guard let coordinator, coordinator.isActive else { return }
                coordinator.water?.step(event.deltaTime, animated: coordinator.animatesWater)
            }
        }
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let coordinator = context.coordinator
        #if VIEZA_LIDA_COURTYARD_FINISH
        scene.courtyardFinish?.updateLighting(phase: phase, courtyardVisible: showsCourtyard)
        #endif
        #if VIEZA_LIDA_CONNECTIONS
        scene.grillEntranceWash?.isEnabled = phase == .night && grillFocus
        coordinator.connections.root.isEnabled = showsConnections && connectionLeg == nil
        for (index, renderer) in coordinator.connectionLegs.enumerated() {
            renderer.root.isEnabled = showsConnections && index == connectionLeg
            renderer.dimConnection(phase == .night && grillFocus)
        }
        #endif
        let aspect = Float(viewport.width / max(viewport.height, 1))
        let horizontal = orbit.horizontalFOV * .pi / 180
        let vertical = 2 * atan(tan(horizontal / 2) / max(0.2, aspect))
        coordinator.camera.camera = .init(near: 0.08, far: 4_000,
            fieldOfViewInDegrees: vertical * 180 / .pi, fieldOfViewOrientation: .vertical)
        coordinator.camera.transform = Transform(matrix: orbit.transform)
        let pose = Pose(orbit: orbit, aspect: max(0.2, aspect))
        if pose != coordinator.lastPose {
            coordinator.lastPose = pose
            coordinator.water?.setCamera(pose)
        }
        #if VIEZA_LIDA_LIGHT
        #if VIEZA_LIDA_CONNECTIONS
        coordinator.lights?.update(phase, shore: showsShore, orbit: orbit, in: view, water: coordinator.water,
                                   grillFocus: grillFocus)
        #else
        coordinator.lights?.update(phase, shore: showsShore, orbit: orbit, in: view, water: coordinator.water)
        #endif
        coordinator.navigation.isEnabled = !showsShore
        #endif
        coordinator.animatesWater = animatesWater
        coordinator.isActive = isActive
        coordinator.navigation.move = { [weak view] movement in
            if let view { move(movement, view.bounds.size) }
        }
        view.accessibilityValue = value
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        coordinator.updates?.cancel()
        #if VIEZA_LIDA_CONNECTIONS
        coordinator.connections.root.removeFromParent()
        for renderer in coordinator.connectionLegs { renderer.root.removeFromParent() }
        #endif
        coordinator.navigation.move = nil
        view.removeGestureRecognizer(coordinator.navigation)
    }
}

// Camera input for the shared planar lake renderer.
struct Pose: Equatable {
    let eye: SIMD3<Float>
    let target: SIMD3<Float>
    let horizontal: Float
    let aspect: Float

    init(orbit: NesvizhOrbit, aspect: Float) {
        eye = orbit.eye
        target = orbit.target
        horizontal = orbit.horizontalFOV * .pi / 180
        self.aspect = aspect
    }

    func reflectionMatrix(waterHeight: Float) -> simd_float4x4 {
        let e = SIMD3(eye.x, 2 * waterHeight - eye.y, eye.z)
        let t = SIMD3(target.x, 2 * waterHeight - target.y, target.z)
        let back = normalize(e - t)
        let right = normalize(cross([0, -1, 0], back))
        let up = cross(back, right)
        let view = simd_float4x4(rows: [
            .init(right, -dot(right, e)), .init(up, -dot(up, e)), .init(back, -dot(back, e)), [0, 0, 0, 1]
        ])
        let cotangent = 1 / tan(horizontal / 2)
        let near: Float = 0.08
        let far: Float = 4_000
        let projection = simd_float4x4(columns: (
            [cotangent, 0, 0, 0], [0, aspect * cotangent, 0, 0],
            [0, 0, far / (near - far), -1], [0, 0, far * near / (near - far), 0]
        ))
        return projection * view
    }
}
#endif
