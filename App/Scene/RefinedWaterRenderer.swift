import MetalKit
import RealityKit
import UIKit

@MainActor
final class RefinedWaterRenderer {
    private struct Uniforms {
        var extentEN: SIMD4<Float>
        var detail1: SIMD4<Float>
        var detail2: SIMD4<Float>
        var band1: SIMD4<Float>
        var band2: SIMD4<Float>
        var amplitudes: SIMD4<Float>
        var eyeAndTime: SIMD4<Float>
        var light: SIMD4<Float>
    }

    private static var pipeline: MTLComputePipelineState?
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let textures: [MTLTexture]
    private let output: LowLevelTexture
    private let surface: Entity
    private let surfaceY: Float
    private let material: UnlitMaterial
    private let staticModel: ModelComponent
    private let resolution: MTLSize
    private var uniforms: Uniforms
    private var submitted: MTLCommandBuffer?
    private var installed = false
    private var failed = false
    private var dirty = true
    private var elapsed: Float = 1
    private(set) var framesRendered = 0
    var hasRendered: Bool { installed && !failed }

    init(assets: RefinedWaterAssets) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let model = assets.surface.components[ModelComponent.self] else { throw ContentFailure(code: "LANDSCAPE_WATER_METAL") }
        self.queue = queue
        self.surface = assets.surface
        self.staticModel = model
        surfaceY = assets.surface.visualBounds(relativeTo: nil).center.y
        if let pipeline = Self.pipeline {
            self.pipeline = pipeline
        } else {
            let shader = try PackageReader.data("Refined-water-shader", ext: "txt")
            let library = try device.makeLibrary(source: String(decoding: shader, as: UTF8.self), options: nil)
            guard let function = library.makeFunction(name: "refinedWater") else {
                throw ContentFailure(code: "LANDSCAPE_WATER_KERNEL")
            }
            let pipeline = try device.makeComputePipelineState(function: function)
            Self.pipeline = pipeline
            self.pipeline = pipeline
        }
        let config = assets.configuration
        let loader = MTKTextureLoader(device: device)
        func texture(_ file: String, sRGB: Bool = false) throws -> MTLTexture {
            try loader.newTexture(URL: assets.directory.appendingPathComponent(file),
                options: [.SRGB: sRGB, .origin: MTKTextureLoader.Origin.topLeft])
        }
        let zones = try texture("\(assets.city)-zones.png")
        let details = try config.detailMasks.map { try texture($0.file) }
        textures = [
            try texture("\(assets.city)-color.png", sRGB: true), zones,
            try texture("\(assets.city)-normal.png"), try texture(config.reflectionWeight),
            details.first ?? zones, details.dropFirst().first ?? zones
        ]
        let width = min(640, config.textureSize.x)
        let height = Int((Float(width) * Float(config.textureSize.y) / Float(config.textureSize.x)).rounded())
        resolution = MTLSize(width: width, height: height, depth: 1)
        output = try LowLevelTexture(descriptor: .init(pixelFormat: .rgba16Float, width: width, height: height,
            mipmapLevelCount: 4, textureUsage: [.shaderRead, .shaderWrite]))
        let resource = try TextureResource(from: output)
        var material = UnlitMaterial(color: .white)
        material.color = .init(texture: .init(resource))
        self.material = material
        uniforms = Uniforms(extentEN: config.extentEN, detail1: config.detailMasks.first?.extentEN ?? .zero,
            detail2: config.detailMasks.dropFirst().first?.extentEN ?? .zero,
            band1: config.bands[0].shaderValue, band2: config.bands[1].shaderValue,
            amplitudes: config.amplitudes, eyeAndTime: .zero, light: .zero)
    }

    func update(eye: SIMD3<Float>, phase: NesvizhTimeOfDay) {
        let light: SIMD4<Float>
        switch phase {
        case .night: light = [0.055, 0.089, 0.16, 0.54]
        case .sunset: light = [0.27, 0.19, 0.17, 0.86]
        case .day: light = [0.28, 0.38, 0.46, 1.14]
        }
        let position = SIMD4(eye.x, eye.y - surfaceY, eye.z, uniforms.eyeAndTime.w)
        if position != uniforms.eyeAndTime || light != uniforms.light {
            uniforms.eyeAndTime = position
            uniforms.light = light
            dirty = true
        }
    }

    func step(_ delta: TimeInterval, animated: Bool) {
        guard !failed else { return }
        if let submitted {
            switch submitted.status {
            case .completed:
                if !installed {
                    var model = staticModel
                    model.materials = [material]
                    surface.components.set(model)
                    installed = true
                }
                self.submitted = nil
            case .error:
                surface.components.set(staticModel)
                self.submitted = nil
                failed = true
                return
            default: break
            }
        }
        let dt = Float(min(0.1, delta))
        elapsed += dt
        let eye = uniforms.eyeAndTime
        let extent = uniforms.extentEN
        let east = min(max(eye.x, extent.x), extent.z)
        let north = min(max(-eye.z, extent.y), extent.w)
        let advancing = animated && simd_length(SIMD3(eye.x - east, eye.y, -eye.z - north)) < 520
        if advancing { uniforms.eyeAndTime.w += dt }
        guard submitted == nil, elapsed >= 1 / 15, dirty || advancing,
              let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(pipeline)
        for (index, texture) in textures.enumerated() { encoder.setTexture(texture, index: index) }
        let target = output.replace(using: command)
        encoder.setTexture(target, index: textures.count)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        let width = pipeline.threadExecutionWidth
        encoder.dispatchThreads(resolution, threadsPerThreadgroup: MTLSize(width: width, height: 8, depth: 1))
        encoder.endEncoding()
        if let blit = command.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: target)
            blit.endEncoding()
        }
        command.commit()
        submitted = command
        elapsed = 0
        dirty = false
        if advancing { framesRendered += 1 }
    }
}
