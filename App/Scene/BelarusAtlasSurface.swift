#if VIEZA_BELARUS_ATLAS
import RealityKit
import SwiftUI
import simd

struct BelarusAtlasSurface: UIViewRepresentable {
    let model: Entity
    let orbit: NesvizhOrbit
    let viewport: CGSize
    let value: String
    var accessibilityID = "destination.atlas"
    var accessibilityName = "Трёхмерная карта Беларуси"

    @MainActor final class Coordinator {
        let camera = PerspectiveCamera()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let coordinator = context.coordinator
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = accessibilityID
        view.accessibilityLabel = accessibilityName
        view.environment.background = .color(UIColor(red: 0.93, green: 0.91, blue: 0.84, alpha: 1))
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableAREnvironmentLighting]

        let root = AnchorEntity(world: .zero)
        root.addChild(model)
        root.addChild(coordinator.camera)
        let sun = DirectionalLight()
        sun.light.intensity = 2_100
        sun.light.color = UIColor(red: 1, green: 0.96, blue: 0.86, alpha: 1)
        sun.look(at: .zero, from: [-4, 8, -3], relativeTo: nil)
        root.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 820
        fill.look(at: .zero, from: [4, 7, 6], relativeTo: nil)
        root.addChild(fill)
        view.scene.addAnchor(root)
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let coordinator = context.coordinator
        let aspect = max(0.2, Float(viewport.width / max(1, viewport.height)))
        let fov = 2 * atan(tan(orbit.horizontalFOV * .pi / 360) / aspect)
        coordinator.camera.camera = .init(near: 0.1, far: 6_000, fieldOfViewInDegrees: fov * 180 / .pi,
                                          fieldOfViewOrientation: .vertical)
        coordinator.camera.transform = Transform(matrix: orbit.transform)
        view.accessibilityValue = value
    }
}

/// Scope navigation to the entire viewport, including the areas beneath SwiftUI markers.
struct BelarusAtlasNavigation: UIGestureRecognizerRepresentable {
    let move: (MapTouchRecognizer.Movement) -> Void

    func makeUIGestureRecognizer(context: Context) -> MapTouchRecognizer {
        let navigation = MapTouchRecognizer()
        navigation.move = move
        return navigation
    }

    func updateUIGestureRecognizer(_ navigation: MapTouchRecognizer, context: Context) {
        navigation.move = move
    }
}
#endif
