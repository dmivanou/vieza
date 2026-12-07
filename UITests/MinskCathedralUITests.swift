#if VIEZA_ATLAS_MINSK_CATHEDRAL
import XCTest

final class MinskCathedralUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testCathedralSharesMinskDestinationAndRestoresTheShiftedAtlas() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--atlas-route-qa-center"]
        app.launch()

        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 35))
        let markers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "destination.atlas.marker."))
        XCTAssertEqual(markers.count, 5)
        app.buttons["destination.atlas.control.right"].tap()
        app.buttons["destination.atlas.control.in"].tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertEqual(pose, "30°, 135 %, X 16, Z -11")

        app.buttons["destination.atlas.marker.minskTownHall"].tap()
        let selected = app.staticTexts["destination.atlas.selection"]
        let cathedral = app.buttons["destination.atlas.place.minskCathedral"]
        let hall = app.buttons["destination.atlas.place.minskTownHall"]
        let openSquare = app.buttons["destination.atlas.open"]
        XCTAssertTrue(cathedral.isHittable)
        XCTAssertTrue(cathedral.label.contains("Мариинский собор"))
        XCTAssertGreaterThanOrEqual(cathedral.frame.height, 56)
        XCTAssertTrue(hall.isHittable)
        XCTAssertGreaterThanOrEqual(cathedral.frame.minY, hall.frame.maxY)
        XCTAssertLessThanOrEqual(cathedral.frame.maxY, openSquare.frame.minY)
        cathedral.tap()

        let scene = app.otherElements["minsk.townHall.scene"]
        let back = app.buttons["destinations.back"]
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertTrue(app.staticTexts["Минск"].exists)
        XCTAssertEqual(scene.value as? String, "Мариинский собор")
        XCTAssertTrue(app.staticTexts["minsk.cathedral.title"].exists)
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Минская ратуша")

        openSquare.tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 35))
        XCTAssertTrue(app.staticTexts["Минск"].exists)
        XCTAssertEqual(scene.value as? String, "Площадь Свободы")
        let hallButton = app.buttons["minsk.facade.open"]
        let cathedralButton = app.buttons["minsk.cathedral.open"]
        XCTAssertTrue(hallButton.isHittable)
        XCTAssertTrue(cathedralButton.isHittable)
        XCTAssertFalse(hallButton.frame.intersects(cathedralButton.frame))
        cathedralButton.tap()
        XCTAssertEqual(scene.value as? String, "Мариинский собор")
        app.buttons["minsk.square.open"].tap()
        XCTAssertEqual(scene.value as? String, "Площадь Свободы")
        hallButton.tap()
        XCTAssertEqual(scene.value as? String, "Минская ратуша")
        back.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(selected.label, "Минская ратуша")
    }
}
#endif
