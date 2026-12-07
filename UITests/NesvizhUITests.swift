import XCTest

final class NesvizhUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testNormalStartAnglesAndPalace() throws {
        #if VIEZA_DESTINATIONS && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        frame("01-destinations")
        destination.tap()
        let camera = app.buttons["nesvizh.camera"]
        let map = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        let palace = app.buttons["marker.story.nesvizh.castle"]
        let hall = app.buttons["marker.story.nesvizh.town-hall"]
        let marketHouse = app.buttons["marker.story.nesvizh.market-house"]
        let church = app.buttons["marker.story.nesvizh.corpus-christi"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        XCTAssertEqual(camera.value as? String, "0°")

        let angles = [(0, "Юг"), (90, "Восток"), (180, "Север"), (270, "Запад")]
        for (angle, name) in angles {
            if angle != 0 {
                camera.tap()
                app.buttons["\(angle)° · \(name)"].tap()
                XCTAssertEqual(camera.value as? String, "\(angle)°")
            }
            waitUntilHittable(palace)
            for marker in [palace, hall, marketHouse, church] {
                XCTAssertTrue(marker.isHittable, "Маркер \(marker) на \(angle)°")
                XCTAssertGreaterThanOrEqual(marker.frame.width, 44)
                XCTAssertGreaterThanOrEqual(marker.frame.height, 44)
            }
            XCTAssertFalse(hall.frame.intersects(marketHouse.frame))
            frame("02-overview-\(angle)")
        }

        let overview = app.buttons["nesvizh.overview"]
        overview.tap()
        marketHouse.tap()
        XCTAssertTrue(app.staticTexts["card.story.nesvizh.market-house"].waitForExistence(timeout: 8))
        app.buttons["nesvizh.sheet.done"].tap()
        waitUntilHittable(church)
        church.tap()
        XCTAssertTrue(app.staticTexts["card.story.nesvizh.corpus-christi"].waitForExistence(timeout: 8))
        app.buttons["nesvizh.sheet.done"].tap()
        XCTAssertTrue(camera.exists)
        camera.tap()
        app.buttons["Ратуша крупно"].tap()
        XCTAssertEqual(overview.value as? String, "Ратуша")
        waitUntilHittable(hall)
        frame("03-town-hall")
        hall.tap()
        XCTAssertTrue(app.staticTexts["card.story.nesvizh.town-hall"].waitForExistence(timeout: 10))
        let go = app.buttons["nesvizh.card.palace"]
        XCTAssertTrue(go.isHittable)
        XCTAssertFalse(app.buttons["route"].isEnabled)
        frame("04-town-hall-card")
        go.tap()
        let ready = NSPredicate(format: "value == %@", "Дворец")
        let arrival = XCTNSPredicateExpectation(predicate: ready, object: overview)
        XCTAssertEqual(XCTWaiter.wait(for: [arrival], timeout: 10), .completed)
        waitUntilHittable(palace)
        XCTAssertTrue(palace.isSelected)
        XCTAssertFalse(hall.exists)
        frame("05-palace")
        palace.tap()
        XCTAssertTrue(app.staticTexts["card.story.nesvizh.castle"].waitForExistence(timeout: 10))
        app.buttons["nesvizh.sheet.done"].tap()
        overview.tap()
        XCTAssertEqual(overview.value as? String, "Общий план")
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(hall.isHittable)
        let start = map.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.78))
        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.78))
        start.press(forDuration: 0.08, thenDragTo: end)
        XCTAssertNotEqual(camera.value as? String, "0°")
        overview.tap()
        let initialScale = map.value as? String
        map.pinch(withScale: 1.35, velocity: 1)
        XCTAssertNotEqual(map.value as? String, initialScale)
        app.buttons["destinations.back"].tap()
        let mir = app.buttons["destination.mir"]
        XCTAssertTrue(mir.waitForExistence(timeout: 10))
        mir.tap()
        XCTAssertTrue(app.buttons["camera.menu"].waitForExistence(timeout: 35))
        #else
        throw XCTSkip("Сценарий выбора города доступен в профиле Destinations на симуляторе.")
        #endif
    }

    func testCloseViewsFromCameraMenu() throws {
        #if VIEZA_NESVIZH_HORIZON && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let camera = app.buttons["nesvizh.camera"]
        let overview = app.buttons["nesvizh.overview"]
        let palace = app.buttons["marker.story.nesvizh.castle"]
        let hall = app.buttons["marker.story.nesvizh.town-hall"]
        let map = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        XCTAssertTrue(palace.waitForExistence(timeout: 40))

        for (title, capture) in [("Двор дворца", "06-court-detail"), ("Торговые ряды крупно", "07-arcade-detail")] {
            camera.tap()
            app.buttons[title].tap()
            XCTAssertEqual(camera.value as? String, title)
            XCTAssertTrue(map.exists)
            XCTAssertFalse(palace.exists)
            XCTAssertFalse(hall.exists)
            frame(capture)
        }

        overview.tap()
        waitUntilHittable(palace)
        XCTAssertTrue(hall.isHittable)
        XCTAssertEqual(overview.value as? String, "Общий план")
        let originalScale = map.value as? String
        camera.tap()
        app.buttons["Дальше"].tap()
        XCTAssertNotEqual(map.value as? String, originalScale)
        frame("08-overview-zoomed-out")
        #else
        throw XCTSkip("Крупные планы доступны в профиле Nesvizh на симуляторе.")
        #endif
    }

    private func waitUntilHittable(_ element: XCUIElement) {
        let ready = NSPredicate(format: "hittable == true")
        let appearance = XCTNSPredicateExpectation(predicate: ready, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [appearance], timeout: 8), .completed, "\(element)")
    }

    private func frame(_ name: String) {
        let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        frame.name = name
        frame.lifetime = .keepAlways
        add(frame)
    }
}
