import Foundation
import XCTest
@testable import Vieza

final class MirWalkTests: XCTestCase {
    func testBundledWalkPreservesReviewedApproach() throws {
        #if VIEZA_WALK
        let catalogue = try bundledCatalogue()
        let walk = try PackageReader.walk(in: catalogue, on: "2026-11-19")
        XCTAssertEqual(walk.parkingID, "poi.mir.005")
        #if VIEZA_SCENE_ROUTES
        XCTAssertTrue(walk.followsTerrain)
        XCTAssertEqual(walk.destinationKind, .cafeApproach)
        XCTAssertEqual(walk.destinationPlaceID, "poi.mir.001")
        XCTAssertEqual(walk.points.first?.position, Coordinate(lat: 53.4509817, lon: 26.4700053))
        XCTAssertTrue((550...600).contains(walk.metres))
        let gate = try XCTUnwrap(walk.steps.firstIndex { $0.title.contains("сводом") })
        let courtyard = gate + 1
        XCTAssertEqual(walk.steps[courtyard].title, "Двор Мирского замка")
        XCTAssertTrue(walk.steps.last?.title.contains("Мирума") == true)
        XCTAssertTrue(walk.wayIDs.contains(864483594))
        XCTAssertTrue(walk.wayIDs.contains(915500666))
        let passage = walk.points[walk.segment(at: gate)].map(\.scenePosition)
        XCTAssertEqual(try XCTUnwrap(passage.first).x, -25.03, accuracy: 0.1)
        XCTAssertGreaterThan(try XCTUnwrap(passage.last).x, -13)
        let beneathVault = passage.filter { $0.x <= -13.5 }
        XCTAssertGreaterThan(beneathVault.count, 20)
        XCTAssertTrue(beneathVault.allSatisfy { abs($0.y - 0.136) < 0.04 })
        XCTAssertEqual(try XCTUnwrap(passage.last).y, 0.345, accuracy: 0.04)
        XCTAssertNotNil(walk.steps[gate].camera)
        #if VIEZA_SCENE_COURTYARD
        let original = try JSONDecoder().decode(MirWalk.self,
            from: PackageReader.checkedSceneBytes(name: "mir.walk.42", extension: "json"))
        XCTAssertEqual(original.points.map(\.position), walk.points.map(\.position))
        XCTAssertEqual(original.points.map(\.height), walk.points.map(\.height))
        XCTAssertEqual(original.steps.map(\.pointIndex), walk.steps.map(\.pointIndex))
        XCTAssertEqual(original.metres, walk.metres)
        let camera = try XCTUnwrap(walk.steps[courtyard].camera)
        XCTAssertGreaterThan(camera.eyePosition.y, 9)
        XCTAssertGreaterThan(camera.eyePosition.x, 8)
        let revised = try zip(original.points, walk.points).enumerated().compactMap { index, pair -> Int? in
            let before = try XCTUnwrap(pair.0.ribbonEdges)
            let after = try XCTUnwrap(pair.1.ribbonEdges)
            XCTAssertEqual(before.fillLeft, after.fillLeft)
            XCTAssertEqual(before.fillRight, after.fillRight)
            if before.outlineLeft != after.outlineLeft || before.outlineRight != after.outlineRight { return index }
            return nil
        }
        XCTAssertEqual(revised, [466, 467, 468, 622, 623, 624])
        for i in 466...468 {
            XCTAssertEqual(walk.points[i].ribbonEdges?.outlineRight, walk.points[1090-i].ribbonEdges?.outlineLeft)
        }
        #endif
        #else
        XCTAssertEqual(walk.destinationKind, .landmark)
        XCTAssertEqual(walk.points.count, 21)
        XCTAssertEqual(walk.points.first?.position, Coordinate(lat: 53.4509817, lon: 26.4700053))
        XCTAssertEqual(walk.points.last?.position, Coordinate(lat: 53.4512721, lon: 26.4723452))
        XCTAssertEqual(walk.approximateMetres, 275)
        XCTAssertEqual(walk.steps.map(\.pointIndex), [0, 4, 8, 13, 17, 20])
        XCTAssertTrue(walk.wayIDs.contains(1134049765))
        XCTAssertTrue(walk.points.allSatisfy { $0.height != nil })
        XCTAssertEqual(walk.overviewCamera.horizontalFOV, 67)
        XCTAssertEqual(walk.arrivalCamera.horizontalFOV, 55)
        #endif
        XCTAssertEqual(Array(walk.dining.prefix(2).map(\.id)), ["poi.mir.001", "poi.mir.004"])
        #else
        throw XCTSkip("Сценарий прогулки входит в сборку 27.")
        #endif
    }

    func testUnconfirmedEntranceAndIncompleteGeometryAreRejected() throws {
        #if VIEZA_WALK
        let catalogue = try bundledCatalogue()
        let data = try PackageReader.data("mir.walk", ext: "json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["destinationKind"] = "visitorEntrance"
        let entrance = try JSONDecoder().decode(MirWalk.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertThrowsError(try entrance.validated(in: catalogue, on: "2026-11-19")) { error in
            XCTAssertEqual((error as? ContentFailure)?.code, "WALK_ENTRANCE")
        }
        object["points"] = []
        let broken = try JSONDecoder().decode(MirWalk.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertThrowsError(try broken.validated(in: catalogue, on: "2026-11-19")) { error in
            XCTAssertEqual((error as? ContentFailure)?.code, "WALK_GEOMETRY")
        }
        #else
        throw XCTSkip("Сценарий прогулки входит в сборку 27.")
        #endif
    }

    private func bundledCatalogue() throws -> Catalogue {
        try PackageReader.decode(PackageReader.checkedSceneBytes(name: "mir.center", extension: "json"))
    }
}
