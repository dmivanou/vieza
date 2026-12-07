import Foundation
import CryptoKit

struct ContentFailure: LocalizedError {
    let code: String
    var errorDescription: String? { "Не удалось прочитать пакет Мира (\(code))" }
}

struct SceneData: Decodable, Sendable {
    struct Mesh: Decodable, Sendable {
        let id: String
        let positions: [[Float]]
        let triangles: [UInt32]
        let color: [Float]
    }
    let origin: Coordinate
    let meshes: [Mesh]
}

struct AlignmentData: Decodable, Sendable {
    struct Point: Decodable, Sendable {
        let id: String
        let role: String
        let position: Coordinate
        let proposedModelNode: String
        let expectedSceneXZ: [Double]
    }
    let points: [Point]
}

enum PackageReader {
    static func walk(in catalogue: Catalogue, on day: String) throws -> MirWalk {
        #if VIEZA_SCENE_COURTYARD
        let bytes = try checkedSceneBytes(name: "mir.walk.43", extension: "json")
        #elseif VIEZA_SCENE_ROUTES
        let bytes = try checkedSceneBytes(name: "mir.walk.42", extension: "json")
        #else
        let bytes = try checkedSceneBytes(name: "mir.walk", extension: "json")
        #endif
        return try JSONDecoder().decode(MirWalk.self, from: bytes).validated(in: catalogue, on: day)
    }

    static func decode(_ data: Data) throws -> Catalogue {
        let catalogue = try JSONDecoder().decode(Catalogue.self, from: data)
        guard catalogue.schemaVersion == "1.0.0", !catalogue.stories.isEmpty,
              catalogue.revision > 0 else { throw ContentFailure(code: "VERSION") }
        let ids = catalogue.places.map(\.id), sourceIDs = catalogue.sources.map(\.id)
        guard Set(ids).count == ids.count, Set(sourceIDs).count == sourceIDs.count else {
            throw ContentFailure(code: "DUPLICATE_ID")
        }
        for place in catalogue.places {
            guard place.position.valid, sourceIDs.contains(place.sourceId),
                  place.facts.allSatisfy({ Set($0.sourceIds).isSubset(of: Set(sourceIDs)) }) else {
                throw ContentFailure(code: "REFERENCE")
            }
            if let route = place.route {
                guard route.position.valid, sourceIDs.contains(route.sourceId),
                      route.verifiedOn <= route.reviewBy else { throw ContentFailure(code: "ENTRANCE") }
            }
        }
        return catalogue
    }
    static func load(candidates: Bool, broken: Bool, fault: String? = nil,
                     pilot: Bool = false, center: Bool = false) async throws -> Catalogue {
        try await Task.detached(priority: .userInitiated) {
            if broken { throw ContentFailure(code: "QA_PACKAGE") }
            let catalogueName = candidates ? "mir.candidates" : (pilot ? "mir.pilot" : "mir.review")
            let bytes = center && !candidates
                ? try checkedSceneBytes(name: "mir.center", extension: "json")
                : try data(catalogueName, ext: "json")
            guard let fault else { return try decode(bytes) }
            if fault == "json" { return try decode(Data("{".utf8)) }
            var object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
            var pois = object["pois"] as! [[String: Any]]
            switch fault {
            case "schema": object["schemaVersion"] = "99.0.0"
            case "duplicate": pois[1]["id"] = pois[0]["id"]
            case "source": pois[0]["sourceId"] = "src.missing"
            default: break
            }
            object["pois"] = pois
            return try decode(JSONSerialization.data(withJSONObject: object))
        }.value
    }
    static func data(_ name: String, ext: String) throws -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            throw ContentFailure(code: "MISSING_\(name)")
        }
        return try Data(contentsOf: url)
    }
    static func blenderURL(name: String, forceBadHash: Bool) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else {
                throw ContentFailure(code: "MISSING_USDZ")
            }
            _ = try checkedSceneBytes(name: name, extension: "usdz", forceBadHash: forceBadHash)
            return url
        }.value
    }

    static func checkedSceneBytes(name: String, extension ext: String, forceBadHash: Bool = false) throws -> Data {
        let bytes = try data(name, ext: ext)
        let expected = String(decoding: try data(name, ext: "sha256"), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let actual = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard actual == expected && !forceBadHash else { throw ContentFailure(code: "SCENE_HASH") }
        return bytes
    }

    static func scene(forceBadHash: Bool = false) async throws -> SceneData {
        try await Task.detached(priority: .userInitiated) {
            let bytes = try checkedSceneBytes(name: "mir.scene", extension: "json", forceBadHash: forceBadHash)
            let scene = try JSONDecoder().decode(SceneData.self, from: bytes)
            guard !scene.meshes.isEmpty, scene.meshes.allSatisfy({ mesh in
                mesh.color.count == 3 && mesh.positions.allSatisfy { $0.count == 3 && $0.allSatisfy(\.isFinite) }
                && mesh.triangles.count.isMultiple(of: 3) && mesh.triangles.allSatisfy { $0 < mesh.positions.count }
            }) else { throw ContentFailure(code: "SCENE_FORMAT") }
            return scene
        }.value
    }
}
