import Foundation
import RealityKit
import simd

enum NesvizhLandmark: String, CaseIterable, Identifiable {
    case palace = "Palace", townHall = "TownHall", marketHouse = "MarketHouse", church = "CorpusChristi"

    var id: String {
        let suffix: String
        switch self {
        case .palace: suffix = "castle"
        case .townHall: suffix = "town-hall"
        case .marketHouse: suffix = "market-house"
        case .church: suffix = "corpus-christi"
        }
        return "story.nesvizh." + suffix
    }

    init?(placeID: String) {
        guard let landmark = Self.allCases.first(where: { $0.id == placeID }) else { return nil }
        self = landmark
    }

    var symbol: String {
        switch self {
        case .palace: "building.columns.fill"
        case .townHall: "clock"
        case .marketHouse: "house.fill"
        case .church: "cross.fill"
        }
    }
}

struct NesvizhAnchors: Decodable {
    struct Control: Decodable {
        let wgs84: [Double]
        let groundUSD: [Float]
        let roofUSD: [Float]

        var roof: SIMD3<Float> { SIMD3(roofUSD[0], roofUSD[1], roofUSD[2]) }

        func matches(origin: Coordinate) -> Bool {
            guard wgs84.count == 2, groundUSD.count == 3, roofUSD.count == 3,
                  groundUSD.allSatisfy(\.isFinite), roofUSD.allSatisfy(\.isFinite),
                  groundUSD[0] == roofUSD[0], groundUSD[2] == roofUSD[2], roofUSD[1] > groundUSD[1]
            else { return false }
            let coordinate = Coordinate(lat: wgs84[0], lon: wgs84[1])
            let measured = coordinate.sceneXZ(relativeTo: origin)
            return coordinate.valid && simd_distance(measured, SIMD2(Double(roof.x), Double(roof.z))) < 0.08
        }
    }

    let originWGS84: [Double]
    let metersPerUnit: Double
    let upAxis: String
    let points: [String: Control]

    var origin: Coordinate { Coordinate(lat: originWGS84[0], lon: originWGS84[1]) }

    static func load() throws -> Self {
        let data = try PackageReader.checkedSceneBytes(name: "Nesvizh.anchors", extension: "json")
        let anchors = try JSONDecoder().decode(Self.self, from: data)
        guard anchors.originWGS84.count == 2, anchors.upAxis == "Y", anchors.metersPerUnit == 1 else {
            throw ContentFailure(code: "NESVIZH_AXES")
        }
        let origin = Coordinate(lat: anchors.originWGS84[0], lon: anchors.originWGS84[1])
        guard origin.valid, NesvizhLandmark.allCases.allSatisfy({ anchors.points[$0.rawValue]?.matches(origin: origin) == true }) else {
            throw ContentFailure(code: "NESVIZH_ANCHORS")
        }
        return anchors
    }

    func roof(of landmark: NesvizhLandmark) -> SIMD3<Float>? { points[landmark.rawValue]?.roof }
}

@MainActor
struct NesvizhMap {
    static var resourceName: String {
        #if VIEZA_NESVIZH_BASE
        "Nesvizh.10"
        #elseif VIEZA_NESVIZH_LANDMARKS
        "Nesvizh.07"
        #elseif VIEZA_NESVIZH_ATMOSPHERE
        "Nesvizh.06"
        #elseif VIEZA_NESVIZH_HORIZON
        "Nesvizh.05"
        #else
        "Nesvizh"
        #endif
    }

    static var lightResourceName: String {
        if usesBase { return "NesvizhLights.10" }
        return usesLandmarks ? "NesvizhLights.07" : "NesvizhLights.06"
    }

    static var usesBase: Bool {
        #if VIEZA_NESVIZH_BASE
        true
        #else
        false
        #endif
    }

    static var usesLandmarks: Bool {
        #if VIEZA_NESVIZH_LANDMARKS
        true
        #else
        false
        #endif
    }

    static var usesAtmosphere: Bool {
        #if VIEZA_NESVIZH_ATMOSPHERE
        true
        #else
        false
        #endif
    }

    static var catalogueName: String {
        if usesLandmarks { return "nesvizh.catalogue.07" }
        return usesAtmosphere ? "nesvizh.catalogue.06" : "nesvizh.center.review"
    }

