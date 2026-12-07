import RealityKit
import Metal
import UIKit
import simd

/// A depth-tested water film reuses the surveyed pond triangles. Three small birds share two wing meshes.
@MainActor
final class MirParkMotion {
    private struct Bird {
        let body: Entity
        let left: Entity
        let right: Entity
    }

    private static let pondNames = ["Mesh_02_water_pond_teal", "Mesh_02_water_pond_shallow_soft_edge"]
    private let surfaceTexture: MaterialParameters.Texture?
    private var water: [ModelEntity] = []
    private var birds: [Bird] = []
    private var time: Float = 0
    private var frameBudget: Float = 0
    private var nextFlight: Float
    private let review: Bool
    private let nesvizh: Bool
    private var nearPond = false
    private var phase: MirTimeOfDay = .sunset
    private var rippleGain: Float = 1
    private var ripple: UnlitMaterial?
    private var visibleBirdCount = 0
    var framesRendered = 0
    var pondCount: Int { water.count }
    var birdsVisible: Int { visibleBirdCount }

    init(model: Entity, root: Entity, review: Bool, legacyRipples: Bool = true, nesvizh: Bool = false) {
        self.review = review
        self.nesvizh = nesvizh
        nextFlight = review ? 1.4 : nesvizh ? 16 : 8
        surfaceTexture = legacyRipples ? Self.makeRippleTexture() : nil
        if let surfaceTexture { ripple = Self.rippleMaterial(surfaceTexture, phase: .sunset, gain: 1) }
        for name in Self.pondNames {
            guard let group = model.findEntity(named: name), let source = Self.firstMesh(in: group),
                  let geometry = source.components[ModelComponent.self],
                  let ripple else { continue }
            let film = ModelEntity(mesh: geometry.mesh, materials: [ripple])
            film.name = "ParkPondRipples"
            root.addChild(film)
            film.setTransformMatrix(source.transformMatrix(relativeTo: nil), relativeTo: nil)
            film.position.y += 0.023
            film.isEnabled = false
            water.append(film)
        }
        let material = UnlitMaterial(color: UIColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1))
        guard let leftWing = Self.makeWing(side: -1), let rightWing = Self.makeWing(side: 1) else { return }
        for _ in 0..<(nesvizh ? 2 : 3) {
            let body = Entity()
            let center = ModelEntity(mesh: .generateSphere(radius: 0.13), materials: [material])
            center.scale = [0.58, 0.53, 2.3]
            body.addChild(center)
            let left = ModelEntity(mesh: leftWing, materials: [material])
            let right = ModelEntity(mesh: rightWing, materials: [material])
            body.addChild(left)
            body.addChild(right)
            body.isEnabled = false
            root.addChild(body)
            birds.append(Bird(body: body, left: left, right: right))
        }
    }

    private static func firstMesh(in entity: Entity) -> Entity? {
        if entity.components[ModelComponent.self] != nil { return entity }
        return entity.children.lazy.compactMap { firstMesh(in: $0) }.first
    }

    func updateCamera(eye: SIMD3<Float>, phase: MirTimeOfDay) {
        let previousPhase = self.phase
        self.phase = phase
        // From above, let the broad changes in water colour carry the view.
        let gain = 1 - 0.76 * simd_smoothstep(14, 58, eye.y)
        let rippleChanged = phase != previousPhase || gain != rippleGain
        if rippleChanged, let surfaceTexture {
            rippleGain = gain
            ripple = Self.rippleMaterial(surfaceTexture, phase: phase, gain: gain)
        }
        let reachesPond = simd_distance_squared(eye, [14, 0, 82]) < 330 * 330
        if reachesPond != nearPond {
            nearPond = reachesPond
            for surface in water { surface.isEnabled = nearPond }
            if nearPond { updateRipple() }
        } else if rippleChanged && nearPond {
            updateRipple()
        }
        if phase != previousPhase {
            hideBirds()
            nextFlight = time + (review ? 1.4 : phase == .night ? 28 : nesvizh ? 16 : 7)
        }
    }

    func pause() {
        frameBudget = 0
        hideBirds()
        if nesvizh, time >= nextFlight { nextFlight = time + 16 }
    }

    func step(_ delta: TimeInterval) {
        let elapsed = min(0.10, Float(delta))
        time += elapsed
        frameBudget += elapsed
        guard frameBudget >= 1 / 24 else { return }
        frameBudget.formTruncatingRemainder(dividingBy: 1 / 24)
        if nearPond {
            updateRipple()
            framesRendered += 1
        }
        guard !nesvizh || phase != .night else { return }
        let flightTime = time - nextFlight
        if flightTime >= 13 {
            let interval: ClosedRange<Float> = phase == .night ? 54...86 : nesvizh ? 53...84 : 28...46
            nextFlight = time + (review ? 5 : Float.random(in: interval))
            hideBirds()
        } else if flightTime >= 0 {
            updateBirds(elapsed: flightTime)
        }
    }

    private func hideBirds() {
        guard visibleBirdCount > 0 else { return }
        for bird in birds { bird.body.isEnabled = false }
        visibleBirdCount = 0
    }

    private func updateRipple() {
        guard var material = ripple else { return }
        material.textureCoordinateTransform.offset = [
            (-time * 0.023).truncatingRemainder(dividingBy: 1),
            (time * 0.20).truncatingRemainder(dividingBy: 1)
        ]
        ripple = material
        for film in water { film.model?.materials = [material] }
    }

    private func updateBirds(elapsed: Float) {
        var count = 0
        for (index, bird) in birds.enumerated() {
            let lag = Float(index) * 0.62
            let p = (elapsed - lag) / 11.5
            let enabled = (0...1).contains(p) && (phase != .night || index == 0)
            if bird.body.isEnabled != enabled { bird.body.isEnabled = enabled }
            guard enabled else { continue }
            count += 1
            let spread = Float(index)
            let rise = 2.3 * sin(p * .pi) + spread * 1.1
            if nesvizh {
                bird.body.position = [-210 + 360 * p, 31 + rise, 168 - 5 * spread]
                bird.body.scale = SIMD3(repeating: 1.5)
            } else {
                bird.body.position = [-114 + 226 * p, 37 + rise, 4 - 41 * p - 4 * spread]
            }
            bird.body.orientation = simd_quatf(angle: 1.76 + 0.035 * sin(5 * p), axis: [0, 1, 0])
            let glide = max(0.25, sin((elapsed - lag) * 1.06))
            let flap = (0.16 + 0.56 * sin((elapsed - lag) * 22 + spread * 0.9)) * glide
            bird.left.orientation = simd_quatf(angle: -flap, axis: [0, 0, 1])
            bird.right.orientation = simd_quatf(angle: flap, axis: [0, 0, 1])
        }
        visibleBirdCount = count
    }

    private static func rippleMaterial(_ texture: MaterialParameters.Texture, phase: MirTimeOfDay,
                                       gain: Float) -> UnlitMaterial {
        var material = UnlitMaterial(color: phase == .night
            ? UIColor(red: 0.20, green: 0.29, blue: 0.42, alpha: 1)
            : UIColor(red: 0.52, green: 0.57, blue: 0.65, alpha: 1))
        let opacity: Float = phase == .night ? 0.095 : 0.145
        material.blending = .transparent(opacity: .init(scale: opacity * gain, texture: texture))
        material.readsDepth = true
        material.writesDepth = false
        material.faceCulling = .none
        material.textureCoordinateTransform = .init(scale: [46, 53])
        return material
    }

    private static func makeRippleTexture() -> MaterialParameters.Texture? {
        let width = 128
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * width * 4)
        for row in 0..<width {
            let v = Float(row) / Float(width) * 2 * .pi
            for col in 0..<width {
                let u = Float(col) / Float(width) * 2 * .pi
                let drift = 0.80 * sin(2 * u + v) + 0.53 * sin(3 * u - 2 * v)
                let crest = 0.50 + 0.50 * sin(5 * v + drift + 0.23 * sin(7 * u + 3 * v))
                let shape = pow(max(0, (crest - 0.50) / 0.50), 3)
                let patches = 0.52 + 0.29 * sin(3 * u + 2 * v) + 0.19 * sin(5 * u - 3 * v)
                let breakup = pow(max(0, (patches - 0.26) / 0.74), 1.6)
                let value = UInt8(255 * shape * breakup)
                bytes += [value, value, value, 255]
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: width, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let texture = try? TextureResource.generate(from: image, withName: "ParkPondRippleMask",
                                                         options: .init(semantic: .raw)) else { return nil }
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .repeat
        sampler.tAddressMode = .repeat
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        sampler.mipFilter = .linear
        return MaterialParameters.Texture(texture, sampler: .init(sampler))
    }

    private static func makeWing(side: Float) -> MeshResource? {
        var wing = MeshDescriptor(name: "ParkBirdWing")
        let points: [SIMD3<Float>] = [
            [0, 0, 0.17], [0.44 * side, 0, 0.24], [1.15 * side, 0.006, -0.30],
            [0.74 * side, -0.012, -0.38], [0.41 * side, 0, -0.13], [0, 0, -0.14]
        ]
        let front: [UInt32] = [0, 1, 4, 0, 4, 5, 1, 2, 3, 1, 3, 4]
        let back = stride(from: 0, to: front.count, by: 3).flatMap { [front[$0], front[$0 + 2], front[$0 + 1]] }
        wing.positions = MeshBuffers.Positions(points)
        wing.primitives = .triangles(front + back)
        return try? MeshResource.generate(from: [wing])
    }
}
