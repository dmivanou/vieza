import XCTest
import simd
import RealityKit
@testable import Vieza

final class NesvizhFramingTests: XCTestCase {
    @MainActor
    func testDistantTerrainDoesNotChangeAnyCameraRegion() throws {
        #if VIEZA_DESTINATIONS
        let anchors = try NesvizhAnchors.load()
        let model = Entity()
        model.addChild(ModelEntity(mesh: .generateBox(size: [1100, 35, 740])))
        let bareMap = try NesvizhMap(model: model, anchors: anchors)
        let landscape = ModelEntity(mesh: .generateBox(size: [6800, 1, 6100]))
        model.addChild(landscape)
        XCTAssertGreaterThan(model.visualBounds(relativeTo: model).extents.x, 6000)
        let expandedMap = try NesvizhMap(model: model, anchors: anchors)
        for size in [CGSize(width: 375, height: 550), CGSize(width: 402, height: 735)] {
            for (bare, expanded) in [(bareMap.overview, expandedMap.overview),
                                     (bareMap.palace, expandedMap.palace),
                                     (bareMap.townHall, expandedMap.townHall)] {
                XCTAssertEqual(bare.target, expanded.target)
                XCTAssertEqual(bare.distance(in: size), expanded.distance(in: size))
            }
        }
        #else
        throw XCTSkip("Сценарий относится к профилю с Несвижем.")
        #endif
    }
}

final class NesvizhMarkerLayoutTests: XCTestCase {
    private let bounds = CGRect(x: 24, y: 24, width: 270, height: 300)

    func testLeaderCannotRunThroughExistingBadge() {
        let hall = NesvizhMarkerLayout.Placement(anchor: CGPoint(x: 130, y: 142),
                                                center: CGPoint(x: 130, y: 120))
        let house = NesvizhMarkerLayout.center(anchor: CGPoint(x: 130, y: 150),
                                               preferred: CGPoint(x: 130, y: 128),
                                               in: bounds, avoiding: [hall], protecting: [])
        XCTAssertEqual(house, CGPoint(x: 81, y: 128))
    }

    func testBadgePrefersClearanceFromExistingLeader() {
        let existing = NesvizhMarkerLayout.Placement(anchor: CGPoint(x: 100, y: 120),
                                                    center: CGPoint(x: 200, y: 120))
        let next = NesvizhMarkerLayout.center(anchor: CGPoint(x: 150, y: 149),
                                              preferred: CGPoint(x: 150, y: 120),
                                              in: bounds, avoiding: [existing], protecting: [])
        XCTAssertEqual(next, CGPoint(x: 150, y: 71))
    }

    func testBadgeLeavesLaterRoofAnchorUncovered() throws {
        let hallAnchor = CGPoint(x: 130, y: 142)
        let houseAnchor = CGPoint(x: 130, y: 118)
        let hallCenter = try XCTUnwrap(NesvizhMarkerLayout.center(anchor: hallAnchor, preferred: CGPoint(x: 130, y: 120),
                                                                  in: bounds, avoiding: [], protecting: [houseAnchor]))
        XCTAssertNotEqual(hallCenter, CGPoint(x: 130, y: 120))
        XCTAssertNotNil(NesvizhMarkerLayout.center(anchor: houseAnchor, preferred: CGPoint(x: 130, y: 96),
                                                   in: bounds, avoiding: [.init(anchor: hallAnchor, center: hallCenter)],
                                                   protecting: []))
    }
}

