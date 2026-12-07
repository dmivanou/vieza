import Foundation
import simd

struct NesvizhFocuses: Decodable {
    private struct ParkCamera: Decodable {
        let eyeUSD: SIMD3<Float>
        let targetUSD: SIMD3<Float>
        let horizontalFOVDegrees: Float
    }

    struct Viewpoint: Decodable {
        let id: String
        let positionWGS84: Coordinate
        let targetUSD: SIMD3<Float>
        let eyeUSD: SIMD3<Float>
        let horizontalFOVDegrees: Float

        func matches(_ place: Place) -> Bool {
            positionWGS84.valid
                && abs(positionWGS84.lat - place.position.lat) <= 0.000002
                && abs(positionWGS84.lon - place.position.lon) <= 0.000002
                && (0..<3).allSatisfy { targetUSD[$0].isFinite && eyeUSD[$0].isFinite }
                && (3...800).contains(simd_distance(eyeUSD, targetUSD))
                && (20...90).contains(horizontalFOVDegrees)
        }

        func orbit(scale: Float) -> NesvizhOrbit {
            NesvizhOrbit(eye: eyeUSD, target: targetUSD, horizontalFOV: horizontalFOVDegrees, scale: scale)
        }
    }

    let metersPerUnit: Double
    let upAxis: String
    let places: [Viewpoint]

    static func load(in catalogue: Catalogue) throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: "Nesvizh.07.focuses", extension: "json")
        let focuses = try JSONDecoder().decode(Self.self, from: data)
        let ids = focuses.places.map(\.id)
        guard focuses.metersPerUnit == 1, focuses.upAxis == "Y",
              !ids.isEmpty, Set(ids).count == ids.count,
              focuses.places.allSatisfy({ focus in
                  catalogue.pois.contains { $0.id == focus.id && $0.category == .attraction && focus.matches($0) }
              }) else { throw ContentFailure(code: "NESVIZH_FOCUSES") }
        return focuses
    }

    static func loadParkCamera() throws -> NesvizhOrbit {
        let data = try PackageReader.checkedSceneBytes(name: "Nesvizh.07.park-camera", extension: "json")
        let camera = try JSONDecoder().decode(ParkCamera.self, from: data)
        guard (0..<3).allSatisfy({ camera.eyeUSD[$0].isFinite && camera.targetUSD[$0].isFinite }),
              (3...200).contains(simd_distance(camera.eyeUSD, camera.targetUSD)),
              (20...90).contains(camera.horizontalFOVDegrees)
        else { throw ContentFailure(code: "NESVIZH_PARK_CAMERA") }
        return NesvizhOrbit(eye: camera.eyeUSD, target: camera.targetUSD, horizontalFOV: camera.horizontalFOVDegrees)
    }
}
