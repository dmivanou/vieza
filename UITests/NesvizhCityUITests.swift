import XCTest

final class NesvizhCityUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testHorizonOverviewAtFourAnglesAndThreePhases() throws {
        #if VIEZA_MIR_QUARTER && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 12))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        XCTAssertTrue(palace.waitForExistence(timeout: 60))
        let camera = app.buttons["nesvizh.camera"]
        let atmosphere = app.buttons["nesvizh.atmosphere"]
        let overview = app.buttons["nesvizh.overview"]
        XCTAssertEqual(overview.value as? String, "Общий план")
        for angle in [0, 90, 180, 270] {
            if angle != 0 { openMenu(camera, revealing: app.buttons["nesvizh.angle.\(angle)"]) }
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            waitForMarker(palace)
            let palaceFrame = palace.frame
            for (phase, title) in [("day", "День"), ("sunset", "Вечер"), ("night", "Ночь")] {
                if atmosphere.value as? String != title {
                    openMenu(atmosphere, revealing: app.buttons["nesvizh.time.\(phase)"])
                }
                XCTAssertEqual(atmosphere.value as? String, title)
                XCTAssertEqual(camera.value as? String, "\(angle)°")
                XCTAssertEqual(palace.frame, palaceFrame)
                frame("nesvizh-horizon-\(angle)-\(phase)")
            }
        }
        openMenu(camera, revealing: app.buttons["nesvizh.focus.wide-overview"])
        XCTAssertEqual(overview.value as? String, "Город крупнее")
        XCTAssertNotEqual(palace.frame, CGRect.zero)
        frame("nesvizh-horizon-city-close-night")
        overview.tap()
        XCTAssertEqual(overview.value as? String, "Общий план")
        XCTAssertTrue(app.buttons["nesvizh.walk.plan"].isHittable)
        #else
        throw XCTSkip("Nesvizh horizon comparisons require a combined-city simulator build.")
        #endif
    }

    func testHorizonAtMaximumZoomOut() throws {
        #if VIEZA_NESVIZH_CONTEXT && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 12))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        XCTAssertTrue(palace.waitForExistence(timeout: 60))
        let camera = app.buttons["nesvizh.camera"]
        let map = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        for _ in 0..<3 { openMenu(camera, revealing: app.buttons["Дальше"]) }
        for angle in [0, 90, 180, 270] {
            if angle != 0 { openMenu(camera, revealing: app.buttons["nesvizh.angle.\(angle)"]) }
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            XCTAssertEqual(map.value as? String, "Масштаб 42 процентов")
            frame("nesvizh-horizon-far-\(angle)-day")
        }
        app.buttons["nesvizh.overview"].tap()
        XCTAssertEqual(map.value as? String, "Масштаб 100 процентов")
        #else
        throw XCTSkip("The distant landscape requires build 38.")
        #endif
    }

    func testCompactOverviewKeepsFourAnchorsAndOffersWideView() throws {
        #if VIEZA_NESVIZH_CITY && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let camera = app.buttons["nesvizh.camera"]
        let overview = app.buttons["nesvizh.overview"]
        let original = [
            "story.nesvizh.castle", "story.nesvizh.town-hall",
            "story.nesvizh.market-house", "story.nesvizh.corpus-christi"
        ].map { app.buttons["marker.\($0)"] }
        XCTAssertTrue(original[0].waitForExistence(timeout: 40))
        for angle in [0, 90, 180, 270] {
            if angle != 0 {
                camera.tap()
                app.buttons["nesvizh.angle.\(angle)"].tap()
            }
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            for marker in original {
                waitForMarker(marker)
            }
            frame("nesvizh-\(angle)-day")
        }
        let palace = original[0]
        let compactPosition = palace.frame
        app.buttons["nesvizh.atmosphere"].tap()
        app.buttons["nesvizh.time.night"].tap()
        XCTAssertEqual(app.buttons["nesvizh.atmosphere"].value as? String, "Ночь")
        XCTAssertEqual(palace.frame, compactPosition)
        frame("nesvizh-270-night")

        camera.tap()
        app.buttons["nesvizh.focus.wide-overview"].tap()
        #if VIEZA_NESVIZH_BASE
        XCTAssertEqual(overview.value as? String, "Город крупнее")
        #else
        XCTAssertEqual(overview.value as? String, "Весь Несвиж")
        #endif
        waitForMarker(palace)
        XCTAssertNotEqual(palace.frame, compactPosition)
        frame("nesvizh-wide")
        overview.tap()
        XCTAssertEqual(overview.value as? String, "Общий план")
        XCTAssertTrue(app.buttons["nesvizh.walk.plan"].isHittable)
        #if VIEZA_NESVIZH_BASE
        XCTAssertEqual(camera.value as? String, "0°")
        waitForMarker(palace)
        camera.tap()
        app.buttons["Ближе"].tap()
        let map = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        XCTAssertNotEqual(map.value as? String, "Масштаб 100 процентов")
        overview.tap()
        XCTAssertEqual(map.value as? String, "Масштаб 100 процентов")
        waitForMarker(palace)
        frame("nesvizh-overview-reset")
        #endif
        #else
        throw XCTSkip("Кадрирование общего плана включено в сборке 33.")
        #endif
    }

    func testNightOverviewFromTheEast() throws {
        #if VIEZA_NESVIZH_CITY && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let nesvizh = app.buttons["destination.nesvizh"]
        XCTAssertTrue(nesvizh.waitForExistence(timeout: 10))
        nesvizh.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        let townHall = app.buttons["marker.story.nesvizh.town-hall"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        app.buttons["nesvizh.camera"].tap()
        app.buttons["nesvizh.angle.90"].tap()
        waitForMarker(townHall)
        waitForMarker(palace)
        let dayPositions = [townHall.frame, palace.frame]
        let atmosphere = app.buttons["nesvizh.atmosphere"]
        atmosphere.tap()
        app.buttons["nesvizh.time.night"].tap()
        XCTAssertEqual(atmosphere.value as? String, "Ночь")
        waitForMarker(townHall)
        waitForMarker(palace)
        XCTAssertEqual([townHall.frame, palace.frame], dayPositions)
        frame("nesvizh-90-night")
        #else
        throw XCTSkip("Проверка ночного общего плана относится к сборке 33.")
        #endif
    }

    private func waitForMarker(_ marker: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: marker)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, marker.identifier)
    }

    private func openMenu(_ menu: XCUIElement, revealing option: XCUIElement) {
        menu.tap()
        if !option.waitForExistence(timeout: 2) {
            menu.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(option.waitForExistence(timeout: 8))
        option.tap()
    }

    private func frame(_ name: String) {
        Thread.sleep(forTimeInterval: 0.45)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
