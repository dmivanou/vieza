import XCTest

#if VIEZA_LIDA
final class LidaAtlasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testLandmarksFocusAndReturnToSameOverview() {
        let app = openAtlas()
        let map = app.otherElements["lida.map"]
        XCTAssertTrue(map.waitForExistence(timeout: 25))
        let startingView = map.value as? String
        XCTAssertTrue(startingView?.contains("Обзор, 0°") == true)

        let castle = app.buttons["lida.marker.castle"]
        XCTAssertTrue(castle.waitForExistence(timeout: 5))
        castle.tap()
        assertFocused("Лидский замок", in: app)
        XCTAssertEqual(map.value as? String, startingView)

        for (id, title) in [("gediminas", "Памятник Гедимину"), ("church", "Крестовоздвиженский костёл")] {
            app.buttons["lida.places"].tap()
            let place = app.buttons["lida.place.\(id)"]
            XCTAssertTrue(place.waitForExistence(timeout: 4))
            place.tap()
            assertFocused(title, in: app)
            XCTAssertEqual(map.value as? String, startingView)
        }
        app.buttons["destinations.back"].tap()
        XCTAssertTrue(app.buttons["destination.mir"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["destination.nesvizh"].exists)
        XCTAssertTrue(app.buttons["destination.lida"].exists)
    }

    @MainActor
    func testRotateZoomAndRestoreOverview() {
        let app = openAtlas()
        let map = app.otherElements["lida.map"]
        XCTAssertTrue(map.waitForExistence(timeout: 25))
        let startingView = map.value as? String

        let from = map.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.30))
        let to = map.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.30))
        from.press(forDuration: 0.14, thenDragTo: to)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", startingView ?? ""), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 4), .completed)

        app.buttons["lida.views"].tap()
        app.buttons["lida.view.270"].tap()
        XCTAssertTrue((map.value as? String)?.contains("270°") == true)
        for id in ["castle", "gediminas", "church"] {
            XCTAssertTrue(app.buttons["lida.marker.\(id)"].exists, id)
        }
        let west = map.value as? String
        app.buttons["lida.views"].tap()
        app.buttons["lida.zoom.in"].tap()
        XCTAssertNotEqual(map.value as? String, west)
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.reset"].tap()
        XCTAssertEqual(map.value as? String, startingView)
    }

    @MainActor
    func testCityCardsOpenTheirOwnScenesFromPreview() {
        let app = XCUIApplication()
        app.launchInDestinationList()
        for (city, ready) in [
            ("mir", "mir.scene"), ("nesvizh", "nesvizh.scene"), ("lida", "lida.map"),
            ("nesvizh", "nesvizh.scene"), ("mir", "mir.scene")
        ] {
            let card = app.buttons["destination.\(city)"]
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            if !card.isHittable { app.swipeUp() }
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            XCTAssertTrue(app.descendants(matching: .any)[ready].firstMatch.waitForExistence(timeout: 30), city)
            app.buttons["destinations.back"].tap()
        }
    }

    @MainActor
    private func openAtlas() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchInDestinationList()
        let lida = app.buttons["destination.lida"]
        XCTAssertTrue(lida.waitForExistence(timeout: 8))
        if !lida.isHittable { app.swipeUp() }
        lida.tap()
        return app
    }

    @MainActor
    private func assertFocused(_ title: String, in app: XCUIApplication) {
        let heading = app.staticTexts["lida.focus.title"]
        XCTAssertTrue(heading.waitForExistence(timeout: 4))
        XCTAssertEqual(heading.label, title)
        app.buttons["lida.overview"].tap()
        XCTAssertFalse(heading.exists)
    }
}
#endif
