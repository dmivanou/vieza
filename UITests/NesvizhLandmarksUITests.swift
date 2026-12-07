import XCTest

final class NesvizhLandmarksUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testOverviewSquareAndMonumentViews() throws {
        #if VIEZA_NESVIZH_LANDMARKS && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        let hall = app.buttons["marker.story.nesvizh.town-hall"]
        let camera = app.buttons["nesvizh.camera"]
        let atmosphere = app.buttons["nesvizh.atmosphere"]
        let overview = app.buttons["nesvizh.overview"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        for angle in [0, 90, 180, 270] {
            if angle != 0 {
                let option = app.buttons["nesvizh.angle.\(angle)"]
                openMenu(camera, revealing: option)
                option.tap()
            }
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            for marker in [palace, hall, app.buttons["marker.story.nesvizh.market-house"],
                           app.buttons["marker.story.nesvizh.corpus-christi"]] {
                waitForMarker(marker)
            }
            frame("overview-\(angle)")
            if angle == 0 {
                let gateID = "poi.nesvizh.osm.way.128273504"
                let gate = app.buttons["marker.\(gateID)"]
                let group = app.buttons["marker.cluster.\(gateID)"]
                if group.exists {
                    waitForMarker(group)
                    group.tap()
                    let row = app.buttons["place.\(gateID)"]
                    XCTAssertTrue(row.waitForExistence(timeout: 8))
                    row.tap()
                } else {
                    waitForMarker(gate)
                    gate.tap()
                }
                XCTAssertTrue(app.staticTexts["card.\(gateID)"].waitForExistence(timeout: 8))
                app.buttons["nesvizh.card.focus"].tap()
                waitForMarker(gate)
                XCTAssertTrue(gate.isSelected)
                overview.tap()
                waitForMarker(palace)
            }
        }

        let landmarks = [
            ("gate", "poi.nesvizh.osm.way.128273504"),
            ("tower", "poi.nesvizh.osm.relation.14560689"),
            ("convent", "poi.nesvizh.osm.node.1555819665"),
            ("budny", "poi.nesvizh.osm.node.974408122")
        ]
        for (name, id) in landmarks {
            openMenu(camera, revealing: app.buttons["nesvizh.monuments"])
            app.buttons["nesvizh.monuments"].tap()
            app.buttons["nesvizh.focus.\(id)"].tap()
            let marker = app.buttons["marker.\(id)"]
            waitForMarker(marker)
            XCTAssertTrue(marker.isSelected)
            frame("\(name)-day")
            let position = marker.frame
            for (time, title) in [("sunset", "Вечер"), ("night", "Ночь"), ("day", "День")] {
                let option = app.buttons["nesvizh.time.\(time)"]
                openMenu(atmosphere, revealing: option)
                option.tap()
                XCTAssertEqual(atmosphere.value as? String, title)
                waitForMarker(marker)
                XCTAssertEqual(marker.frame, position)
                if time != "day" { frame("\(name)-\(time)") }
            }
            marker.tap()
            XCTAssertTrue(app.staticTexts["card.\(id)"].waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["route"].isEnabled)
            app.buttons["nesvizh.card.focus"].tap()
            XCTAssertTrue(marker.waitForExistence(timeout: 8))
        }

        let map = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        let previousScale = map.value as? String
        let closer = app.buttons["Ближе"]
        openMenu(camera, revealing: closer)
        closer.tap()
        XCTAssertNotEqual(map.value as? String, previousScale)
        frame("budny-zoom")
        overview.tap()
        XCTAssertTrue(palace.waitForExistence(timeout: 8))

        app.buttons["nesvizh.places"].tap()
        let conventID = "poi.nesvizh.osm.node.1555819665"
        let row = app.buttons["place.\(conventID)"]
        for _ in 0..<5 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(app.staticTexts["card.\(conventID)"].waitForExistence(timeout: 8))
        app.buttons["nesvizh.card.focus"].tap()
        XCTAssertTrue(app.buttons["marker.\(conventID)"].waitForExistence(timeout: 8))

        app.buttons["nesvizh.places"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Симон Будный")
        let budnyID = "poi.nesvizh.osm.node.974408122"
        let budny = app.buttons["place.\(budnyID)"]
        XCTAssertTrue(budny.waitForExistence(timeout: 8))
        budny.tap()
        XCTAssertTrue(app.staticTexts["card.\(budnyID)"].waitForExistence(timeout: 8))
        app.buttons["nesvizh.card.focus"].tap()
        waitForMarker(app.buttons["marker.\(budnyID)"])
        #else
        throw XCTSkip("Ракурсы памятников включены в сборке 31.")
        #endif
    }

    func testSquareAndNightMonumentPresentation() throws {
        #if VIEZA_NESVIZH_LANDMARKS && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        let hall = app.buttons["marker.story.nesvizh.town-hall"]
        let camera = app.buttons["nesvizh.camera"]
        let overview = app.buttons["nesvizh.overview"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        let hallOnOverview = hall.frame
        camera.tap()
        app.buttons["nesvizh.focus.square-context"].tap()
        XCTAssertEqual(overview.value as? String, "Площадь и кварталы")
        waitForMarker(hall)
        XCTAssertNotEqual(hall.frame, hallOnOverview)
        frame("square-context")

        let budnyID = "poi.nesvizh.osm.node.974408122"
        camera.tap()
        app.buttons["nesvizh.monuments"].tap()
        app.buttons["nesvizh.focus.\(budnyID)"].tap()
        let monument = app.buttons["marker.\(budnyID)"]
        waitForMarker(monument)
        let position = monument.frame
        let atmosphere = app.buttons["nesvizh.atmosphere"]
        atmosphere.tap()
        app.buttons["nesvizh.time.night"].tap()
        XCTAssertEqual(atmosphere.value as? String, "Ночь")
        waitForMarker(monument)
        XCTAssertEqual(monument.frame, position)
        frame("budny-night-acceptance")
        #else
        throw XCTSkip("Ракурсы памятников включены в сборке 31.")
        #endif
    }

    func testParkViewsAreAccessibleFromCameraMenu() throws {
        #if VIEZA_NESVIZH_LANDMARKS && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        let camera = app.buttons["nesvizh.camera"]
        let overview = app.buttons["nesvizh.overview"]
        let map = app.descendants(matching: .any)["nesvizh.scene"].firstMatch
        for (id, title) in [("palace-park", "Дворцовый парк"), ("park-paths", "Парковые дорожки")] {
            let park = app.buttons["nesvizh.park-views"]
            openMenu(camera, revealing: park)
            park.tap()
            app.buttons["nesvizh.focus.\(id)"].tap()
            XCTAssertEqual(overview.value as? String, title)
            let available = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: overview)
            XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: 8), .completed)
            XCTAssertTrue(map.exists)
            frame(id)
        }
        overview.tap()
        waitForMarker(palace)
        #else
        throw XCTSkip("Парковые ракурсы включены в сборке 31.")
        #endif
    }

    private func frame(_ name: String) {
        let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        frame.name = name
        frame.lifetime = .keepAlways
        add(frame)
    }

    private func waitForMarker(_ marker: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: marker)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, marker.debugDescription)
    }

    private func openMenu(_ menu: XCUIElement, revealing entry: XCUIElement) {
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        menu.tap()
        if !entry.waitForExistence(timeout: 2) {
            menu.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
    }
}
