import XCTest

final class NesvizhQuarterUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testMatchedQuarterViewsAndHalfTurn() throws {
        #if VIEZA_NESVIZH_BASE && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchArguments += ["--review-nesvizh-quarter"]
        let scene = enterNesvizh(app)
        let camera = app.buttons["nesvizh.camera"]
        for shot in ["front", "reverse", "approach"] {
            if shot != "front" { choose(app.buttons["nesvizh.quarter.review.\(shot)"], from: camera) }
            waitForValue("\(shot) 0°", on: scene)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker.")).count, 0)
            capture(shot)
        }
        choose(app.buttons["nesvizh.quarter.review.front"], from: camera)
        waitForValue("front 0°", on: scene)
        choose(app.buttons["nesvizh.quarter.review.sweep"], from: camera)
        waitForValue("front 180°", on: scene)
        capture("sweep-end")
        #else
        throw XCTSkip("The inspection camera requires the Nesvizh 34 or 35 simulator profile.")
        #endif
    }

    func testQuarterOpensFromCityAndKeepsCardsAndWalks() throws {
        #if VIEZA_NESVIZH_QUARTER && targetEnvironment(simulator)
        let app = XCUIApplication()
        let scene = enterNesvizh(app)
        let overview = app.buttons["nesvizh.overview"]
        let camera = app.buttons["nesvizh.camera"]
        XCTAssertEqual(overview.value as? String, "Общий план")
        choose(app.buttons["nesvizh.focus.town-hall-quarter"], from: camera)
        XCTAssertEqual(overview.value as? String, "Дворы Белорусской улицы")
        capture("quarter-user-entry")
        let initialAngle = try XCTUnwrap(camera.value as? String)
        let from = scene.coordinate(withNormalizedOffset: .init(dx: 0.28, dy: 0.65))
        let to = scene.coordinate(withNormalizedOffset: .init(dx: 0.65, dy: 0.65))
        from.press(forDuration: 0.05, thenDragTo: to)
        let turnedAngle = try XCTUnwrap(camera.value as? String)
        XCTAssertNotEqual(turnedAngle, initialAngle)
        app.buttons["nesvizh.places"].tap()
        let hall = app.buttons["place.story.nesvizh.town-hall"]
        XCTAssertTrue(hall.waitForExistence(timeout: 8))
        hall.tap()
        XCTAssertTrue(app.staticTexts["card.story.nesvizh.town-hall"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["Места"].firstMatch.tap()
        let done = app.buttons["nesvizh.sheet.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        done.tap()
        XCTAssertEqual(overview.value as? String, "Дворы Белорусской улицы")
        let walk = app.buttons["nesvizh.walk.plan"]
        XCTAssertTrue(walk.waitForExistence(timeout: 8))
        walk.tap()
        let start = app.buttons["nesvizh.walk.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        XCTAssertTrue(app.staticTexts["nesvizh.walk.step.0"].waitForExistence(timeout: 8))
        app.buttons["nesvizh.walk.exit"].tap()
        XCTAssertTrue(overview.waitForExistence(timeout: 8))
        XCTAssertEqual(overview.value as? String, "Дворы Белорусской улицы")
        XCTAssertEqual(camera.value as? String, turnedAngle)
        overview.tap()
        XCTAssertEqual(overview.value as? String, "Общий план")
        #else
        throw XCTSkip("The quarter entry point requires Nesvizh 35 on a simulator.")
        #endif
    }

    private func enterNesvizh(_ app: XCUIApplication) -> XCUIElement {
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 15))
        destination.tap()
        let scene = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        XCTAssertTrue(scene.waitForExistence(timeout: 40))
        return scene
    }

    private func choose(_ option: XCUIElement, from menu: XCUIElement) {
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        menu.tap()
        if !option.waitForExistence(timeout: 2) {
            menu.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(option.waitForExistence(timeout: 8))
        option.tap()
    }

    private func waitForValue(_ value: String, on scene: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: scene)
        let result = XCTWaiter.wait(for: [expectation], timeout: 12)
        XCTAssertEqual(result, .completed, "Expected \(value), received \(scene.value ?? "no value")")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
