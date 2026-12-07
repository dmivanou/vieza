#if DEBUG
import Foundation
import RealityKit
import simd

@MainActor
struct SceneRenderProbe {
    private var meshCount = 0
    private var pbrCount = 0
    private var baseColorCount = 0
    private var normalCount = 0
    private var roughnessCount = 0
    private var metallicCount = 0
    private var occlusionCount = 0

    init(model: Entity) {
        countMaterials(in: model)
    }

    private mutating func countMaterials(in entity: Entity) {
        if let model = entity.components[ModelComponent.self] {
            meshCount += 1
            for case let material as PhysicallyBasedMaterial in model.materials {
                pbrCount += 1
                if material.baseColor.texture != nil { baseColorCount += 1 }
                if material.normal.texture != nil { normalCount += 1 }
                if material.roughness.texture != nil { roughnessCount += 1 }
                if material.metallic.texture != nil { metallicCount += 1 }
                if material.ambientOcclusion.texture != nil { occlusionCount += 1 }
            }
        }
        for child in entity.children { countMaterials(in: child) }
    }

    func snapshot(transform: simd_float4x4, viewport: CGSize, fov: Float,
                  lightIntensity: Float, shadow: DirectionalLightComponent.Shadow?, hasEnvironment: Bool) -> String {
        let pose = [transform.columns.0, transform.columns.1, transform.columns.2, transform.columns.3]
            .flatMap { [Double($0.x), Double($0.y), Double($0.z), Double($0.w)] }
        let camera = pose + [Double(viewport.width), Double(viewport.height), Double(fov)]
        let materials = [meshCount, pbrCount, baseColorCount, normalCount, roughnessCount, metallicCount, occlusionCount]
        let shadows = switch shadow?.shadowProjection {
        case .automatic(let distance): "automatic:\(distance)"
        case .fixed(let near, let far, let scale): "fixed:\(near):\(far):\(scale)"
        case nil: "none"
        @unknown default: "unknown"
        }
        return camera.map { String(format: "%.5f", $0) }.joined(separator: ",")
            + "|" + materials.map(String.init).joined(separator: ",")
            + "|\(lightIntensity),\(shadows),\(hasEnvironment)"
    }
}

@MainActor
struct LayerRenderProbe {
    private(set) var meshes = 0
    private(set) var emissive = 0
    private(set) var softAlpha = 0
    private(set) var baseColor = 0

    init(_ root: Entity) { collect(root) }

    private mutating func collect(_ entity: Entity) {
        if let model = entity.components[ModelComponent.self] {
            meshes += 1
            for case let material as PhysicallyBasedMaterial in model.materials {
                if material.baseColor.texture != nil { baseColor += 1 }
                if material.emissiveIntensity > 0 { emissive += 1 }
                if case .transparent(let opacity) = material.blending, opacity.texture != nil {
                    softAlpha += 1
                }
            }
        }
        for child in entity.children { collect(child) }
    }
}
#endif
