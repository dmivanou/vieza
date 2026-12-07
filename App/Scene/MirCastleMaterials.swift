import RealityKit
import UIKit

@MainActor
enum MirCastleMaterials {
    struct Surface {
        let entity: Entity
        let materials: [any Material]
        let fill: Float

        func applyNightFill(_ amount: Float) {
            guard var model = entity.components[ModelComponent.self] else { return }
            model.materials = amount == 0 ? materials : materials.map { original in
                guard var paint = original as? PhysicallyBasedMaterial else { return original }
                var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
                paint.baseColor.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                // A small albedo-based fill preserves the stonework and roof colours at map scale.
                paint.emissiveColor = .init(color: UIColor(red: red, green: green * 0.89, blue: blue * 0.77, alpha: 1),
                                            texture: paint.baseColor.texture)
                paint.emissiveIntensity = fill * amount
                return paint
            }
            entity.components.set(model)
        }
    }

    static func exteriorSurfaces(in root: Entity) -> [Surface] {
        var result: [Surface] = []
        let finishes = ["brick", "masonry", "plaster", "lime_panels", "pale_molded", "terracotta", "fieldstone_socle"]
        func collect(_ entity: Entity) {
            let name = entity.name.lowercased()
            let tower = name.hasPrefix("way_229530950") || name.hasPrefix("way_229530951")
            if (tower || isCastlePart(entity)), finishes.contains(where: { name.contains($0) }),
               let model = entity.components[ModelComponent.self] {
                let isRoof = name.contains("roof") || name.contains("ridge")
                result.append(Surface(entity: entity, materials: model.materials, fill: isRoof ? 0.08 : 0.19))
            }
            for child in entity.children { collect(child) }
        }
        collect(root)
        return result
    }

    static func isCastlePart(_ entity: Entity) -> Bool {
        entity.name == "way_229530950" || entity.name == "way_229530951"
            || (entity.name.hasPrefix("Mesh_04_castle_") && !entity.name.hasSuffix("warm_limestone_paths"))
            || entity.name.hasPrefix("Mesh_castle_architectural_details_")
    }

    static func setCastleTwoSided(in entity: Entity, isCastle: Bool = false) {
        let isCastle = isCastle || isCastlePart(entity)
        if isCastle { makeMaterialsTwoSided(on: entity) }
        for child in entity.children { setCastleTwoSided(in: child, isCastle: isCastle) }
    }

    private static func makeMaterialsTwoSided(on entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            // RealityKit culls reverse-wound single-sided details in the imported model.
            model.materials = model.materials.map { material in
                guard var material = material as? PhysicallyBasedMaterial else { return material }
                material.faceCulling = .none
                return material
            }
            entity.components.set(model)
        }
    }

}
