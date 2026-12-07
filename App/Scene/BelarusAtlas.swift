#if VIEZA_BELARUS_ATLAS
import Foundation
import RealityKit
import simd

@MainActor
struct BelarusAtlas {
    private struct Manifest: Decodable {
        struct Anchor: Decodable {
            let name: String
            let xyz: SIMD3<Float>
            let latitude: Double
            let longitude: Double
        }

        let asset: String
        let root: String
        let boundsXZ: SIMD4<Float>
        let anchors: [String: Anchor]
    }

    let model: Entity
    let markers: [DestinationPicker.City: SIMD3<Float>]
    let footprint: MapFootprint
    let region: NesvizhOrbit.Region
    let miniatureBounds: [DestinationPicker.City: [SIMD3<Float>]]
    #if VIEZA_ATLAS_GEOGRAPHY
    let geography: BelarusAtlasGeography?
    #endif

    static func load() async throws -> Self {
        let payload = try PackageReader.checkedSceneBytes(name: "Belarus-01-anchors", extension: "json")
        let manifest = try JSONDecoder().decode(Manifest.self, from: payload)
        guard manifest.asset == "Belarus-01.usdz" else { throw ContentFailure(code: "ATLAS_ASSET") }
        let bounds = manifest.boundsXZ
        guard bounds.indices.allSatisfy({ bounds[$0].isFinite }),
              bounds.z > bounds.x, bounds.w > bounds.y else { throw ContentFailure(code: "ATLAS_BOUNDS") }
        let url = try await PackageReader.blenderURL(name: "Belarus-01", forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        guard let root = model.findEntity(named: manifest.root) else { throw ContentFailure(code: "ATLAS_ROOT") }
        var markers: [DestinationPicker.City: SIMD3<Float>] = [:]
        for city in DestinationPicker.City.allCases {
            #if VIEZA_ATLAS_FORTRESS
            if city == .brestFortress {
                let fortress = try BrestFortressManifest.load().atlasAnchor
                guard fortress.matchesAtlasProjection, (bounds.x...bounds.z).contains(fortress.xyz.x),
                      (bounds.y...bounds.w).contains(fortress.xyz.z) else { throw ContentFailure(code: "BREST_ATLAS_GEOREFERENCE") }
                markers[city] = fortress.xyz
                continue
            }
            #endif
            #if VIEZA_ATLAS_MINSK
            if city == .minskTownHall {
                let hall = try MinskTownHallManifest.load().atlasAnchor
                guard hall.matchesAtlasProjection, (bounds.x...bounds.z).contains(hall.xyz.x),
                      (bounds.y...bounds.w).contains(hall.xyz.z) else { throw ContentFailure(code: "MINSK_ATLAS_GEOREFERENCE") }
                markers[city] = hall.xyz
                continue
            }
            #endif
            guard let anchor = manifest.anchors[city.rawValue],
                  (51...57).contains(anchor.latitude), (23...33).contains(anchor.longitude),
                  let entity = root.findEntity(named: anchor.name) else { throw ContentFailure(code: "ATLAS_ANCHOR") }
            let point = entity.position(relativeTo: model)
            let radius = 6_371.0088 * Double.pi / 180
            let east = radius * cos(53.5 * .pi / 180) * (anchor.longitude - 28)
            let south = -radius * (anchor.latitude - 53.5)
            guard simd_distance(point, anchor.xyz) < 0.03,
                  hypot(Double(point.x) - east, Double(point.z) - south) < 0.03,
                  (bounds.x...bounds.z).contains(point.x), (bounds.y...bounds.w).contains(point.z) else {
                throw ContentFailure(code: "ATLAS_GEOREFERENCE")
            }
            markers[city] = point
        }
        let low = SIMD3(bounds.x, 0, bounds.y)
        let high = SIMD3(bounds.z, 0, bounds.w)
        let footprint = MapFootprint(ring: [[low.x, low.z], [high.x, low.z], [high.x, high.z], [low.x, high.z]])
        #if VIEZA_ATLAS_MINIATURES
        let miniatureBounds = try await BelarusAtlasMiniatures.load(into: model, at: markers)
        #else
        let miniatureBounds: [DestinationPicker.City: [SIMD3<Float>]] = [:]
        #endif
        let region = NesvizhOrbit.Region(target: (low + high) / 2, minimum: low, maximum: high)
        #if VIEZA_ATLAS_GEOGRAPHY
        return Self(model: model, markers: markers, footprint: footprint, region: region,
                    miniatureBounds: miniatureBounds, geography: try? BelarusAtlasGeography.load())
        #else
        return Self(model: model, markers: markers, footprint: footprint, region: region,
                    miniatureBounds: miniatureBounds)
        #endif
    }
}

struct BelarusAtlasPose {
    var angle: Float = 0
    var scale: Float = 1
    var target: SIMD3<Float>?
    #if VIEZA_ATLAS_PLACES
    var pinchMarkerOffsets: [DestinationPicker.City: CGPoint]?
    #endif

    func orbit(atlas: BelarusAtlas, size: CGSize) -> NesvizhOrbit {
        NesvizhOrbit(target: target ?? atlas.region.target, distance: atlas.region.distance(in: size) * 0.82 / scale,
                    azimuth: angle, pitch: 55 * .pi / 180)
    }

    mutating func rotate(_ radians: Float) {
        #if VIEZA_ATLAS_PLACES
        pinchMarkerOffsets = nil
        #endif
        angle = (angle + radians).truncatingRemainder(dividingBy: 2 * .pi)
        if angle < 0 { angle += 2 * .pi }
    }

    mutating func zoom(_ factor: Float) {
        if factor.isFinite, factor > 0 { scale = min(5, max(1, scale * factor)) }
    }

    var description: String {
        let degrees = Int((angle * 180 / .pi).rounded()) % 360
        return "\(degrees)°, \(Int((scale * 100).rounded())) %"
    }
}
#endif