    let model: Entity
    let gateLayer: Entity?
    let landscapeLayer: Entity?
    let water: RefinedWaterAssets?
    let horizon: NesvizhHorizonLayer?
    let localLights: Entity?
    let anchors: NesvizhAnchors
    let overview: NesvizhOrbit.Region
    let cityFraming: NesvizhCityFraming?
    let baseFraming: NesvizhBaseFraming?
    let palace: NesvizhOrbit.Region
    let townHall: NesvizhOrbit.Region
    let palacePark: NesvizhOrbit.Region
    let parkPaths: NesvizhOrbit?
    let viewpoints: [NesvizhFocuses.Viewpoint]

    @MainActor
    static func installRefinedWater(in model: Entity) async throws -> RefinedWaterAssets {
        let url = try await PackageReader.blenderURL(name: "Nesvizh-bridge-bank-40", forceBadHash: false)
        let replacement = try await Entity(contentsOf: url)
        guard let oldBank = model.findEntity(named: "Environment")?.findEntity(named: "M010"),
              oldBank.components[ModelComponent.self] != nil else {
            throw ContentFailure(code: "NESVIZH_BERNARDINE_BANK")
        }
        let water = try await RefinedWaterAssets.replaceNesvizhWater(in: model)
        model.addChild(replacement)
        oldBank.isEnabled = false
        return water
    }

    func markerAnchor(for place: Place) -> SIMD3<Float> {
        if let landmark = NesvizhLandmark(placeID: place.id), let roof = anchors.roof(of: landmark) {
            return roof
        }
        let origin = Coordinate(lat: anchors.originWGS84[0], lon: anchors.originWGS84[1])
        let point = place.position.sceneXZ(relativeTo: origin)
        return SIMD3(Float(point.x), 0, Float(point.y))
    }

    func region(for place: Place) -> NesvizhOrbit.Region {
        let point = markerAnchor(for: place)
        let radius: Float = place.category == .parking ? 54 : 38
        return .init(target: point,
                     minimum: point + SIMD3(-radius, -3, -radius),
                     maximum: point + SIMD3(radius, 24, radius))
    }

    init(model: Entity, anchors: NesvizhAnchors, localLights: Entity? = nil,
         viewpoints: [NesvizhFocuses.Viewpoint] = [], parkPaths: NesvizhOrbit? = nil,
         walk: NesvizhWalk? = nil, baseFraming: NesvizhBaseFraming? = nil,
         horizon: NesvizhHorizonLayer? = nil, gateLayer: Entity? = nil, landscapeLayer: Entity? = nil,
         water: RefinedWaterAssets? = nil) throws {
        // Bounds validate the USDZ's orientation. The two subject regions and the
        // overview below use authored coordinates so distant terrain cannot reframe them.
        let extent = model.visualBounds(relativeTo: nil).extents
        guard extent.x > 800, extent.z > 450, extent.y < 150,
              let palaceRoof = anchors.roof(of: .palace),
              let hallRoof = anchors.roof(of: .townHall) else {
            throw ContentFailure(code: "NESVIZH_MODEL_BOUNDS")
        }
        self.model = model
        self.gateLayer = gateLayer
        self.landscapeLayer = landscapeLayer
        self.water = water
        self.horizon = horizon
        self.localLights = localLights
        self.anchors = anchors
        self.viewpoints = viewpoints
        self.parkPaths = parkPaths
        self.baseFraming = baseFraming
        let square = NesvizhOrbit.Region.corners(
            minimum: SIMD3(hallRoof.x - 102, 0, hallRoof.z - 47),
            maximum: SIMD3(hallRoof.x + 40, 30, hallRoof.z + 57)
        )
        let island = NesvizhOrbit.Region.corners(minimum: SIMD3(-126, -4, -90), maximum: SIMD3(132, 36, 82))
        let roofs = NesvizhLandmark.allCases.compactMap { anchors.roof(of: $0) }
        overview = .init(target: SIMD3(-316, 0, 174), points: island + square + roofs)
        #if VIEZA_NESVIZH_CITY
        cityFraming = try? NesvizhCityFraming(anchors: anchors, walk: walk)
        #else
        cityFraming = nil
        #endif
        // Keep the roof group, open court and western bridge together in the close view.
        palace = .init(target: SIMD3(-4, 6, 0),
                       minimum: SIMD3(-128, -4, -95),
                       maximum: SIMD3(palaceRoof.x + 60, 36, 84))
        townHall = .init(target: SIMD3(hallRoof.x + 7, 8, hallRoof.z + 4),
                         minimum: SIMD3(hallRoof.x - 28, 0, hallRoof.z - 31),
                         maximum: SIMD3(hallRoof.x + 41, 34, hallRoof.z + 32))
        palacePark = .init(target: SIMD3(178, 0, -130),
                          minimum: SIMD3(-64, -4, -330),
                          maximum: SIMD3(414, 31, 62))
    }
}