final class CatalogueTests: XCTestCase {
    func package() throws -> Catalogue { try PackageReader.decode(PackageReader.data("mir.review", ext: "json")) }
    func testBundledReviewAndAll32Filters() throws {
        let catalogue = try package()
        XCTAssertEqual(catalogue.pois.map(\.id), ["poi.mir.001", "poi.mir.004"])
        for mask in 0..<32 {
            let enabled = Set(PlaceCategory.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
            let visible = catalogue.visible(categories: enabled)
            XCTAssertTrue(visible.contains { $0.id == "story.mir.castle" })
            XCTAssertEqual(Set(visible.compactMap(\.category)), enabled.intersection([.cafe,.restaurant]))
        }
    }
    func testMalformedAndBrokenReferencesRejected() throws {
        let data = try PackageReader.data("mir.review", ext: "json")
        XCTAssertThrowsError(try PackageReader.decode(Data("{".utf8)))
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for scenario in ["version", "duplicate", "source", "coordinate"] {
            var json = original
            var pois = try XCTUnwrap(json["pois"] as? [[String: Any]])
            switch scenario {
            case "version": json["schemaVersion"] = "99.0.0"
            case "duplicate": pois[1]["id"] = pois[0]["id"]
            case "source": pois[0]["sourceId"] = "src.absent"
            default: pois[0]["position"] = ["lat": 91, "lon": 26]
            }
            json["pois"] = pois
            XCTAssertThrowsError(try PackageReader.decode(JSONSerialization.data(withJSONObject: json)), scenario)
        }
    }
    func testFactsAndMinskDayBoundary() throws {
        let fact = Fact(key: "access", state: "verified", value: "yes", sourceIds: [], checkedOn: "2026-11-16", reviewBy: "2026-12-16")
        XCTAssertEqual(fact.status(on: "2026-12-16"), "Проверено")
        XCTAssertEqual(fact.status(on: "2026-12-17"), "Сведения требуют обновления")
        let conflict = Fact(key: "fee", state: "conflict", value: nil, sourceIds: [], checkedOn: nil, reviewBy: nil)
        XCTAssertEqual(conflict.status(on: "2026-11-18"), "Источники расходятся")
        let unknown = Fact(key: "fee", state: "unknown", value: nil, sourceIds: [], checkedOn: nil, reviewBy: nil)
        XCTAssertEqual(unknown.status(on: "2026-11-18"), "Нет проверенных сведений")
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-18T21:00:00Z"))
        XCTAssertEqual(Fact.minskDay(date), "2026-11-19")
    }
    func testOnlyVerifiedEntranceAllowsRoute() throws {
        let catalogue = try package()
        XCTAssertTrue(catalogue.places.allSatisfy { $0.route == nil })
        let source = Source(id: "src.test", url: "urn:test", kind: "operator", asOf: "2026-11-16", rights: "test", attribution: "test")
        let route = RouteEntrance(position: Coordinate(lat: 53, lon: 26), kind: "visitor_entrance", sourceId: "src.test", verifiedOn: "2026-11-16", reviewBy: "2026-12-16", mode: "walking", access: "visitor_allowed")
        XCTAssertTrue(route.allowed(on: "2026-11-18", sources: [source]))
        XCTAssertFalse(route.allowed(on: "2026-12-17", sources: [source]))
        let directory = Source(id: "src.test", url: "urn:test", kind: "directory", asOf: "2026-11-16", rights: "test", attribution: "test")
        XCTAssertFalse(route.allowed(on: "2026-11-18", sources: [directory]))
    }
    func testControlCoordinatesAndAxisSigns() throws {
        let alignment = try JSONDecoder().decode(AlignmentData.self, from: PackageReader.data("alignment", ext: "json"))
        XCTAssertEqual(alignment.points.first { $0.id == "F3" }?.proposedModelNode, "fit_castle_se")
        for point in alignment.points {
            let p = point.position.sceneXZ
            XCTAssertEqual(p.x, point.expectedSceneXZ[0], accuracy: 0.002)
            XCTAssertEqual(p.y, point.expectedSceneXZ[1], accuracy: 0.002)
        }
        XCTAssertGreaterThan(Coordinate(lat: 53.451083, lon: 26.473).sceneXZ.x, 0)
        XCTAssertLessThan(Coordinate(lat: 53.452, lon: 26.472722).sceneXZ.y, 0)
    }
    func testSceneChecksumAndCandidates() async throws {
        let scene = try await PackageReader.scene()
        XCTAssertFalse(scene.meshes.isEmpty)
        let candidates = try await PackageReader.load(candidates: true, broken: false)
        XCTAssertEqual(Set(candidates.pois.map(\.id)), ["poi.mir.002", "poi.mir.003"])
    }
    @MainActor func testSelectionAndTransientRecovery() async throws {
        let state = ExploreState(arguments: ["-qa-package-once"])
        await state.load()
        XCTAssertNil(state.catalogue)
        XCTAssertNotNil(state.packageError)
        await state.load()
        XCTAssertNotNil(state.catalogue)
        state.azimuth = 1.2
        state.selectedID = "poi.mir.001"
        state.setCategory(.cafe, enabled: false)
        XCTAssertNil(state.selectedID)
        XCTAssertEqual(state.azimuth, 1.2)
    }
    func testHorizontalProjectionRetainsCafeOnTallScreen() throws {
        for size in [CGSize(width: 375, height: 647), CGSize(width: 393, height: 759)] {
            let point = try XCTUnwrap(SceneProjection.point(world: SIMD3(-127, 0, -550), cameraTransform: matrix_identity_float4x4, horizontalFOV: 48, size: size))
            XCTAssertGreaterThan(point.x, 24)
            XCTAssertLessThan(point.x, size.width - 24)
            XCTAssertEqual(point.y, size.height / 2, accuracy: 0.01)
        }
        XCTAssertNil(SceneProjection.point(world: SIMD3(0, 0, 1), cameraTransform: matrix_identity_float4x4, horizontalFOV: 48, size: CGSize(width: 375, height: 647)))
    }

    func testRestaurantKeepsClearanceThroughNinetyDegreeSweep() throws {
        let size = CGSize(width: 375, height: 647)
        let bounds = [
            SIMD3<Float>(-33.78, 0, -55.51), SIMD3<Float>(60.27, 31.72, 30.98)
        ]
        let corners = bounds.flatMap { sx in
            bounds.flatMap { sy in bounds.map { sz in SIMD3(sx.x, sy.y, sz.z) } }
        }
        let target = SIMD3<Float>(-65, 0, -5)
        let elevation: Float = .pi * 0.23
        let anchor = SIMD3<Float>(33.61626, 0, -8.23593)
        for distance: Float in [350, 550] {
            var prior: CGPoint?
            for degrees in 45...135 {
                let angle = Float(degrees) * .pi / 180
                let direction = SIMD3(cos(elevation) * sin(angle), sin(elevation), cos(elevation) * cos(angle))
                let eye = target + distance * direction
                let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), direction))
                let up = simd_cross(direction, right)
                let camera = float4x4(columns: (SIMD4(right, 0), SIMD4(up, 0), SIMD4(direction, 0), SIMD4(eye, 1)))
                func point(_ world: SIMD3<Float>) throws -> CGPoint {
                    try XCTUnwrap(SceneProjection.point(world: world, cameraTransform: camera, horizontalFOV: 48, size: size))
                }
                let polygon = try corners.map(point)
                let hull = polygon.reduce(CGRect.null) { rect, p in rect.union(CGRect(origin: p, size: .zero)) }
                let anchorPoint = try point(anchor)
                let marker = try XCTUnwrap(MarkerLayout.restaurantPosition(anchor: anchorPoint, castle: hull,
                                                                            size: size, otherMarkers: []))
                XCTAssertGreaterThanOrEqual(marker.y - 22, hull.maxY + 8 - 0.01)
                if let prior { XCTAssertLessThan(hypot(prior.x - marker.x, prior.y - marker.y), 5) }
                prior = marker
            }
        }
    }

}
