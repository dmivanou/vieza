#if VIEZA_ATLAS_PLACES
import XCTest

final class BelarusAtlasPlacesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testSixDirectPlacesReturnToTheSameMovedAtlasAndCityOpeningRemainsAvailable() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--atlas-route-qa-center"]
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))
        app.buttons["destination.atlas.control.right"].tap()
        app.buttons["destination.atlas.control.in"].tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertEqual(pose, "30°, 135 %, X 16, Z -11")

        let cases = [
            ("mir", "Мир", "mir.scene", "mir.atlas.focus",
             [("mirCastle", "Мирский замок"), ("mirSquare", "Площадь 17 Сентября")]),
            ("nesvizh", "Несвиж", "nesvizh.scene", "nesvizh.atlas.focus",
             [("nesvizhPalace", "Несвижский замок"), ("nesvizhTownHall", "Ратуша с торговыми рядами")]),
            ("lida", "Лида", "lida.map", "lida.focus.title",
             [("lidaCastle", "Лидский замок"), ("lidaChurch", "Крестовоздвиженский костёл")])
        ]
        for (city, title, sceneID, focusID, places) in cases {
            app.buttons["destination.atlas.marker." + city].tap()
            let selected = app.staticTexts["destination.atlas.selection"]
            XCTAssertEqual(selected.label, title)
            let scene = app.descendants(matching: .any)[sceneID].firstMatch
            let focus = app.descendants(matching: .any)[focusID].firstMatch
            for (place, name) in places {
                let shortcut = app.buttons["destination.atlas.place." + place]
                XCTAssertTrue(shortcut.isHittable, place)
                XCTAssertGreaterThanOrEqual(shortcut.frame.height, 44)
                shortcut.tap()
                XCTAssertTrue(scene.waitForExistence(timeout: 45), place)
                XCTAssertTrue(focus.waitForExistence(timeout: 10), place)
                XCTAssertEqual(focus.label, name)
                if place == "nesvizhPalace" {
                    XCTAssertEqual(scene.value as? String, "Масштаб 139 процентов")
                }
                let capture = XCTAttachment(screenshot: app.screenshot())
                capture.name = "place-" + place
                capture.lifetime = .keepAlways
                add(capture)
                app.buttons["destinations.back"].tap()
                XCTAssertTrue(map.waitForExistence(timeout: 15), place)
                XCTAssertEqual(map.value as? String, pose)
                XCTAssertEqual(selected.label, title)
            }
            app.buttons["destination.atlas.open"].tap()
            XCTAssertTrue(scene.waitForExistence(timeout: 45), city)
            XCTAssertFalse(focus.exists, city)
            app.buttons["destinations.back"].tap()
            XCTAssertTrue(map.waitForExistence(timeout: 15), city)
            XCTAssertEqual(map.value as? String, pose)
            XCTAssertEqual(selected.label, title)
        }
        app.buttons["Список"].tap()
        for city in ["mir", "nesvizh", "lida"] { XCTAssertTrue(app.buttons["destination." + city].exists) }
        app.buttons["Карта"].tap()
        XCTAssertEqual(map.value as? String, pose)
    }
    @MainActor
    func testNeighborMarkersKeepTheirOrderAfterPinchingPastTheCollision() {
        let app = XCUIApplication()
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))
        let mir = app.buttons["destination.atlas.marker.mir"]
        let nesvizh = app.buttons["destination.atlas.marker.nesvizh"]
        XCTAssertLessThan(mir.frame.midX, nesvizh.frame.midX)

        map.pinch(withScale: 1.4, velocity: 0.15)
        XCTAssertNotEqual(map.value as? String, "0°, 100 %")
        XCTAssertTrue(mir.isHittable)
        XCTAssertTrue(nesvizh.isHittable)
        XCTAssertLessThanOrEqual(mir.frame.midX, nesvizh.frame.midX)
        XCTAssertFalse(mir.frame.intersects(nesvizh.frame))
        mir.tap()
        XCTAssertEqual(app.staticTexts["destination.atlas.selection"].label, "Мир")
        nesvizh.tap()
        XCTAssertEqual(app.staticTexts["destination.atlas.selection"].label, "Несвиж")
    }
}
#endif
