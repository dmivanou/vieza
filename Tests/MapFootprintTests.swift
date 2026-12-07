import XCTest
import simd
@testable import Vieza

final class MapFootprintTests: XCTestCase {
    func testDragStopsAtFirstExitEvenWhenEndpointIsInsideAnotherArm() {
        let map = MapFootprint(ring: [[0, 0], [20, 0], [20, 20], [14, 20], [14, 6], [6, 6], [6, 20], [0, 20]])
        let start = SIMD2<Float>(3, 12)
        let end = SIMD2<Float>(17, 12)
        XCTAssertTrue(map.contains(end))
        let next = map.moving(from: start, toward: end)
        XCTAssertEqual(next.x, 5.65, accuracy: 0.01)
        XCTAssertTrue(map.contains(next))
        XCTAssertEqual(map.moving(from: next, toward: SIMD2(4, 12)), SIMD2<Float>(4, 12))
        XCTAssertEqual(map.moving(from: SIMD2(-2, 12), toward: start), SIMD2<Float>(-2, 12))
    }

    @MainActor
    func testPublishedMiniatureBoundariesKeepTheirRefinedGeometry() throws {
        guard MapInteraction.allowsFreePan else { throw XCTSkip("The navigation fixtures are packaged in build 39.") }
        let mir = try MapFootprint.loadMir()
        XCTAssertGreaterThan(mir.ring.count, 80)
        XCTAssertTrue(mir.contains([13, -12]))
        XCTAssertFalse(mir.contains([1_000, -950]))
        let anchors = try NesvizhAnchors.load()
        let nesvizh = try NesvizhBaseFraming.load(sceneResource: NesvizhMap.resourceName, anchors: anchors)
        XCTAssertTrue(nesvizh.footprint.contains([nesvizh.target.x, nesvizh.target.z]))
        XCTAssertFalse(nesvizh.footprint.contains([2_500, 1_000]))
        for footprint in [mir, nesvizh.footprint] {
            let start = SIMD2<Float>(0, 0)
            XCTAssertTrue(footprint.contains(start))
            for angle in stride(from: 0, to: 360, by: 10) {
                let yaw = Float(angle) * .pi / 180
                let end = SIMD2<Float>(sin(yaw), cos(yaw)) * 8_000
                let final = footprint.moving(from: start, toward: end)
                XCTAssertTrue(footprint.contains(final), "Angle \(angle)")
                XCTAssertNotEqual(final, start)
                XCTAssertLessThan(simd_length(final), 2_000)
            }
        }
    }

    func testPerspectiveGroundRejectsSky() throws {
        let orbit = NesvizhOrbit(target: [30, 0, 45], distance: 200, azimuth: 0, pitch: 27 * .pi / 180, horizontalFOV: 50)
        let size = CGSize(width: 402, height: 874)
        let actual = try XCTUnwrap(MapFootprint.ground(at: CGPoint(x: 201, y: 437), in: size,
                                                       camera: orbit.transform, horizontalFOV: 50))
        XCTAssertEqual(actual.x, 30, accuracy: 0.01)
        XCTAssertEqual(actual.y, 45, accuracy: 0.01)
        XCTAssertNil(MapFootprint.ground(at: CGPoint(x: 201, y: 15), in: size,
                                         camera: orbit.transform, horizontalFOV: 50))
    }
}
