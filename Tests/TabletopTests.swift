import RealityKit
import XCTest
@testable import Vieza

final class TabletopTests: XCTestCase {
    func testSizeUsesLongestHorizontalSideAndClamps() throws {
        let scale = try XCTUnwrap(TabletopScale(min: [-600, -6, -400], max: [400, 40, 350]))
        XCTAssertEqual(scale.floorCenter, [-100, -6, -25])
        XCTAssertEqual(scale.scale(for: TabletopScale.defaultWidth) * scale.longestSide, 0.55, accuracy: 0.00001)
        XCTAssertEqual(scale.scale(for: 0.001) * scale.longestSide, 0.30, accuracy: 0.00001)
        XCTAssertEqual(scale.scale(for: 100) * scale.longestSide, 0.85, accuracy: 0.00001)
        XCTAssertEqual(TabletopScale.clampedWidth(.nan), TabletopScale.defaultWidth)
        XCTAssertNil(TabletopScale(min: .zero, max: [0, 90, 0]))
    }

    func testPlacementRequiresTrackingAndHorizontalHit() {
        var placement = TabletopPlacement()
        placement.observe(tracking: false, horizontalSurface: true)
        XCTAssertEqual(placement.stage, .scanning)
        XCTAssertFalse(placement.place(tracking: false, horizontalSurface: true))
        XCTAssertFalse(placement.place(tracking: true, horizontalSurface: false))
        placement.observe(tracking: true, horizontalSurface: true)
        XCTAssertEqual(placement.stage, .ready)
        XCTAssertTrue(placement.place(tracking: true, horizontalSurface: true))
        XCTAssertFalse(placement.place(tracking: true, horizontalSurface: true))
        placement.interrupt()
        XCTAssertEqual(placement.stage, .interrupted)
        XCTAssertTrue(placement.hasAnchor)
        placement.observe(tracking: true, horizontalSurface: false)
        XCTAssertEqual(placement.stage, .placed)
        placement.reset()
        XCTAssertEqual(placement.stage, .scanning)
        XCTAssertFalse(placement.hasAnchor)
    }

    @MainActor
    func testBundledMiniatureRestsOnPlaneAtAllWidths() async throws {
        #if VIEZA_TABLETOP
        let map = ExploreState(arguments: [])
        await map.load()
        guard case .blender(let ground)? = map.scene else { return XCTFail("Missing bundled ground") }
        let groundBounds = ground.visualBounds(relativeTo: nil)
        print("TABLETOP_GROUND \(groundBounds.min) \(groundBounds.max)")
        for phase in [MirTimeOfDay.sunset, .night] {
            map.timeOfDay = phase
            let pond = try await MirPondAssets.load()
            let miniature = try TabletopMiniature(state: map, pondAssets: pond)
            XCTAssertNotNil(miniature.pond)
            XCTAssertNotNil(miniature.model.findEntity(named: "ParkRim"))
            XCTAssertNotNil(miniature.model.findEntity(named: "CastlePondSurface"))
            XCTAssertNil(miniature.model.findEntity(named: "MirContextHorizon"))
            let local = miniature.model.visualBounds(relativeTo: miniature.model)
            print("TABLETOP_COMBINED \(phase.rawValue) \(local.min) \(local.max)")
            XCTAssertLessThanOrEqual(local.min.y, groundBounds.min.y)
            for width in [0.30, 0.55, 0.85] as [Float] {
                miniature.transform(width: width, yaw: 0)
                let bounds = miniature.stage.visualBounds(relativeTo: nil)
                XCTAssertEqual(bounds.min.y, 0, accuracy: 0.0001)
                XCTAssertEqual(max(bounds.extents.x, bounds.extents.z), width, accuracy: 0.0001)
                print("TABLETOP_FLOOR \(phase.rawValue) width=\(width) min=\(bounds.min) max=\(bounds.max)")
            }
            miniature.transform(width: 0.55, yaw: .pi / 2)
            XCTAssertEqual(miniature.stage.visualBounds(relativeTo: nil).min.y, 0, accuracy: 0.0001)
        }
        XCTAssertNil(ground.parent)
        XCTAssertNil(map.parkLayers?.park.parent)
        map.timeOfDay = .sunset
        #else
        throw XCTSkip("Tabletop assets require build 26")
        #endif
    }
}
