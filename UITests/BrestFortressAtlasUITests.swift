#if VIEZA_ATLAS_FORTRESS
import XCTest

final class BrestFortressAtlasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private var expectedAtlasDestinationCount: Int {
        #if VIEZA_ATLAS_MINSK
        5
        #else
        4
        #endif
    }

    @MainActor
    func testFortressOverviewAndGateReturnToTheMovedAtlas() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--atlas-route-qa-center"]
        app.launch()

        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))
        let rotate = app.buttons["destination.atlas.control.right"]
        rotate.tap()
        rotate.tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertEqual(pose, "60°, 100 %, X 16, Z -11")

        let marker = app.buttons["destination.atlas.marker.brestFortress"]
        XCTAssertTrue(marker.isHittable)
        XCTAssertGreaterThanOrEqual(marker.frame.height, 44)
        marker.tap()

        let selected = app.staticTexts["destination.atlas.selection"]
        XCTAssertEqual(selected.label, "Брестская крепость")
        let scene = app.otherElements["brest.fortress.scene"]
        let gate = app.staticTexts["brest.gate.title"]
        let back = app.buttons["destinations.back"]

        app.buttons["destination.atlas.open"].tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 30))
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        app.buttons["brest.gate.open"].tap()
        XCTAssertTrue(gate.exists)
        XCTAssertEqual(scene.value as? String, "Холмские ворота")
        app.buttons["brest.fortress.overview"].tap()
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        app.buttons["brest.gate.open"].tap()
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Брестская крепость")

        app.buttons["destination.atlas.place.kholmGate"].tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 30))
        XCTAssertTrue(gate.exists)
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Брестская крепость")
    }

    #if VIEZA_ATLAS_BAYONET
    @MainActor
    func testBayonetOpensFromTheCardAndTheLocalOverview() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--atlas-route-qa-center"]
        app.launch()

        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))
        let destinations = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "destination.atlas.marker."))
        XCTAssertEqual(destinations.count, expectedAtlasDestinationCount)
        let rotate = app.buttons["destination.atlas.control.right"]
        rotate.tap()
        rotate.tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertEqual(pose, "60°, 100 %, X 16, Z -11")

        app.buttons["destination.atlas.marker.brestFortress"].tap()
        let selected = app.staticTexts["destination.atlas.selection"]
        let direct = app.buttons["destination.atlas.place.bayonet"]
        let gate = app.buttons["destination.atlas.place.kholmGate"]
        XCTAssertTrue(direct.isHittable)
        XCTAssertTrue(gate.isHittable)
        XCTAssertGreaterThanOrEqual(direct.frame.height, 44)
        direct.tap()

        let scene = app.otherElements["brest.fortress.scene"]
        let monument = app.staticTexts["brest.bayonet.title"]
        let back = app.buttons["destinations.back"]
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertTrue(monument.exists)
        XCTAssertEqual(scene.value as? String, "Штык-обелиск")
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Брестская крепость")

        app.buttons["destination.atlas.open"].tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        capture(app, named: "brest-site-overview-open")
        let close = app.buttons["brest.bayonet.open"]
        XCTAssertTrue(close.isHittable)
        XCTAssertGreaterThanOrEqual(close.frame.height, 44)
        close.tap()
        XCTAssertTrue(monument.exists)
        XCTAssertEqual(scene.value as? String, "Штык-обелиск")
        capture(app, named: "brest-bayonet-close")

        app.buttons["brest.fortress.overview"].tap()
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        capture(app, named: "brest-site-overview-return")
        app.buttons["brest.gate.open"].tap()
        XCTAssertTrue(app.staticTexts["brest.gate.title"].exists)
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Брестская крепость")
    }
    @MainActor
    private func capture(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
    #endif

    #if VIEZA_ATLAS_COURAGE
    @MainActor
    func testCourageSharesTheFortressMarkerAndPreservesTheCountryPose() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--atlas-route-qa-center"]
        app.launch()

        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))
        let markers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "destination.atlas.marker."))
        XCTAssertEqual(markers.count, expectedAtlasDestinationCount)
        let rotate = app.buttons["destination.atlas.control.right"]
        rotate.tap()
        rotate.tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertEqual(pose, "60°, 100 %, X 16, Z -11")
        app.buttons["destination.atlas.marker.brestFortress"].tap()
        let selected = app.staticTexts["destination.atlas.selection"]
        assertPlaceButtons(in: app, ids: ["destination.atlas.place.kholmGate",
                                        "destination.atlas.place.bayonet", "destination.atlas.place.courage"])

        let scene = app.otherElements["brest.fortress.scene"]
        let title = app.staticTexts["brest.courage.title"]
        let back = app.buttons["destinations.back"]
        app.buttons["destination.atlas.place.courage"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 35))
        XCTAssertEqual(scene.value as? String, "Мужество")
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Брестская крепость")

        app.buttons["destination.atlas.open"].tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        assertPlaceButtons(in: app, ids: ["brest.gate.open", "brest.bayonet.open", "brest.courage.open"])
        app.buttons["brest.courage.open"].tap()
        XCTAssertTrue(title.exists)
        XCTAssertEqual(scene.value as? String, "Мужество")
        let profile = app.buttons["brest.courage.profile"]
        let front = app.buttons["brest.courage.front"]
        XCTAssertTrue(profile.isHittable)
        capture(app, named: "courage-front")
        profile.tap()
        XCTAssertTrue(front.isHittable)
        XCTAssertTrue(title.exists)
        capture(app, named: "courage-profile")
        front.tap()
        XCTAssertTrue(profile.isHittable)
        app.buttons["brest.fortress.overview"].tap()
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Брестская крепость")
    }

    @MainActor
    private func assertPlaceButtons(in app: XCUIApplication, ids: [String]) {
        let buttons = ids.map { app.buttons[$0] }
        for (index, button) in buttons.enumerated() {
            XCTAssertTrue(button.isHittable, ids[index])
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, ids[index])
            XCTAssertTrue(app.frame.contains(button.frame), ids[index])
            XCTAssertFalse(buttons.dropFirst(index + 1).contains { button.frame.intersects($0.frame) }, ids[index])
        }
    }
    #endif

    @MainActor
    func testFortressOpensFromTheExistingList() {
        let app = XCUIApplication()
        app.launchArguments = ["--destination-list"]
        app.launch()
        for city in ["mir", "nesvizh", "lida", "brestFortress"] {
            XCTAssertTrue(app.buttons["destination." + city].exists)
        }
        let marker = app.buttons["destination.brestFortress"]
        if !marker.isHittable { app.swipeUp() }
        marker.tap()
        let scene = app.otherElements["brest.fortress.scene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 30))
        XCTAssertEqual(scene.value as? String, "Обзор крепости")
        app.buttons["destinations.back"].tap()
        XCTAssertTrue(marker.waitForExistence(timeout: 10))
    }
}
#endif
