import XCTest

final class NesvizhAtmosphereUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testTimeKeepsCameraAndMixerStopsAndRestarts() throws {
        #if VIEZA_NESVIZH_ATMOSPHERE && targetEnvironment(simulator)
        let app = XCUIApplication()
        app.launchArguments += ["--nesvizh-audio-probe", "--nesvizh-audio-pcm"]
        app.launchInDestinationList()
        let destination = app.buttons["destination.nesvizh"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        let palace = app.buttons["marker.story.nesvizh.castle"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        let camera = app.buttons["nesvizh.camera"]
        let time = app.buttons["nesvizh.atmosphere"]

        time.tap()
        if app.buttons["Включить звуки"].exists {
            app.buttons["Включить звуки"].tap()
        } else {
            app.buttons["День"].tap()
        }

        camera.tap()
        app.buttons["90° · Восток"].tap()
        XCTAssertEqual(camera.value as? String, "90°")
        let palaceFrame = palace.frame
        let times = [("День", "day"), ("Вечер", "sunset"), ("Ночь", "night")]
        for (title, name) in times {
            chooseTime(title, in: app)
            XCTAssertEqual(camera.value as? String, "90°")
            XCTAssertEqual(palace.frame, palaceFrame)
            collectMixerWindow()
            frame("overview-\(name)")
        }
        for (title, angle) in [("0° · Юг", 0), ("180° · Север", 180), ("270° · Запад", 270)] {
            camera.tap()
            app.buttons[title].tap()
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            collectMixerWindow()
            frame("overview-night-\(angle)")
        }

        camera.tap()
        app.buttons["Двор дворца"].tap()
        for (title, name) in times {
            chooseTime(title, in: app)
            XCTAssertEqual(camera.value as? String, "Двор дворца")
            collectMixerWindow()
            frame("courtyard-\(name)")
        }

        #if VIEZA_SCENE_ATMOSPHERE
        camera.tap()
        app.buttons["nesvizh.park-views"].tap()
        app.buttons["nesvizh.focus.park-paths"].tap()
        for (title, name) in times.dropFirst() {
            chooseTime(title, in: app)
            XCTAssertEqual(camera.value as? String, "Парковые дорожки")
            collectMixerWindow()
            frame("park-paths-\(name)")
        }
        #endif

        camera.tap()
        app.buttons["Торговые ряды крупно"].tap()
        for (title, name) in times {
            chooseTime(title, in: app)
            XCTAssertEqual(camera.value as? String, "Торговые ряды крупно")
            collectMixerWindow()
            frame("square-\(name)")
        }

        time.tap()
        app.buttons["Выключить звуки"].tap()
        collectMixerWindow()
        time.tap()
        app.buttons["Включить звуки"].tap()
        collectMixerWindow()

        XCUIDevice.shared.press(.home)
        collectMixerWindow()
        app.activate()
        XCTAssertEqual(time.value as? String, "Ночь")
        XCTAssertEqual(camera.value as? String, "Торговые ряды крупно")
        collectMixerWindow()

        camera.tap()
        app.buttons["Ратуша крупно"].tap()
        let hall = app.buttons["marker.story.nesvizh.town-hall"]
        XCTAssertTrue(hall.waitForExistence(timeout: 8))
        hall.tap()
        let toPalace = app.buttons["nesvizh.card.palace"]
        XCTAssertTrue(toPalace.waitForExistence(timeout: 8))
        toPalace.tap()
        XCTAssertTrue(palace.waitForExistence(timeout: 8))
        collectMixerWindow()
        frame("palace-approach-night")
        let approachFrame = palace.frame
        chooseTime("Вечер", in: app)
        XCTAssertEqual(palace.frame, approachFrame)
        collectMixerWindow()
        frame("palace-approach-sunset")

        app.buttons["destinations.back"].tap()
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        collectMixerWindow()
        destination.tap()
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        XCTAssertEqual(time.value as? String, "День")
        collectMixerWindow()
        app.buttons["destinations.back"].tap()
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        collectMixerWindow()
        #else
        throw XCTSkip("Свет и измерение микшера доступны в схеме Atmosphere на симуляторе.")
        #endif
    }

    private func chooseTime(_ title: String, in app: XCUIApplication) {
        let time = app.buttons["nesvizh.atmosphere"]
        time.tap()
        app.buttons[title].tap()
        XCTAssertEqual(time.value as? String, title)
    }

    // Let the mixer deliver multiple PCM buffers and settle the scene's gain ramps.
    private func collectMixerWindow() {
        let interval = expectation(description: "PCM sample window")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { interval.fulfill() }
        wait(for: [interval], timeout: 3)
    }

    private func frame(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
