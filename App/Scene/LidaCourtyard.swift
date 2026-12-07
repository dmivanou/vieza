#if VIEZA_LIDA_COURTYARD
import Foundation
import RealityKit
import simd

struct LidaCourtyard {
    enum Viewpoint: String, Identifiable, Decodable {
        case entrance = "from_entry"
        case reverse = "back_to_gate"
        case photo = "court_photo"
        #if VIEZA_LIDA_CASTLE_REVISION
        case gallery
        #endif

        var id: String { rawValue }
        var title: String {
            switch self {
            case .entrance: "От западных ворот"
            case .reverse: "К западным воротам"
            case .photo: "По фотографии"
            #if VIEZA_LIDA_CASTLE_REVISION
            case .gallery: "Галерея крупно"
            #endif
            }
        }
    }

    private struct Camera: Decodable {
        let id: Viewpoint
        let eye: SIMD3<Float>
        let target: SIMD3<Float>
        let horizontalFOVDegrees: Float

        var isValid: Bool {
            eye.indices.allSatisfy { eye[$0].isFinite && target[$0].isFinite }
                && simd_distance(eye, target) > 1 && (10...110).contains(horizontalFOVDegrees)
        }
    }

    private struct Contract: Decodable {
        let asset: String
        let cameras: [Camera]
        let photoCamera: Camera?
    }

    let entrance: NesvizhOrbit
    let reverse: NesvizhOrbit
    let photo: NesvizhOrbit?
    let layer: Entity?

    var viewpoints: [Viewpoint] {
        photo == nil ? [.reverse, .entrance] : [.reverse, .entrance, .photo]
    }

    func camera(_ viewpoint: Viewpoint) -> NesvizhOrbit? {
        switch viewpoint {
        case .entrance: entrance
        case .reverse: reverse
        case .photo: photo
        #if VIEZA_LIDA_CASTLE_REVISION
        case .gallery: nil
        #endif
        }
    }

    @MainActor
    static func load(baseline: Bool, includePhoto: Bool = false) async throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: "Lida-14-courtyard", extension: "json")
        let contract = try JSONDecoder().decode(Contract.self, from: data)
        guard contract.cameras.count == 2,
              let entrance = contract.cameras.first(where: { $0.id == .entrance }),
              let reverse = contract.cameras.first(where: { $0.id == .reverse }),
              entrance.isValid, reverse.isValid else { throw ContentFailure(code: "LIDA_COURTYARD_CAMERAS") }
        var layer: Entity?
        if !baseline {
            let url = try await PackageReader.blenderURL(name: contract.asset, forceBadHash: false)
            layer = try await Entity(contentsOf: url)
        }
        var photo: NesvizhOrbit?
        if includePhoto, let camera = contract.photoCamera, camera.id == .photo, camera.isValid {
            photo = NesvizhOrbit(eye: camera.eye, target: camera.target, horizontalFOV: camera.horizontalFOVDegrees)
        }
        try Task.checkCancellation()
        return Self(entrance: NesvizhOrbit(eye: entrance.eye, target: entrance.target,
                                          horizontalFOV: entrance.horizontalFOVDegrees),
                    reverse: NesvizhOrbit(eye: reverse.eye, target: reverse.target,
                                          horizontalFOV: reverse.horizontalFOVDegrees),
                    photo: photo, layer: layer)
    }
}
#endif
