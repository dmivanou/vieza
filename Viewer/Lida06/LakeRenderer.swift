import Foundation
import MetalKit
import RealityKit

enum ViewerError: LocalizedError {
    case resource(String)
    case renderer(String)

    var errorDescription: String? {
        switch self {
        case .resource(let name): "Отсутствует ресурс \(name)"
        case .renderer(let message): "Вода · \(message)"
        }
    }

    static func file(_ name: String, _ ext: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            throw Self.resource("\(name).\(ext)")
        }
        return url
    }
}

@MainActor
final class LakeRenderer {
    struct MasonryWashData {
        let vertices: Data
        let atlas: Data
    }

    #if VIEZA_LIDA_LIGHT
    struct ReflectionLight: Equatable {
        let positionRadius: SIMD4<Float>
        let directionOuter: SIMD4<Float>
        let energyInner: SIMD4<Float>

        init(_ fixture: NightSceneLighting.Fixture) {
            let source = SIMD3(fixture.position[0], fixture.position[1], fixture.position[2])
            let aim = SIMD3(fixture.target[0], fixture.target[1], fixture.target[2])
            let outer = cos(fixture.outerAngleDegrees * .pi / 180)
            let inner = cos(fixture.innerAngleDegrees * .pi / 180)
            let candela = fixture.intensityLumens / (2 * .pi * max(0.001, 1 - outer))
            let energy = SIMD3<Float>(fixture.colorSRGB.map {
                $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
            })
            positionRadius = .init(source, fixture.radiusMetres)
            directionOuter = .init(normalize(aim - source), outer)
            energyInner = .init(energy * candela, inner)
        }
    }

    private var reflectionLights: [ReflectionLight] = []
    #endif

    #if VIEZA_LIDA_NIGHT
    private struct MasonryReflection {
        let pipeline: MTLRenderPipelineState
        let depth: MTLDepthStencilState
        let vertices: MTLBuffer
        let wash: MTLTexture

        init(device: MTLDevice, library: MTLLibrary, data: MasonryWashData) throws {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "projectMasonry")
            descriptor.fragmentFunction = library.makeFunction(name: "reflectMasonry")
            descriptor.depthAttachmentPixelFormat = .depth32Float
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .rgba16Float
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

