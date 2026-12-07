#if VIEZA_ATLAS_MINSK
import XCTest

final class MinskAtlasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testTownHallAndSquareReturnToTheExactAtlasPose() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--atlas-route-qa-center"]
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))

        let neutral = app.staticTexts["destination.atlas.geography.minsk"]
        let landmark = app.buttons["destination.atlas.marker.minskTownHall"]
        XCTAssertTrue(neutral.exists)
        XCTAssertEqual(neutral.label, "Минск")
        XCTAssertEqual(landmark.label, "Минская ратуша")
        XCTAssertFalse(landmark.frame.intersects(neutral.frame))
        for city in ["mir", "nesvizh", "lida", "brestFortress", "minskTownHall"] {
            XCTAssertTrue(app.buttons["destination.atlas.marker." + city].isHittable)
        }

        app.buttons["destination.atlas.control.right"].tap()
        app.buttons["destination.atlas.control.in"].tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertEqual(pose, "30°, 135 %, X 16, Z -11")
        landmark.tap()
        let selected = app.staticTexts["destination.atlas.selection"]
        XCTAssertEqual(selected.label, "Минская ратуша")
        XCTAssertTrue(app.images["destination.atlas.card.preview.minskTownHall"].exists)

        let scene = app.otherElements["minsk.townHall.scene"]
        let back = app.buttons["destinations.back"]
        app.buttons["destination.atlas.place.minskTownHall"].tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertEqual(scene.value as? String, "Минская ратуша")
        app.buttons["minsk.square.open"].tap()
        XCTAssertEqual(scene.value as? String, "Площадь Свободы")
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Минская ратуша")

        app.buttons["destination.atlas.open"].tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertEqual(scene.value as? String, "Площадь Свободы")
        app.buttons["minsk.facade.open"].tap()
        XCTAssertEqual(scene.value as? String, "Минская ратуша")
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Минская ратуша")
    }

    @MainActor
    func testListRetainsFourDestinationsAndOpensMinsk() {
        let app = XCUIApplication()
        app.launchArguments = ["--destination-list"]
        app.launch()
        for city in ["mir", "nesvizh", "lida", "brestFortress", "minskTownHall"] {
            XCTAssertTrue(app.buttons["destination." + city].exists, city)
        }
        let row = app.buttons["destination.minskTownHall"]
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.tap()
        let scene = app.otherElements["minsk.townHall.scene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertEqual(scene.value as? String, "Площадь Свободы")
        app.buttons["destinations.back"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
    }
}
#endif
