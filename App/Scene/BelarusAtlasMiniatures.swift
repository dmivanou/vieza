#if VIEZA_ATLAS_MINIATURES
import Foundation
import RealityKit
import simd

@MainActor
enum BelarusAtlasMiniatures {
    static func load(into atlas: Entity, at anchors: [DestinationPicker.City: SIMD3<Float>]) async throws
        -> [DestinationPicker.City: [SIMD3<Float>]] {
        var envelopes: [DestinationPicker.City: [SIMD3<Float>]] = [:]
        for city in DestinationPicker.City.allCases {
            let name: String
            switch city {
            #if VIEZA_ATLAS_MINSK
            case .minskTownHall: name = "Atlas-08-town-hall-mini"
            #endif
            #if VIEZA_ATLAS_FORTRESS
            case .brestFortress: name = "Atlas-05-fortress-mini"
            #endif
            default: name = "Atlas-02-" + city.rawValue
            }
            let url = try await PackageReader.blenderURL(name: name, forceBadHash: false)
            let model = try await Entity(contentsOf: url)
            try Task.checkCancellation()
            guard let anchor = anchors[city] else { throw ContentFailure(code: "ATLAS_MINIATURE_ANCHOR") }
            let bounds = model.visualBounds(relativeTo: model)
            let farthest = simd_max(-bounds.min, bounds.max)
            let radius = hypot(farthest.x, farthest.z)
            guard radius.isFinite, radius > 0, farthest.y.isFinite, bounds.max.y > bounds.min.y else {
                throw ContentFailure(code: "ATLAS_MINIATURE_BOUNDS")
            }
            // Uniform display scale. Both close cities have a 13 km bounding radius,
            // leaving over 3 km between their maximum horizontal extents.
            let scale: Float = 13 / radius
            // Seat the walls at their geoanchor. Keep only the paved courtyard
            // above the slight rise of the country terrain within its footprint.
            if let court = model.findEntity(named: "Court") {
                let origin = court.position(relativeTo: model)
                court.setPosition(origin + SIMD3(0, 0.42 / scale, 0), relativeTo: model)
            }
            let placement = Entity()
            placement.position = anchor
            placement.scale = SIMD3(repeating: scale)
            placement.addChild(model)
            atlas.addChild(placement)
            envelopes[city] = NesvizhOrbit.Region.corners(minimum: anchor + scale * bounds.min,
                                                         maximum: anchor + scale * bounds.max)
        }
        return envelopes
    }
}
#endif
