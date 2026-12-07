import XCTest

final class SceneNavigationUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testMirFocusFromMarkerAndListReturnsToOverview() throws {
        #if VIEZA_SCENE_NAVIGATION && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        app.buttons["destination.mir"].tap()
        let marker = app.buttons["marker.story.mir.castle"]
        XCTAssertTrue(marker.waitForExistence(timeout: 60))
        marker.tap()
        let card = app.staticTexts["card.story.mir.castle"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(card.frame.minY, app.frame.height * 0.37)
        attach(app, "mir-open-card")
        app.buttons["place.card.done"].tap()
        let focused = app.descendants(matching: .any)["mir.focused-place"].firstMatch
        XCTAssertTrue(focused.waitForExistence(timeout: 8))
        XCTAssertTrue(focused.label.contains("Мирский замок"))
        XCTAssertTrue(marker.isHittable)
        app.buttons["camera.north"].tap()
        XCTAssertFalse(focused.exists)
        app.buttons["open.places"].tap()
        let castle = app.buttons["place.story.mir.castle"]
        XCTAssertTrue(castle.waitForExistence(timeout: 8))
        castle.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(card.frame.minY, app.frame.height * 0.37)
        let panelDone = app.buttons["explore.panel.done"]
        if !panelDone.isHittable { app.navigationBars.buttons["Места"].firstMatch.tap() }
        panelDone.tap()
        XCTAssertTrue(focused.waitForExistence(timeout: 8))
        attach(app, "mir-castle-focus")
        #else
        throw XCTSkip("Map navigation requires build 39 on a simulator.")
        #endif
    }

    func testNesvizhFocusFromMarkerAndListReturnsToOverview() throws {
        #if VIEZA_SCENE_NAVIGATION && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        app.buttons["destination.nesvizh"].tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        XCTAssertTrue(palace.waitForExistence(timeout: 60))
        palace.tap()
        let card = app.staticTexts["card.story.nesvizh.castle"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(card.frame.minY, app.frame.height * 0.37)
        attach(app, "nesvizh-open-card")
        app.buttons["nesvizh.sheet.done"].tap()
        let focused = app.descendants(matching: .any)["nesvizh.focused-place"].firstMatch
        XCTAssertTrue(focused.waitForExistence(timeout: 8))
        XCTAssertTrue(focused.label.contains("Несвижский замок"))
        XCTAssertTrue(palace.exists)
        #if VIEZA_SCENE_REFINEMENT
        XCTAssertEqual(palace.frame.width, 46, accuracy: 1)
        XCTAssertEqual(palace.frame.height, 46, accuracy: 1)
        #endif
        palace.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        app.buttons["nesvizh.sheet.done"].tap()
        app.buttons["nesvizh.overview"].tap()
        XCTAssertFalse(focused.exists)
        app.buttons["nesvizh.places"].tap()
        let hall = app.buttons["place.story.nesvizh.town-hall"]
        XCTAssertTrue(hall.waitForExistence(timeout: 8))
        hall.tap()
        let hallCard = app.staticTexts["card.story.nesvizh.town-hall"]
        XCTAssertTrue(hallCard.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(hallCard.frame.minY, app.frame.height * 0.37)
        app.navigationBars.buttons["Места"].firstMatch.tap()
        app.buttons["nesvizh.sheet.done"].tap()
        XCTAssertTrue(focused.waitForExistence(timeout: 8))
        XCTAssertTrue(focused.label.localizedCaseInsensitiveContains("ратуш"))
        attach(app, "nesvizh-town-hall-focus")
        #else
        throw XCTSkip("Map navigation requires build 39 on a simulator.")
        #endif
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
