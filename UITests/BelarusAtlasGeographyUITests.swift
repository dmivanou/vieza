#if VIEZA_ATLAS_GEOGRAPHY
import XCTest

final class BelarusAtlasGeographyUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testOverviewLabelsYieldToDestinationsAndFadeIntoRiverScale() {
        let app = XCUIApplication()
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 25))
        for city in ["minsk", "brest", "vitebsk", "gomel", "grodno", "mogilev"] {
            XCTAssertTrue(app.staticTexts["destination.atlas.geography." + city].exists, city)
        }
        XCTAssertFalse(app.staticTexts["destination.atlas.geography.neman"].exists)
        let right = app.buttons["destination.atlas.control.right"]
        for _ in 0..<3 { right.tap() }
        for city in ["mir", "nesvizh"] {
            let badge = app.buttons["destination.atlas.marker." + city]
            XCTAssertTrue(badge.isHittable)
            badge.tap()
            XCTAssertTrue(app.buttons["destination.atlas.open"].isHittable)
        }
        for _ in 0..<3 { app.buttons["destination.atlas.control.in"].tap() }
        XCTAssertEqual(map.value as? String, "90°, 246 %")
        XCTAssertFalse(app.staticTexts["destination.atlas.geography.minsk"].exists)
    }

    @MainActor
    func testSixRiverLabelsSurviveRotationAtPublishedControlPositions() {
        let app = XCUIApplication()
        let rivers = [
            ("dnieper", "Днепр"), ("pripyat", "Припять"), ("daugava", "Западная Двина"),
            ("neman", "Неман"), ("berezina", "Березина"), ("sozh", "Сож")
        ]
        for (id, name) in rivers {
            app.launchArguments = ["--atlas-river=" + id]
            app.launch()
            let map = app.otherElements["destination.atlas"]
            XCTAssertTrue(map.waitForExistence(timeout: 25))
            XCTAssertEqual(map.value as? String, "0°, 246 %")
            let river = app.staticTexts["destination.atlas.geography." + id]
            XCTAssertTrue(river.waitForExistence(timeout: 5), name)
            XCTAssertEqual(river.label, name)
            let frame = river.frame
            app.buttons["destination.atlas.control.right"].tap()
            XCTAssertEqual(map.value as? String, "30°, 246 %")
            XCTAssertTrue(river.exists, name)
            XCTAssertNotEqual(river.frame, frame, name)
            if id == "neman" {
                let capture = XCTAttachment(screenshot: app.screenshot())
                capture.name = "neman-30-246"
                capture.lifetime = .keepAlways
                add(capture)
            }
            app.terminate()
        }
    }
}
#endif
