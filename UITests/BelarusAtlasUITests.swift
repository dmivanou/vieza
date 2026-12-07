import XCTest

#if VIEZA_BELARUS_ATLAS
final class BelarusAtlasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testRealGesturesDistinguishMirAndNesvizhAndRestoreMapFromAllCities() throws {
        let app = XCUIApplication()
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 25))
        let start = map.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.20))
        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.20))
        start.press(forDuration: 0.14, thenDragTo: end)
        let rotated = try XCTUnwrap(map.value as? String)
        XCTAssertFalse(rotated.hasPrefix("0°"), rotated)
        map.pinch(withScale: 1.3, velocity: 1)
        let pose = try XCTUnwrap(map.value as? String)
        let zoom = try XCTUnwrap(pose.split(separator: ",").last)
        let scale = try XCTUnwrap(Int(zoom.trimmingCharacters(in: CharacterSet(charactersIn: " %"))))
        XCTAssertGreaterThan(scale, 100, "A pinch-out across the marker overlay should increase map scale")
        for (city, title, scene) in [("mir", "Мир", "mir.scene"), ("nesvizh", "Несвиж", "nesvizh.scene"),
                                     ("lida", "Лида", "lida.map")] {
            let marker = app.buttons["destination.atlas.marker." + city]
            XCTAssertTrue(marker.isHittable, city)
            XCTAssertGreaterThanOrEqual(marker.frame.height, 44)
            marker.tap()
            let selection = app.staticTexts["destination.atlas.selection"]
            XCTAssertTrue(selection.waitForExistence(timeout: 3))
            XCTAssertEqual(selection.label, title)
            let open = app.buttons["destination.atlas.open"]
            XCTAssertTrue(open.isHittable)
            #if VIEZA_ATLAS_MINIATURES
            XCTAssertTrue(app.images["destination.atlas.card.preview." + city].exists)
            let summary = app.staticTexts["destination.atlas.card.summary"]
            XCTAssertTrue(summary.isHittable)
            XCTAssertFalse(summary.label.isEmpty)
            XCTAssertEqual(open.label, city == "lida" ? "Открыть Лиду" : "Открыть " + title)
            #else
            XCTAssertEqual(open.label, "Открыть " + title)
            #endif
            XCTAssertTrue(map.exists)
            open.tap()
            XCTAssertTrue(app.descendants(matching: .any)[scene].firstMatch.waitForExistence(timeout: 35), title)
            app.buttons["destinations.back"].tap()
            XCTAssertTrue(map.waitForExistence(timeout: 15))
            XCTAssertEqual(map.value as? String, pose)
            XCTAssertEqual(selection.label, title)
        }
    }

    @MainActor
    func testCaptureFourMatchingAtlasCamerasAtTwoScales() throws {
        let app = XCUIApplication()
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 25))
        let right = app.buttons["destination.atlas.control.right"]
        let zoom = app.buttons["destination.atlas.control.in"]
        let reset = app.buttons["destination.atlas.control.reset"]
        for (scaleName, scalePercent) in [("wide", 100), ("close", 246)] {
            reset.tap()
            if scalePercent != 100 {
                for _ in 0..<3 { zoom.tap() }
            }
            for degrees in [0, 90, 180, 270] {
                if degrees != 0 {
                    for _ in 0..<3 { right.tap() }
                }
                XCTAssertEqual(map.value as? String, "\(degrees)°, \(scalePercent) %")
                let capture = XCTAttachment(screenshot: app.screenshot())
                capture.name = "\(scaleName)-\(degrees)"
                capture.lifetime = .keepAlways
                add(capture)
            }
        }
    }

    @MainActor
    func testListAndAccessibleControlsRemainAvailable() throws {
        let app = XCUIApplication()
        app.launch()
        let map = app.otherElements["destination.atlas"]
        XCTAssertTrue(map.waitForExistence(timeout: 25))
        app.buttons["destination.atlas.control.right"].tap()
        app.buttons["destination.atlas.control.in"].tap()
        let pose = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(pose.hasPrefix("30°"))
        XCTAssertTrue(pose.hasSuffix("135 %"))
        app.buttons["Список"].tap()
        let mir = app.buttons["destination.mir"]
        XCTAssertTrue(mir.waitForExistence(timeout: 5))
        mir.tap()
        XCTAssertTrue(app.descendants(matching: .any)["mir.scene"].firstMatch.waitForExistence(timeout: 35))
        app.buttons["destinations.back"].tap()
        XCTAssertTrue(mir.waitForExistence(timeout: 5))
        app.buttons["Карта"].tap()
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertEqual(map.value as? String, pose)
        XCTAssertEqual(app.staticTexts["destination.atlas.selection"].label, "Мир")
    }
}
#endif