struct NesvizhOrbit {
    static let fov: Float = 48
    static let elevation: Float = 53 * .pi / 180

    // Eye positions from the courtyard and square Blender views, converted from ENU
    // to (east, up, -north). The lens frames the building details in portrait.
    static let courtyard = Self(eye: SIMD3(8.5, 2.05, -24.5), azimuth: -2.21,
                                pitch: -0.18, horizontalFOV: 43)
    static let arcade = Self(eye: SIMD3(-624, 2.25, 412), azimuth: 1.63,
                             pitch: -0.25, horizontalFOV: 56)
    // The Blender square camera includes the arcades and the neighboring street fronts.
    static let squareContext = Self(eye: SIMD3(-717, 33, 342), target: SIMD3(-677, 2, 420), horizontalFOV: 64)

    struct Region {
        let target: SIMD3<Float>
        let points: [SIMD3<Float>]

        init(target: SIMD3<Float>, points: [SIMD3<Float>]) {
            self.target = target
            self.points = points
        }

        init(target: SIMD3<Float>, minimum: SIMD3<Float>, maximum: SIMD3<Float>) {
            self.init(target: target, points: Self.corners(minimum: minimum, maximum: maximum))
        }

        static func corners(minimum: SIMD3<Float>, maximum: SIMD3<Float>) -> [SIMD3<Float>] {
            [minimum.x, maximum.x].flatMap { x in
                [minimum.y, maximum.y].flatMap { y in
                    [minimum.z, maximum.z].map { z in SIMD3(x, y, z) }
                }
            }
        }

        func distance(in size: CGSize) -> Float {
            let slope = tan(NesvizhOrbit.fov * .pi / 360)
            let horizontal = slope * 0.88
            let vertical = max(0.08, slope * Float(size.height / max(1, size.width)) * 0.78)
            var distance: Float = 0
            // A single distance fits these subjects through the whole orbit, including
            // intermediate angles. The decorative outer terrain may extend past the frame.
            for index in 0..<16 {
                let orbit = NesvizhOrbit(target: target, distance: 0, azimuth: Float(index) * .pi / 8)
                for point in points {
                    let offset = point - target
                    let margin = max(abs(simd_dot(offset, orbit.right)) / horizontal,
                                     abs(simd_dot(offset, orbit.up)) / vertical)
                    distance = max(distance, simd_dot(offset, orbit.backward) + margin)
                }
            }
            return distance
        }
    }

    let target: SIMD3<Float>
    let distance: Float
    let azimuth: Float
    let pitch: Float
    let horizontalFOV: Float

    init(target: SIMD3<Float>, distance: Float, azimuth: Float,
         pitch: Float = Self.elevation, horizontalFOV: Float = Self.fov) {
        self.target = target
        self.distance = distance
        self.azimuth = azimuth
        self.pitch = pitch
        self.horizontalFOV = horizontalFOV
    }

    private init(eye: SIMD3<Float>, azimuth: Float, pitch: Float, horizontalFOV: Float) {
        self.init(target: eye, distance: 0, azimuth: azimuth, pitch: pitch, horizontalFOV: horizontalFOV)
    }

    init(eye: SIMD3<Float>, target: SIMD3<Float>, horizontalFOV: Float, scale: Float = 1) {
        let offset = eye - target
        self.init(target: target, distance: simd_length(offset) * scale,
                  azimuth: atan2(offset.x, offset.z), pitch: atan2(offset.y, hypot(offset.x, offset.z)),
                  horizontalFOV: horizontalFOV)
    }

    func scaled(_ scale: Float) -> Self {
        Self(target: target, distance: distance * scale, azimuth: azimuth,
             pitch: pitch, horizontalFOV: horizontalFOV)
    }

    var backward: SIMD3<Float> {
        SIMD3(cos(pitch) * sin(azimuth), sin(pitch), cos(pitch) * cos(azimuth))
    }
    var right: SIMD3<Float> { SIMD3(cos(azimuth), 0, -sin(azimuth)) }
    var up: SIMD3<Float> { simd_cross(backward, right) }
    var eye: SIMD3<Float> { target + distance * backward }
    var transform: simd_float4x4 {
        simd_float4x4(SIMD4(right, 0), SIMD4(up, 0), SIMD4(backward, 0), SIMD4(eye, 1))
    }
}
