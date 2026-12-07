import Observation
import RealityKit
import SwiftUI
import UIKit

@MainActor @Observable
final class ViewerModel {
    var data: SceneData?
    var error: String?
    var waterError: String?
    var loaded = false

    func loadData() {
        do {
            data = try JSONDecoder().decode(SceneData.self, from: Data(contentsOf: ViewerError.file("coordinates", "json")))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SceneSurface: UIViewRepresentable {
    let viewer: ViewerModel
    let pose: Pose
    let options: LaunchOptions
    let showMarks: Bool
    let animateWater: Bool

    func makeUIView(context: Context) -> LidaSurfaceView {
        LidaSurfaceView(viewer: viewer, options: options)
    }

    func updateUIView(_ view: LidaSurfaceView, context: Context) {
        view.configure(pose: pose, showMarks: showMarks, animateWater: animateWater)
    }

    static func dismantleUIView(_ view: LidaSurfaceView, coordinator: ()) {
        view.stop()
    }
}

@MainActor
final class LidaSurfaceView: ARView {
    private let camera = PerspectiveCamera()
    private let root = AnchorEntity(world: .zero)
    private let viewer: ViewerModel
    private let options: LaunchOptions
    private var sunlightLux: Float { options.geometryReview ? 3_800 : 2_900 }
    private var fillLux: Float { options.geometryReview ? 900 : 420 }
    private let launchTime = ProcessInfo.processInfo.systemUptime
    private var lake: LakeRenderer?
    private var model: Entity?
    private var loadedAnchors: [String: Entity] = [:]
    private var markers: [String: UILabel] = [:]
    private var pose: Pose?
    private var ticker: CADisplayLink?
    private var loadTask: Task<Void, Never>?
    private var waterEnabled = true
    private var marksVisible = true
    private var captureWritten = false
    private var anchorAudit: [AuditSample] = []
    private var auditTicks = 0
    private var waterStatusTime: TimeInterval = 0
    private var markLayoutPending = true
    private var initialFrames = 0
    private var loadedSeconds: TimeInterval = 0

    init(viewer: ViewerModel, options: LaunchOptions) {
        self.viewer = viewer
        self.options = options
        super.init(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        let background = options.geometryReview ? UIColor(red: 0.64, green: 0.71, blue: 0.75, alpha: 1)
            : UIColor(red: 0.59, green: 0.64, blue: 0.655, alpha: 1)
        environment.background = .color(background)
        renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableAREnvironmentLighting]
        root.addChild(camera)
        let sunlight = DirectionalLight()
        sunlight.light.intensity = sunlightLux
        sunlight.shadow = .init(shadowProjection: .automatic(maximumDistance: 165), depthBias: 1)
        sunlight.light.color = options.geometryReview ? UIColor(red: 1, green: 0.94, blue: 0.85, alpha: 1)
            : UIColor(red: 1, green: 0.92, blue: 0.81, alpha: 1)
        sunlight.look(at: .zero, from: [-0.70, 0.82, 0.43], relativeTo: nil)
        root.addChild(sunlight)
        let fill = DirectionalLight()
        fill.light.intensity = fillLux
        fill.light.color = UIColor(red: 0.80, green: 0.91, blue: 1, alpha: 1)
        fill.look(at: .zero, from: [0.70, 0.64, -0.70], relativeTo: nil)
        root.addChild(fill)
        scene.addAnchor(root)
        loadTask = Task { [weak self] in
            guard let self else { return }
            await load()
        }
        let ticker = CADisplayLink(target: self, selector: #selector(tick(_:)))
        ticker.preferredFrameRateRange = .init(minimum: 24, maximum: 60, preferred: 30)
        ticker.add(to: .main, forMode: .common)
        self.ticker = ticker
    }

    required init(frame: CGRect) { fatalError("Use init(viewer:options:)") }
    @MainActor required dynamic init?(coder decoder: NSCoder) { fatalError("Use init(viewer:options:)") }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        loadTask?.cancel()
    }

    private func load() async {
        do {
            let entity = try await Entity(contentsOf: ViewerError.file("Lida-06", "usdz"))
            try Task.checkCancellation()
            guard let data = viewer.data else { throw ViewerError.resource("coordinates") }
            var anchors: [String: Entity] = [:]
            for key in data.anchors.keys {
                guard let anchor = entity.findEntity(named: key) else { throw ViewerError.resource(key) }
                anchors[key] = anchor
            }
            prepareImportedScene(entity)
            root.addChild(entity)
            model = entity
            loadedAnchors = anchors
            if let surface = entity.findEntity(named: "WaterSurface") {
                do { lake = try LakeRenderer(surface: surface, reflectionEnabled: options.reflection) }
                catch { viewer.waterError = error.localizedDescription }
            } else {
                viewer.waterError = "Отсутствует WaterSurface"
            }
            if let pose { lake?.setCamera(pose) }
            addMarker("ChurchLabel", "Костёл")
            addMarker("GediminasLabel", "Гедимин")
            addMarker("WestGateLabel", "Ворота")
            markLayoutPending = true
            loadedSeconds = ProcessInfo.processInfo.systemUptime - launchTime
            viewer.loaded = true
        } catch is CancellationError {
            return
        } catch {
            viewer.error = error.localizedDescription
            writeStatus(name: "capture-status", ["error": error.localizedDescription])
        }
    }

    private func prepareImportedScene(_ entity: Entity) {
        // The USD cameras are reference data. ARView can select one automatically if it is mounted.
        entity.components.remove(PerspectiveCameraComponent.self)
        entity.components.remove(OrthographicCameraComponent.self)
        // The delivered USD meshes are authored double-sided.
        if !options.geometryReview, var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                guard var surface = material as? PhysicallyBasedMaterial else { return material }
                surface.faceCulling = .none
                return surface
            }
            entity.components.set(model)
        }
        for child in entity.children { prepareImportedScene(child) }
    }

    func configure(pose: Pose, showMarks: Bool, animateWater: Bool) {
        if self.pose?.eye != pose.eye || self.pose?.target != pose.target || self.pose?.horizontal != pose.horizontal {
            if !options.audit || anchorAudit.isEmpty { apply(pose) }
        }
        if marksVisible != showMarks {
            marksVisible = showMarks
            markLayoutPending = true
        }
        waterEnabled = animateWater
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        markLayoutPending = true
    }

    private func apply(_ pose: Pose) {
        self.pose = pose
        camera.camera = PerspectiveCameraComponent(near: 0.08, far: 900,
            fieldOfViewInDegrees: pose.vertical * 180 / .pi, fieldOfViewOrientation: .vertical)
        camera.look(at: pose.target, from: pose.eye, relativeTo: nil)
        lake?.setCamera(pose)
        markLayoutPending = true
    }

    private func addMarker(_ key: String, _ text: String) {
        let label = UILabel()
        label.text = "  \(text)  "
        label.accessibilityLabel = text
        label.isAccessibilityElement = true
        label.font = .preferredFont(forTextStyle: .caption2)
        label.textColor = .black
        label.backgroundColor = .systemYellow
        label.layer.cornerRadius = 6
        label.layer.masksToBounds = true
        label.sizeToFit()
        label.isHidden = true
        addSubview(label)
        markers[key] = label
    }

    @objc private func tick(_ displayLink: CADisplayLink) {
        guard model != nil, let pose, bounds.width > 0 else { return }
        initialFrames += 1
        lake?.step(displayLink.targetTimestamp - displayLink.timestamp,
                   animated: waterEnabled && UIApplication.shared.applicationState == .active)
        if let failure = lake?.failure { viewer.waterError = failure }
        if markLayoutPending {
            updateMarkers(for: pose)
            markLayoutPending = false
        }
        if options.audit { advanceAudit() }
        if options.capture != nil, initialFrames >= 30, !captureWritten {
            captureWritten = true
            let rect = convert(bounds, to: nil)
            let scale = window?.screen.scale ?? traitCollection.displayScale
            writeStatus(name: "capture-status", [
                "viewpoint": options.capture?.rawValue ?? "",
                "sunlightLux": sunlightLux,
                "fillLux": fillLux,
                "geometryReview": options.geometryReview,
                "secondsToSceneMounted": loadedSeconds,
                "cameraEye": [pose.eye.x, pose.eye.y, pose.eye.z],
                "cameraTarget": [pose.target.x, pose.target.y, pose.target.z],
                "horizontalFOVDegrees": pose.horizontal * 180 / .pi,
                "verticalFOVDegrees": pose.vertical * 180 / .pi,
                "secondsToCaptureReady": ProcessInfo.processInfo.systemUptime - launchTime,
                "viewportPixels": [rect.minX, rect.minY, rect.width, rect.height].map { Double($0 * scale) },
                "anchors": loadedAnchors.count,
                "waterFrames": lake?.frames ?? 0,
                "reflectionPasses": lake?.reflectionPasses ?? 0,
                "reflectionEnabled": options.reflection,
                "waterError": viewer.waterError ?? ""
            ])
        }
        if options.capture == .lake, displayLink.timestamp - waterStatusTime > 1 {
            waterStatusTime = displayLink.timestamp
            writeStatus(name: "water-status", ["frames": lake?.frames ?? 0,
                "reflectionPasses": lake?.reflectionPasses ?? 0, "error": viewer.waterError ?? ""])
        }
    }

    private func updateMarkers(for pose: Pose) {
        for (key, label) in markers {
            guard marksVisible, let entity = loadedAnchors[key], let world = model,
                  let unit = pose.projection(of: entity.position(relativeTo: world)),
                  (0...1).contains(unit.x), (0...1).contains(unit.y),
                  let pixel = project(entity.position(relativeTo: nil)) else {
                label.isHidden = true
                continue
            }
            label.center = pixel
            label.isHidden = false
        }
    }

    private struct AuditSample: Codable {
        let degrees: Int
        let radius: Int
        let id: String
        let world: [Float]
        let coordinateDifferenceM: Float
        let wgs84DifferenceM: Double
        let projected: [Double]?
        let expected: [Double]?
        let screenDifferencePt: Double?
    }

    private func advanceAudit() {
        guard let data = viewer.data else { return }
        let angles = [0, 90, 180, 270]
        let radii = [395, 520]
        let version = auditTicks / 12
        guard version < angles.count * radii.count else { return }
        let degrees = angles[version % angles.count]
        let radius = radii[version / angles.count]
        if auditTicks % 12 == 0 {
            let angle = Float(degrees) * .pi / 180
            let target: SIMD3<Float> = [0, 0, -66]
            apply(Pose(eye: target + [sin(angle) * Float(radius), 305, cos(angle) * Float(radius)],
                       target: target, horizontal: .pi / 3, aspect: Float(bounds.width / bounds.height)))
        }
        if auditTicks % 12 == 10, let pose {
            for (id, entity) in loadedAnchors.sorted(by: { $0.key < $1.key }) {
                guard let reference = data.anchors[id], let world = model else { continue }
                let position = entity.position(relativeTo: world)
                let expected = pose.projection(of: reference.position).map {
                    [Double($0.x) * bounds.width, Double($0.y) * bounds.height]
                }
                let measured = project(entity.position(relativeTo: nil)).map { [Double($0.x), Double($0.y)] }
                let error = zip(expected ?? [], measured ?? []).map { $0 - $1 }
                let geo = data.originWGS84.horizontal(reference)
                anchorAudit.append(AuditSample(degrees: degrees, radius: radius, id: id,
                    world: [position.x, position.y, position.z],
                    coordinateDifferenceM: distance(position, reference.position),
                    wgs84DifferenceM: distance(geo, .init(Double(position.x), Double(position.z))),
                    projected: measured, expected: expected,
                    screenDifferencePt: error.count == 2 ? hypot(error[0], error[1]) : nil))
            }
            if version == angles.count * radii.count - 1,
               let encoded = try? JSONEncoder().encode(anchorAudit) {
                try? encoded.write(to: statusURL("anchors"), options: .atomic)
            }
        }
        auditTicks += 1
    }

    private func statusURL(_ name: String) -> URL {
        URL.documentsDirectory.appending(path: "\(name).json")
    }

    private func writeStatus(name: String, _ payload: [String: Any]) {
        do {
            let encoded = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted])
            try encoded.write(to: statusURL(name), options: .atomic)
        } catch {
            print("LIDA_STATUS \(name) \(error.localizedDescription)")
        }
    }
}
