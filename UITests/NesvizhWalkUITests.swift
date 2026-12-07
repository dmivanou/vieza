import XCTest

final class NesvizhWalkUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testWalkWithCafeReturnsToOriginalMap() throws {
        #if VIEZA_NESVIZH_WALK && targetEnvironment(simulator)
        let app = XCUIApplication()
        openCity(app)
        let camera = app.buttons["nesvizh.camera"]
        camera.tap()
        app.buttons["nesvizh.angle.90"].tap()
        app.buttons["nesvizh.walk.plan"].tap()

        let cafeID = "poi.nesvizh.osm.node.4273167290"
        let choice = app.buttons["nesvizh.walk.cafe.\(cafeID)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 8))
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        frame("plan-with-cafe")
        app.buttons["nesvizh.walk.start"].tap()

        waitForStep(0, in: app)
        frame("00-parking")
        let scene = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        app.buttons["nesvizh.walk.overview"].tap()
        XCTAssertEqual(scene.value as? String, "Весь путь")
        frame("whole-walk")
        app.buttons["nesvizh.walk.overview"].tap()
        camera.tap()
        app.buttons["nesvizh.walk.zoom-in"].tap()
        XCTAssertNotEqual(camera.value as? String, "Масштаб 100 процентов")
        frame("parking-zoom")

        for index in 1...4 {
            app.buttons["nesvizh.walk.next"].tap()
            waitForStep(index, in: app)
            frame("0\(index)-step")
            if app.staticTexts["nesvizh.walk.step.\(index)"].label.localizedStandardContains("Скарбница") {
                app.buttons["nesvizh.walk.place"].tap()
                XCTAssertTrue(app.staticTexts["card.\(cafeID)"].waitForExistence(timeout: 8))
                frame("cafe-card")
                app.buttons["nesvizh.sheet.done"].tap()
                waitForStep(index, in: app)
                app.buttons["nesvizh.walk.previous"].tap()
                waitForStep(index - 1, in: app)
                app.buttons["nesvizh.walk.next"].tap()
                waitForStep(index, in: app)
            }
        }

        for id in [385423664, 112500238] {
            camera.tap()
            let bridge = app.buttons["nesvizh.walk.bridge.\(id)"]
            XCTAssertTrue(bridge.exists)
            bridge.tap()
            waitForStep(4, in: app)
            frame("bridge-\(id)")
            camera.tap()
            app.buttons["nesvizh.walk.zoom-in"].tap()
            frame("bridge-\(id)-zoom")
        }
        app.buttons["nesvizh.walk.place"].tap()
        XCTAssertTrue(app.staticTexts["card.story.nesvizh.castle"].waitForExistence(timeout: 8))
        frame("palace-card")
        app.buttons["nesvizh.sheet.done"].tap()
        waitForStep(4, in: app)
        app.buttons["nesvizh.walk.finish"].tap()
        XCTAssertTrue(app.buttons["nesvizh.walk.plan"].waitForExistence(timeout: 8))
        XCTAssertEqual(camera.value as? String, "90°")
        XCTAssertTrue(app.buttons["marker.story.nesvizh.castle"].exists)
        frame("map-restored")
        #else
        throw XCTSkip("Прогулка Несвижа включена в сборке 32.")
        #endif
    }

    func testWalkWithoutCafeStartsFromParkingCard() throws {
        #if VIEZA_NESVIZH_WALK && targetEnvironment(simulator)
        let app = XCUIApplication()
        openCity(app)
        app.buttons["nesvizh.places"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Мицкевича")
        let parking = app.buttons["place.poi.nesvizh.osm.way.128272279"]
        XCTAssertTrue(parking.waitForExistence(timeout: 8))
        parking.tap()
        app.buttons["nesvizh.walk.parking"].tap()
        let noCafe = app.buttons["nesvizh.walk.cafe.none"]
        XCTAssertTrue(noCafe.waitForExistence(timeout: 8))
        XCTAssertTrue(noCafe.isSelected)
        let nesvizhCafe = app.buttons["nesvizh.walk.cafe.poi.nesvizh.osm.node.2333396880"]
        XCTAssertTrue(nesvizhCafe.exists)
        nesvizhCafe.tap()
        XCTAssertTrue(nesvizhCafe.isSelected)
        noCafe.tap()
        app.buttons["nesvizh.walk.start"].tap()

        for index in 0...3 {
            waitForStep(index, in: app)
            if index < 3 { app.buttons["nesvizh.walk.next"].tap() }
        }
        XCTAssertTrue(app.buttons["nesvizh.walk.finish"].exists)
        app.buttons["nesvizh.walk.exit"].tap()
        XCTAssertTrue(app.buttons["nesvizh.walk.plan"].waitForExistence(timeout: 8))
        #else
        throw XCTSkip("Прогулка Несвижа включена в сборке 32.")
        #endif
    }

    func testSecondCafeResumesWalkFromItsCard() throws {
        #if VIEZA_SCENE_ROUTES && targetEnvironment(simulator)
        let app = XCUIApplication()
        openCity(app)
        app.buttons["nesvizh.walk.plan"].tap()
        let cafeID = "poi.nesvizh.osm.node.2333396880"
        let choice = app.buttons["nesvizh.walk.cafe.\(cafeID)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 8))
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        app.buttons["nesvizh.walk.start"].tap()
        var visitedCafe = false
        for index in 0...4 {
            waitForStep(index, in: app)
            let stop = app.staticTexts["nesvizh.walk.step.\(index)"]
            if stop.label.localizedStandardContains("кафе") {
                app.buttons["nesvizh.walk.place"].tap()
                XCTAssertTrue(app.staticTexts["card.\(cafeID)"].waitForExistence(timeout: 8))
                app.buttons["nesvizh.sheet.done"].tap()
                waitForStep(index, in: app)
                visitedCafe = true
            }
            if index < 4 { app.buttons["nesvizh.walk.next"].tap() }
        }
        XCTAssertTrue(visitedCafe)
        app.buttons["nesvizh.walk.finish"].tap()
        waitForButton("nesvizh.walk.plan", in: app)
        #else
        throw XCTSkip("Проверка второго кафе добавлена в сборке 42.")
        #endif
    }

    private func openCity(_ app: XCUIApplication) {
        app.launchInDestinationList()
        let city = app.buttons["destination.nesvizh"]
        XCTAssertTrue(city.waitForExistence(timeout: 12))
        city.tap()
        waitForButton("nesvizh.walk.plan", in: app)
    }

    private func waitForButton(_ id: String, in app: XCUIApplication) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 40))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, id)
    }

    private func waitForStep(_ index: Int, in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["nesvizh.walk.step.\(index)"].waitForExistence(timeout: 10))
    }

    private func frame(_ name: String) {
        Thread.sleep(forTimeInterval: 0.25)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
