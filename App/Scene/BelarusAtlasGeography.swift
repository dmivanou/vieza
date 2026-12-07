#if VIEZA_ATLAS_GEOGRAPHY
import Foundation
import simd

struct BelarusAtlasGeography: Decodable {
    struct Feature: Decodable {
        let id: String
        let name: String
        let xyz: SIMD3<Float>
        let segments: [[SIMD3<Float>]]?
    }

    private struct Poses: Decodable {
        let riverZoomPercent: Float
        let riverTargetsXYZ: [String: SIMD3<Float>]
    }

    let cities: [Feature]
    let rivers: [Feature]
    let baseAtlasSHA256: String

    static func load() throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: "Atlas-03-geography", extension: "json")
        let geography = try JSONDecoder().decode(Self.self, from: data)
        let base = String(decoding: try PackageReader.data("Belarus-01", ext: "sha256"), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard geography.baseAtlasSHA256 == base else { throw ContentFailure(code: "ATLAS_GEOGRAPHY_BASE") }
        return geography
    }

    static func evidencePose(arguments: [String] = ProcessInfo.processInfo.arguments) -> BelarusAtlasPose? {
        let prefix = "--atlas-river="
        guard let arg = arguments.first(where: { $0.hasPrefix(prefix) }),
              let data = try? PackageReader.checkedSceneBytes(name: "Atlas-03-qa-poses", extension: "json"),
              let poses = try? JSONDecoder().decode(Poses.self, from: data),
              let target = poses.riverTargetsXYZ[String(arg.dropFirst(prefix.count))] else { return nil }
        return BelarusAtlasPose(scale: poses.riverZoomPercent / 100, target: target)
    }
}
#endif
