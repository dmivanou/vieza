@preconcurrency import ARKit
import Combine
import Observation
import RealityKit
import UIKit

@MainActor @Observable
final class TabletopSession: NSObject, ARSessionDelegate, UIGestureRecognizerDelegate {
    private(set) var placement = TabletopPlacement()
    private(set) var hasFailed = false
    private(set) var width = TabletopScale.defaultWidth

    @ObservationIgnored private weak var view: ARView?
    @ObservationIgnored private var miniature: TabletopMiniature?
    @ObservationIgnored private var entityAnchor: AnchorEntity?
    @ObservationIgnored private var subscription: Cancellable?
    @ObservationIgnored private var active = false
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private var reduceMotion = false
    @ObservationIgnored private var scanElapsed: TimeInterval = 0
    @ObservationIgnored private var yaw: Float = 0

    func attach(_ view: ARView, miniature: TabletopMiniature) {
        self.view = view
        self.miniature = miniature
        view.environment.background = .cameraFeed()
        view.environment.lighting.resource = MirSky.environment(for: miniature.phase, brighterNight: true, park: true)
        view.environment.lighting.intensityExponent = miniature.phase == .night ? 0.18 : miniature.phase.skyIntensity
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain]
        view.session.delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        let rotation = UIRotationGestureRecognizer(target: self, action: #selector(rotated(_:)))
        pinch.delegate = self
        rotation.delegate = self
        for gesture in [tap, pinch, rotation] { view.addGestureRecognizer(gesture) }
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.update(delta: event.deltaTime)
        }
    }

    func setActive(_ active: Bool, reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        guard active != self.active, let view else { return }
        self.active = active
        if active {
            if !interrupted && !hasFailed { startScanning() }
        } else {
            view.session.pause()
            interrupted = false
            removeAnchor()
            placement.interrupt()
        }
    }

    func stop() {
        active = false
        view?.session.pause()
        view?.session.delegate = nil
        removeAnchor()
        subscription?.cancel()
        subscription = nil
        miniature = nil
        view = nil
    }

    func retry() {
        guard active && !interrupted else { return }
        hasFailed = false
        startScanning()
    }

    func reposition() {
        guard active && !interrupted else { return }
        removeAnchor()
        placement.reset()
        scanElapsed = 1
    }

    func placeAtCenter() {
        guard let view else { return }
        place(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
    }

    func resize(by factor: Float) {
        guard placement.stage == .placed, factor.isFinite, factor > 0 else { return }
        width = TabletopScale.clampedWidth(width * factor)
        miniature?.transform(width: width, yaw: yaw)
    }

    func turn(by angle: Float) {
        guard placement.stage == .placed, angle.isFinite else { return }
        yaw = (yaw + angle).truncatingRemainder(dividingBy: 2 * .pi)
        miniature?.transform(width: width, yaw: yaw)
    }

    private func startScanning() {
        guard let view else { return }
        reposition()
        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravity
        configuration.planeDetection = [.horizontal]
        view.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    private func removeAnchor() {
        if let entityAnchor { view?.scene.removeAnchor(entityAnchor) }
        entityAnchor = nil
    }

    private var trackingNormally: Bool {
        guard let tracking = view?.session.currentFrame?.camera.trackingState,
              case .normal = tracking else { return false }
        return true
    }

    private func horizontalHit(at point: CGPoint) -> ARRaycastResult? {
        view?.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .horizontal)
            .first { ($0.anchor as? ARPlaneAnchor)?.alignment == .horizontal }
    }

    private func place(at point: CGPoint) {
        guard active, !interrupted, !hasFailed, trackingNormally, !placement.hasAnchor,
              let view, let miniature, let hit = horizontalHit(at: point),
              placement.place(tracking: true, horizontalSurface: true) else { return }

        let position = hit.worldTransform.columns.3
        // The hit is measured in gravity-aligned AR world coordinates.
        let entity = AnchorEntity(world: SIMD3(position.x, position.y, position.z))
        miniature.transform(width: width, yaw: yaw)
        entity.addChild(miniature.stage)
        entityAnchor = entity
        view.scene.addAnchor(entity)
    }

    private func update(delta: TimeInterval) {
        guard active, !interrupted, !hasFailed, let view else { return }
        scanElapsed += delta
        if scanElapsed >= 0.12 {
            scanElapsed = 0
            let tracking = trackingNormally
            let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            let found = tracking && !placement.hasAnchor && horizontalHit(at: center) != nil
            var next = placement
            next.observe(tracking: tracking, horizontalSurface: found)
            if next != placement { placement = next }
            if tracking, entityAnchor?.isAnchored == true, let miniature {
                let eye = miniature.model.convert(position: view.cameraTransform.translation, from: nil)
                miniature.pond?.updateCamera(eye: eye, phase: miniature.phase)
            }
        }
        if placement.stage == .placed, entityAnchor?.isAnchored == true, let miniature {
            let animationRange = 0.8 / miniature.scale.scale(for: width)
            miniature.pond?.step(delta: delta, animated: !reduceMotion, animationRange: animationRange)
        }
    }

    @objc private func tapped(_ sender: UITapGestureRecognizer) {
        if let view { place(at: sender.location(in: view)) }
    }

    @objc private func pinched(_ sender: UIPinchGestureRecognizer) {
        guard sender.state == .changed else { return }
        resize(by: Float(sender.scale))
        sender.scale = 1
    }

    @objc private func rotated(_ sender: UIRotationGestureRecognizer) {
        guard sender.state == .changed else { return }
        turn(by: -Float(sender.rotation))
        sender.rotation = 0
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer is UITapGestureRecognizer ? !placement.hasAnchor : placement.stage == .placed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIRotationGestureRecognizer)
            || (gestureRecognizer is UIRotationGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
    }

    nonisolated func sessionWasInterrupted(_ session: ARSession) {
        Task { @MainActor [weak self] in
            guard let self, self.active, self.view?.session === session else { return }
            self.interrupted = true
            self.placement.interrupt()
        }
    }

    nonisolated func sessionInterruptionEnded(_ session: ARSession) {
        Task { @MainActor [weak self] in
            guard let self, self.view?.session === session else { return }
            self.interrupted = false
            if self.active && !self.hasFailed { self.startScanning() }
        }
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.view?.session === session else { return }
            self.hasFailed = true
            self.removeAnchor()
            session.pause()
        }
    }
}
