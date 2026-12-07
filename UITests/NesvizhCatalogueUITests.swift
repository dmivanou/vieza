import XCTest

final class NesvizhCatalogueUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLayersClustersAndFocusFromSharedCard() throws {
        #if VIEZA_NESVIZH_ATMOSPHERE && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        let layers = app.buttons["nesvizh.layers"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        XCTAssertEqual(layers.value as? String, "0")
        let clusters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker.cluster."))
        #if !VIEZA_NESVIZH_LANDMARKS
        XCTAssertFalse(clusters.firstMatch.exists)
        #endif

        for category in ["cafe", "restaurant", "parking", "attraction"] {
            layers.tap()
            app.buttons["nesvizh.layer.\(category)"].tap()
        }
        XCTAssertEqual(layers.value as? String, "4")
        XCTAssertTrue(clusters.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(palace.isHittable)
        frame("catalogue-layers")
        clusters.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Места рядом"].waitForExistence(timeout: 6))
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "place.poi.nesvizh."))
        XCTAssertGreaterThanOrEqual(rows.count, 2)
        let clustered = rows.element(boundBy: 1)
        let clusteredID = String(clustered.identifier.dropFirst("place.".count))
        clustered.tap()
        try verifyFocusAndSharedCard(clusteredID, app: app)

        app.buttons["nesvizh.overview"].tap()
        app.buttons["nesvizh.places"].tap()
        let convent = "poi.nesvizh.osm.node.1555819665"
        let listRow = app.buttons["place.\(convent)"]
        for _ in 0..<5 where !listRow.isHittable { app.swipeUp() }
        XCTAssertTrue(listRow.isHittable)
        listRow.tap()
        try verifyFocusAndSharedCard(convent, app: app)
        frame("catalogue-place-focused")
        #else
        throw XCTSkip("Каталог 30 доступен в схеме Atmosphere на симуляторе.")
        #endif
    }

    private func verifyFocusAndSharedCard(_ id: String, app: XCUIApplication) throws {
        let card = app.staticTexts["card.\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["route"].isEnabled)
        app.buttons["nesvizh.card.focus"].tap()
        let marker = app.buttons["marker.\(id)"]
        XCTAssertTrue(marker.waitForExistence(timeout: 10))
        XCTAssertTrue(marker.isSelected)
        XCTAssertTrue(marker.isHittable)
        marker.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        app.buttons["nesvizh.sheet.done"].tap()
    }

    private func frame(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
