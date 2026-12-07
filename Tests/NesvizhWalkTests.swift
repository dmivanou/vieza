import XCTest
import simd
@testable import Vieza

final class NesvizhWalkTests: XCTestCase {
    @MainActor
    func testWalkVariantsUseOrderedStopsAndFitInTheViewport() throws {
        #if VIEZA_NESVIZH_WALK
        let name = "nesvizh.catalogue.07"
        let catalogue = try PackageReader.decode(PackageReader.checkedSceneBytes(name: name, extension: "json"))
        let walk = try NesvizhWalk.load(in: catalogue, sceneResource: NesvizhMap.resourceName)
        let anchors = try NesvizhAnchors.load()
        XCTAssertNil(walk.mainPlan.cafeID)
        XCTAssertEqual(Set(walk.plans.compactMap(\.cafeID)), [
            "poi.nesvizh.osm.node.2333396880", "poi.nesvizh.osm.node.4273167290"
        ])
        for plan in walk.plans {
            XCTAssertEqual(plan.steps.filter { $0.role != .cafe }.map(\.role), [.parking, .square, .church, .palace])
            XCTAssertTrue(plan.wayIDs.contains(385423664))
            XCTAssertTrue(plan.wayIDs.contains(112500238))
            let size = CGSize(width: 375, height: 350)
            var session = NesvizhWalkSession(plan: plan, origin: anchors.origin, bridges: walk.bridges)
            for index in plan.steps.indices {
                session.move(to: index)
                let camera = session.orbit(in: size)
                try assertVisible(session.points[session.segment], from: camera, in: size)
            }
            session.toggleOverview()
            try assertVisible(session.points[...], from: session.orbit(in: size), in: size)
            for bridge in walk.bridges where plan.wayIDs.contains(bridge.id) {
                let start = bridge.start.sceneXZ(relativeTo: anchors.origin)
                let end = bridge.end.sceneXZ(relativeTo: anchors.origin)
                let center = (start + end) / 2
                let expectedY: Float = bridge.id == 385423664 ? 1.06 : 0.84
                let deck = session.points.filter {
                    simd_distance(SIMD2(Double($0.x), Double($0.z)), center) < 2
                }
                XCTAssertFalse(deck.isEmpty, bridge.title)
                XCTAssertTrue(deck.allSatisfy { abs($0.y - expectedY) < 0.04 }, bridge.title)
                #if VIEZA_SCENE_ROUTES
                let index = try XCTUnwrap(session.points.firstIndex(of: try XCTUnwrap(deck.first)))
                let scale = try XCTUnwrap(session.ribbonWidthScales)[index]
                XCTAssertEqual(scale * 1.5, bridge.id == 385423664 ? 0.79 : 1.5, accuracy: 0.02)
                #endif
                session.focus(on: bridge)
                try assertVisible(deck[...], from: session.orbit(in: size), in: size)
                session.changeZoom(by: 0.72)
                try assertVisible(deck[...], from: session.orbit(in: size), in: size)
            }
        }
        #else
        throw XCTSkip("Прогулка Несвижа включена в сборке 32.")
        #endif
    }

    private func assertVisible(_ points: ArraySlice<SIMD3<Float>>, from camera: NesvizhOrbit, in size: CGSize) throws {
        let viewport = CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 12)
        let transform = simd_inverse(camera.transform)
        for point in points {
            let screen = try XCTUnwrap(SceneProjection.point(world: point, worldToCamera: transform,
                horizontalFOV: camera.horizontalFOV, size: size))
            XCTAssertTrue(viewport.contains(screen), "\(point) at \(screen)")
        }
    }
}
