import XCTest

final class SceneRefinementUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testMirOverviewRotationAndZoom() throws {
        try checkOverview(
            city: "mir",
            cameraID: "camera.menu",
            markerID: "marker.story.mir.castle"
        )
    }

    func testNesvizhOverviewRotationAndZoom() throws {
        try checkOverview(
            city: "nesvizh",
            cameraID: "nesvizh.camera",
            markerID: "marker.story.nesvizh.castle"
        )
    }

    private func checkOverview(city: String, cameraID: String, markerID: String) throws {
        #if targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchArguments = ["-mir.lighting.phase", "evening"]
        app.launchInDestinationList()
        let destination = app.buttons["destination.\(city)"]
        XCTAssertTrue(destination.waitForExistence(timeout: 12))
        destination.tap()

        let camera = app.buttons[cameraID]
        let marker = app.buttons[markerID]
        let scene = app.descendants(matching: .any)["\(city).scene"].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 60))
        XCTAssertTrue(scene.waitForExistence(timeout: 10))
        XCTAssertEqual(camera.value as? String, "0°")
        let visible = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker."))
            .allElementsBoundByIndex.map(\.frame)
        let candidates = [0.63, 0.53, 0.73].map {
            scene.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: $0))
        }
        let start = try XCTUnwrap(candidates.first { candidate in
            visible.allSatisfy { !$0.insetBy(dx: -8, dy: -8).contains(candidate.screenPoint) }
        })
        let before = marker.frame
        start.press(forDuration: 0.10, thenDragTo: start.withOffset(CGVector(dx: 78, dy: 0)))
        let rotated = try XCTUnwrap(camera.value as? String)
        XCTAssertNotEqual(rotated, "0°")

        let settled = marker.frame
        let scaleBefore = scene.value as? String
        scene.pinch(withScale: 1.18, velocity: 1)
        XCTAssertEqual(camera.value as? String, rotated)
        XCTAssertTrue(marker.exists)
        let zoomed = marker.frame
        if city == "nesvizh" {
            XCTAssertNotEqual(scene.value as? String, scaleBefore)
        } else {
            XCTAssertGreaterThan(hypot(zoomed.midX - settled.midX, zoomed.midY - settled.midY), 2)
        }
        print("SCENE_CONTROL \(city) angle=\(rotated) initial=\(before.integral) rotated=\(settled.integral) zoomed=\(zoomed.integral)")
        #else
        throw XCTSkip("Overview comparison runs in the iOS Simulator.")
        #endif
    }
}
