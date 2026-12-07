import MetalKit
import OSLog
import RealityKit
import UIKit
import simd

@MainActor
final class MirPondRenderer {
    private struct Uniforms {
        var eyeAndTime: SIMD4<Float>
        var extent: SIMD4<Float>
        var lighting: SIMD4<Float>
    }

    private static var compiled: (device: MTLDevice, pipeline: MTLComputePipelineState)?

    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let target: LowLevelTexture
    private let albedo: MTLTexture
    private let wind: MTLTexture
    private let roughness: MTLTexture
    private let facade: MTLTexture
    private let eveningSky: MTLTexture
    private let nightSky: MTLTexture
    private let geometry: MirPondAssets.Geometry
    private let surface: Entity
    private let original: ModelComponent
    private var previous: MTLCommandBuffer?
    private var eye: SIMD3<Float> = .zero
    private var phase: MirTimeOfDay = .sunset
    private var dirty = false
    private var time: Float = 0
    private var accumulated: Float = 0
    private var sinceSubmission: Float = 1
    private var failed = false
    private let resolution = MTLSize(width: 640, height: 320, depth: 1)
    private(set) var framesRendered = 0
    private(set) var gpuMilliseconds: Double = 0
    private(set) var hasRendered = false

    init(assets: MirPondAssets) throws {
        let (device, pipeline) = try Self.computePipeline()
        guard let queue = device.makeCommandQueue() else { throw ContentFailure(code: "POND_METAL") }
        let loader = MTKTextureLoader(device: device)
        guard let evening = MirSky.panorama(for: .sunset, brighterNight: true, park: true),
              let night = MirSky.panorama(for: .night, brighterNight: true, park: true) else {
            throw ContentFailure(code: "POND_SKY")
        }
        let skyOptions: [MTKTextureLoader.Option: Any] = [.SRGB: true, .origin: MTKTextureLoader.Origin.topLeft]
        let maskOptions: [MTKTextureLoader.Option: Any] = [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft]
        self.queue = queue
        self.pipeline = pipeline
        self.eveningSky = try loader.newTexture(cgImage: evening, options: skyOptions)
        self.nightSky = try loader.newTexture(cgImage: night, options: skyOptions)
        self.albedo = try loader.newTexture(URL: assets.albedo, options: skyOptions)
        self.wind = try loader.newTexture(URL: assets.wind, options: maskOptions)
        self.roughness = try loader.newTexture(URL: assets.roughness, options: maskOptions)
        self.facade = try loader.newTexture(URL: assets.facade, options: skyOptions)
        self.geometry = assets.geometry
        self.target = try LowLevelTexture(descriptor: .init(pixelFormat: .rgba16Float,
                                                           width: resolution.width, height: resolution.height,
                                                           mipmapLevelCount: 4, textureUsage: [.shaderRead, .shaderWrite]))
        let texture = try TextureResource(from: target)
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .clampToEdge
        sampler.tAddressMode = .clampToEdge
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        sampler.mipFilter = .linear
        var material = UnlitMaterial(color: .white)
        material.color = .init(tint: .white, texture: .init(texture, sampler: .init(sampler)))
        material.faceCulling = .none
        guard var model = assets.surface.components[ModelComponent.self] else {
            throw ContentFailure(code: "POND_SURFACE")
        }
        self.surface = assets.surface
        self.original = model
        model.materials = [material]
        assets.surface.components.set(model)
    }

    private static func computePipeline() throws -> (MTLDevice, MTLComputePipelineState) {
        if let compiled { return compiled }
        guard let device = MTLCreateSystemDefaultDevice(),
              let sourceURL = Bundle.main.url(forResource: "Mir-pond-shader", withExtension: "txt") else {
            throw ContentFailure(code: "POND_METAL")
        }
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let library = try device.makeLibrary(source: source, options: nil)
        guard let function = library.makeFunction(name: "renderMirPond") else { throw ContentFailure(code: "POND_KERNEL") }
        let pipeline = try device.makeComputePipelineState(function: function)
        compiled = (device, pipeline)
        return (device, pipeline)
    }

    func updateCamera(eye: SIMD3<Float>, phase: MirTimeOfDay) {
        guard self.eye != eye || self.phase != phase else { return }
        self.eye = eye
        self.phase = phase
        dirty = true
    }

    func step(delta: TimeInterval, animated: Bool, animationRange: Float = 350) {
        guard !failed else { return }
        if let command = previous {
            switch command.status {
            case .completed:
                hasRendered = true
                gpuMilliseconds = max(0, 1000 * (command.gpuEndTime - command.gpuStartTime))
                previous = nil
            case .error:
                let detail = command.error?.localizedDescription ?? "Metal command failed"
                Logger(subsystem: "by.dima.vieza", category: "Lighting").error("Pond renderer: \(detail, privacy: .public)")
                surface.components.set(original)
                failed = true
                hasRendered = false
                return
            default: break
            }
        }
        let elapsed = min(0.1, Float(delta))
        sinceSubmission += elapsed
        let near = simd_distance_squared(eye, [75, 0, 105]) < animationRange * animationRange
        if animated && near {
            time += elapsed
            accumulated += elapsed
        } else {
            accumulated = 0
        }
        let motionDue = accumulated >= 1 / 15
        guard previous == nil, sinceSubmission >= 1 / 30, dirty || motionDue else { return }
        guard let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder() else { return }
        let output = target.replace(using: command)
        encoder.setComputePipelineState(pipeline)
        let sky = phase == .night ? nightSky : eveningSky
        for (index, texture) in [albedo, wind, sky, facade, output, roughness].enumerated() {
            encoder.setTexture(texture, index: index)
        }
        var uniforms = Uniforms(eyeAndTime: SIMD4(eye, time), extent: geometry.extent,
                                lighting: SIMD4(phase == .night ? 1 : 0, geometry.surfaceY, 0, 0))
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        let width = pipeline.threadExecutionWidth
        encoder.dispatchThreadgroups(MTLSize(width: (resolution.width + width - 1) / width,
                                              height: (resolution.height + 7) / 8, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: width, height: 8, depth: 1))
        encoder.endEncoding()
        if let blit = command.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: output)
            blit.endEncoding()
        }
        command.commit()
        previous = command
        sinceSubmission = 0
        dirty = false
        if motionDue {
            accumulated.formTruncatingRemainder(dividingBy: 1 / 15)
            framesRendered += 1
        }
    }
}