            let depthDescriptor = MTLDepthStencilDescriptor()
            depthDescriptor.depthCompareFunction = .lessEqual
            guard !data.vertices.isEmpty, data.vertices.count.isMultiple(of: 96),
                  let depth = device.makeDepthStencilState(descriptor: depthDescriptor),
                  let vertices = data.vertices.withUnsafeBytes({ bytes in
                      bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count) }
                  }) else { throw ViewerError.renderer("данные отражения подсветки недоступны") }
            self.depth = depth
            self.vertices = vertices
            wash = try MTKTextureLoader(device: device).newTexture(data: data.atlas,
                options: [.SRGB: true, .origin: MTKTextureLoader.Origin.topLeft])
        }
    }
    private let masonry: [MasonryReflection]
    #endif

    private struct Domain: Decodable {
        let lake: [Float]
        let waterHeight: Float
    }

    private struct Uniforms {
        var reflection: simd_float4x4
        var boundsEN: SIMD4<Float>
        var eyeAndTime: SIMD4<Float>
        var heightAndFlags: SIMD4<Float>
    }

    private let size = MTLSize(width: 768, height: 878, depth: 1)
    private let queue: MTLCommandQueue
    private let render: MTLRenderPipelineState
    private let compute: MTLComputePipelineState
    private let depthState: MTLDepthStencilState
    private let castle: MTLBuffer
    private let reflectedColor: MTLTexture
    private let reflectedDepth: MTLTexture
    private let inputs: [MTLTexture]
    private let lakeTexture: LowLevelTexture
    private let dynamicMaterial: UnlitMaterial
    private let surface: Entity
    private let staticModel: ModelComponent
    private var pending: MTLCommandBuffer?
    private var constants: Uniforms
    private var elapsed: Float = 1
    private var dirtyReflection = true
    private(set) var frames = 0
    private(set) var reflectionPasses = 0
    private(set) var failure: String?

    init(surface: Entity, reflectionEnabled: Bool, reflectionGeometry: Data? = nil,
         additionalMasonry: MasonryWashData? = nil) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let model = surface.components[ModelComponent.self] else {
            throw ViewerError.renderer("Metal или WaterSurface недоступны")
        }
        self.queue = queue
        self.surface = surface
        staticModel = model
        let domain = try JSONDecoder().decode(Domain.self, from: Data(contentsOf: ViewerError.file("domains", "json")))
        constants = Uniforms(reflection: matrix_identity_float4x4,
            boundsEN: .init(domain.lake[0], domain.lake[1], domain.lake[2], domain.lake[3]),
            eyeAndTime: .zero, heightAndFlags: [domain.waterHeight, reflectionEnabled ? 1 : 0, 0, 0])

        #if VIEZA_LIDA_NIGHT
        let shader = "Lida-10-water.metal"
        #elseif VIEZA_LIDA_LIGHT
        let shader = "LidaWater.metal"
        #else
        let shader = "Water.metal"
        #endif
        let library = try device.makeLibrary(source: String(contentsOf: ViewerError.file(shader, "txt"), encoding: .utf8), options: nil)
        #if VIEZA_LIDA_NIGHT
        var overlays = [try MasonryReflection(device: device, library: library, data: .init(
            vertices: Data(contentsOf: ViewerError.file("Lida-10-masonry", "bin")),
            atlas: Data(contentsOf: ViewerError.file("Lida-10-masonry-atlas", "dat"))))]
        if let additionalMasonry {
            overlays.append(try MasonryReflection(device: device, library: library, data: additionalMasonry))
        }
        masonry = overlays
        #endif
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "projectCastle")
        descriptor.fragmentFunction = library.makeFunction(name: "reflectCastle")
        descriptor.colorAttachments[0].pixelFormat = .rgba16Float
        descriptor.depthAttachmentPixelFormat = .depth32Float
        render = try device.makeRenderPipelineState(descriptor: descriptor)
        guard let kernel = library.makeFunction(name: "shadeLake") else { throw ViewerError.renderer("нет функции shadeLake") }
        compute = try device.makeComputePipelineState(function: kernel)

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        let reflection = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 768, height: 512, mipmapped: false)
        reflection.usage = [.shaderRead, .renderTarget]
        reflection.storageMode = .private
        let depthTexture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 768, height: 512, mipmapped: false)
        depthTexture.usage = .renderTarget
        depthTexture.storageMode = .private
        let geometry = try reflectionGeometry ?? Data(contentsOf: ViewerError.file("CastleReflection", "bin"))
        guard let color = device.makeTexture(descriptor: reflection), let depth = device.makeTexture(descriptor: depthTexture),
              let state = device.makeDepthStencilState(descriptor: depthDescriptor),
              let castle = geometry.withUnsafeBytes({ bytes in
                  bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count) }
              }) else { throw ViewerError.renderer("ресурсы отражения недоступны") }
        reflectedColor = color
        reflectedDepth = depth
        depthState = state
        self.castle = castle
        let loader = MTKTextureLoader(device: device)
        inputs = try ["LakeColor", "LakeNormal", "LakeRoughness", "LakeExposure"].enumerated().map { index, file in
            try loader.newTexture(URL: ViewerError.file(file, "png"), options: [
                .SRGB: index == 0, .origin: MTKTextureLoader.Origin.topLeft
            ])
        }
        lakeTexture = try LowLevelTexture(descriptor: .init(pixelFormat: .rgba16Float,
            width: size.width, height: size.height, mipmapLevelCount: 4, textureUsage: [.shaderRead, .shaderWrite]))
        var material = UnlitMaterial(color: .white)
        material.color = .init(texture: .init(try TextureResource(from: lakeTexture)))
        dynamicMaterial = material
    }

    func setCamera(_ pose: Pose) {
        constants.reflection = pose.reflectionMatrix(waterHeight: constants.heightAndFlags.x)
        constants.eyeAndTime = .init(pose.eye, constants.eyeAndTime.w)
        dirtyReflection = true
    }

    #if VIEZA_LIDA_LIGHT
    func setLighting(phase: Float, gain: Float, fixtures: [ReflectionLight]) {
        guard constants.heightAndFlags.z != phase || constants.heightAndFlags.w != gain || reflectionLights != fixtures else { return }
        constants.heightAndFlags.z = phase
        constants.heightAndFlags.w = gain
        reflectionLights = fixtures
        dirtyReflection = true
    }
    #endif

    func step(_ delta: TimeInterval, animated: Bool) {
        guard failure == nil else { return }
        if let pending {
            switch pending.status {
            case .completed:
                frames += 1
                if frames == 1 {
                    var model = staticModel
                    model.materials = [dynamicMaterial]
                    surface.components.set(model)
                }
                self.pending = nil
            case .error:
                failure = pending.error?.localizedDescription ?? "ошибка команды Metal"
                surface.components.set(staticModel)
                self.pending = nil
                return
            default: break
            }
        }
        let dt = Float(min(0.1, delta))
        elapsed += dt
        if animated { constants.eyeAndTime.w += dt }
        guard pending == nil, elapsed >= 1 / 24, dirtyReflection || animated,
              let buffer = queue.makeCommandBuffer() else { return }
        if dirtyReflection, !encodeReflection(in: buffer) { return }
        guard let encoder = buffer.makeComputeCommandEncoder() else { return }
        let texture = lakeTexture.replace(using: buffer)
        encoder.setComputePipelineState(compute)
        for (index, input) in inputs.enumerated() { encoder.setTexture(input, index: index) }
        encoder.setTexture(reflectedColor, index: 4)
        encoder.setTexture(texture, index: 5)
        encoder.setBytes(&constants, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.dispatchThreads(size, threadsPerThreadgroup: .init(width: compute.threadExecutionWidth, height: 8, depth: 1))
        encoder.endEncoding()
        if let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
        }
        buffer.commit()
        pending = buffer
        elapsed = 0
        dirtyReflection = false
    }

    private func encodeReflection(in buffer: MTLCommandBuffer) -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = reflectedColor
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = .init(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = reflectedDepth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(render)
        encoder.setDepthStencilState(depthState)
        encoder.setVertexBuffer(castle, offset: 0, index: 0)
        encoder.setVertexBytes(&constants.reflection, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        #if VIEZA_LIDA_LIGHT
        var lighting = SIMD4(constants.heightAndFlags.z, constants.heightAndFlags.w, Float(reflectionLights.count), 0)
        encoder.setFragmentBytes(&lighting, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        if reflectionLights.isEmpty {
            var empty = SIMD4<Float>.zero
            encoder.setFragmentBytes(&empty, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        } else {
            reflectionLights.withUnsafeBytes { bytes in
                if let address = bytes.baseAddress { encoder.setFragmentBytes(address, length: bytes.count, index: 1) }
            }
        }
        #endif
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: castle.length / 32)
        #if VIEZA_LIDA_NIGHT
        if constants.heightAndFlags.w > 0 && constants.heightAndFlags.y > 0 {
            var gain = constants.heightAndFlags.w
            encoder.setFragmentBytes(&gain, length: MemoryLayout<Float>.stride, index: 0)
            for wash in masonry {
                encoder.setRenderPipelineState(wash.pipeline)
                encoder.setDepthStencilState(wash.depth)
                encoder.setVertexBuffer(wash.vertices, offset: 0, index: 0)
                encoder.setFragmentTexture(wash.wash, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: wash.vertices.length / 32)
            }
        }
        #endif
        encoder.endEncoding()
        reflectionPasses += 1
        return true
    }
}
