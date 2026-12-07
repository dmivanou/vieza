#if VIEZA_LIDA_CONNECTIONS
import CoreGraphics
import Foundation
import Metal
import RealityKit
import UIKit

@MainActor
enum LidaEntranceWash {
    private struct Patch: Decodable {
        struct Vertex: Decodable {
            let xyz: SIMD3<Float>
            let uv: SIMD2<Float>
        }

        let id: String
        let vertices: [Vertex]
        let opacity: Float
        let rgb: SIMD3<Float>
    }

    static func load(resource: String = "Lida-13-entrance-wash",
                     name: String = "Grill1323EntranceSurfaceWash") throws -> Entity {
        let bytes = try PackageReader.checkedSceneBytes(name: resource, extension: "json")
        let patches = try JSONDecoder().decode([Patch].self, from: bytes)
        let mask = try makeFalloff(name: name)
        let root = Entity()
        root.name = name
        root.isEnabled = false
        for patch in patches {
            guard !patch.vertices.isEmpty, patch.vertices.count.isMultiple(of: 3),
                  (0...1).contains(patch.opacity),
                  patch.rgb.indices.allSatisfy({ (0...1).contains(patch.rgb[$0]) }) else {
                throw ContentFailure(code: "LIDA_ENTRANCE_WASH")
            }
            var descriptor = MeshDescriptor(name: patch.id)
            descriptor.positions = MeshBuffer(patch.vertices.map(\.xyz))
            descriptor.textureCoordinates = MeshBuffer(patch.vertices.map(\.uv))
            descriptor.primitives = .triangles(patch.vertices.indices.map(UInt32.init))
            let mesh = try MeshResource.generate(from: [descriptor])
            var material = UnlitMaterial(color: UIColor(red: CGFloat(patch.rgb.x), green: CGFloat(patch.rgb.y),
                                                        blue: CGFloat(patch.rgb.z), alpha: 1))
            material.blending = .transparent(opacity: .init(scale: patch.opacity, texture: mask))
            material.readsDepth = true
            material.writesDepth = false
            material.faceCulling = .none
            let entity = ModelEntity(mesh: mesh, materials: [material])
            entity.name = patch.id
            root.addChild(entity)
        }
        return root
    }

    static func makeFalloff(name: String) throws -> MaterialParameters.Texture {
        let width = 64
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * width * 4)
        for row in 0..<width {
            for col in 0..<width {
                let x = Float(col) / Float(width - 1) * 2 - 1
                let y = Float(row) / Float(width - 1) * 2 - 1
                let fade = max(0, 1 - (x * x + y * y))
                let value = UInt8((255 * fade * fade * (3 - 2 * fade)).rounded())
                bytes += [value, value, value, 255]
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: width, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw ContentFailure(code: "LIDA_ENTRANCE_WASH_MASK") }
        let texture = try TextureResource.generate(from: image, withName: "\(name)Falloff",
                                                   options: .init(semantic: .raw))
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .clampToEdge
        sampler.tAddressMode = .clampToEdge
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        return MaterialParameters.Texture(texture, sampler: .init(sampler))
    }
}
#endif
