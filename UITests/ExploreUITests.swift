import XCTest

final class ExploreUITests: XCTestCase {
    var app: XCUIApplication!
    private var usesPond: Bool {
        #if VIEZA_WATER
        true
        #else
        false
        #endif
    }
    private var usesFullscreen: Bool {
        #if VIEZA_FULLSCREEN
        true
        #else
        false
        #endif
    }
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }
    func launch(_ arguments: [String] = []) {
        app.launchArguments = ["-scene-prototype"] + arguments
        launchMir()
        XCTAssertTrue(app.buttons["open.places"].waitForExistence(timeout: 30))
    }
    private func launchMir() {
        app.launchInDestinationList()
        #if VIEZA_DESTINATIONS
        let mir = app.buttons["destination.mir"]
        XCTAssertTrue(mir.waitForExistence(timeout: 12))
        mir.tap()
        #endif
    }
    func testMirSquareComparisonFrames() throws {
        try captureMirComparison(initial: "squareNorth", angles: ["squareEast", "squareSouth", "squareWest"])
    }

    func testMirQuarterDetailFrames() throws {
        try captureMirComparison(initial: "squareMarket", angles: ["squareYards", "mirumApproach", "mirumThreshold", "mirumGallery"], showNight: true)
    }

    private func captureMirComparison(initial: String, angles: [String], showNight: Bool = false) throws {
        #if VIEZA_NESVIZH_QUARTER_PARKING && targetEnvironment(simulator)
        app.launchArguments = ["-qa-mir-square", "-city-view", initial, "-mir.lighting.phase", "evening"]
        launchMir()
        let camera = app.buttons["camera.menu"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: camera)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 60), .completed)
        func choose(_ id: String) {
            camera.tap()
            let control = app.buttons[id]
            XCTAssertTrue(control.waitForExistence(timeout: 10), id)
            for _ in 0..<3 where !control.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
            XCTAssertTrue(control.isHittable, id)
            control.tap()
            XCTAssertTrue(camera.waitForExistence(timeout: 8))
        }
        attachFrame("\(initial)-evening")
        for id in angles {
            choose("city.camera.\(id)")
            attachFrame("\(id)-evening")
        }
        if showNight {
            choose("camera.light.night")
            attachFrame("mirumGallery-night")
        }
        #else
        throw XCTSkip("Mir square captures use the combined-city profiles 36 and later.")
        #endif
    }
    func testMirGalleryApproachRecording() throws {
        #if VIEZA_NESVIZH_QUARTER_PARKING && targetEnvironment(simulator)
        app.launchArguments = ["-qa-mir-square", "-city-view", "mirumApproach", "-mir.lighting.phase", "evening"]
        launchMir()
        let camera = app.buttons["camera.menu"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: camera)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 60), .completed)
        attachFrame("approach-start")
        camera.tap()
        let motion = app.buttons["city.camera.gallery-motion"]
        XCTAssertTrue(motion.waitForExistence(timeout: 10))
        for _ in 0..<3 where !motion.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        motion.tap()
        let ended = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Подход завершён"), object: camera)
        XCTAssertEqual(XCTWaiter.wait(for: [ended], timeout: 20), .completed)
        attachFrame("approach-end")
        #else
        throw XCTSkip("Mir gallery captures use the combined-city profiles 36 and later.")
        #endif
    }
    func testListCastleHistoryAndReturn() {
        launch()
        app.buttons["open.places"].tap()
        app.buttons["place.story.mir.castle"].tap()
        XCTAssertTrue(app.staticTexts["card.story.mir.castle"].waitForExistence(timeout: 5))
        app.buttons["open.history"].tap()
        XCTAssertTrue(app.staticTexts["В 2000 году Мирский замок включили в Список всемирного наследия."].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["route.unavailable"].exists)
    }
    func testMarkerAndListShareRestaurant() {
        launch()
        let marker = app.buttons["marker.poi.mir.004"]
        XCTAssertTrue(marker.waitForExistence(timeout: 30))
        marker.tap()
        XCTAssertTrue(app.staticTexts["card.poi.mir.004"].waitForExistence(timeout: 5))
        app.buttons["Готово"].tap()
        app.buttons["open.places"].tap()
        app.buttons["place.poi.mir.004"].tap()
        XCTAssertTrue(app.staticTexts["card.poi.mir.004"].waitForExistence(timeout: 5))
    }
    func testFiltersAndNoPlaces() {
        launch()
        app.buttons["open.layers"].tap()
        for category in ["cafe", "restaurant", "shop", "parking", "toilet"] {
            let toggle = app.switches["category.\(category)"]
            XCTAssertTrue(toggle.exists)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, "0")
        }
        app.buttons["Готово"].tap()
        XCTAssertTrue(app.staticTexts["Все категории выключены"].waitForExistence(timeout: 5))
        app.buttons["Выбрать категории"].tap()
        app.switches["category.shop"].coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        app.buttons["Готово"].tap()
        XCTAssertTrue(app.staticTexts["В выбранных категориях пока нет проверенных мест"].exists)
    }
    func testModelFailureRetainsCards() {
        launch(["-qa-model-error"])
        XCTAssertTrue(app.staticTexts["Миниатюра недоступна"].exists)
        for id in ["camera.menu", "camera.north"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.exists)
            XCTAssertFalse(button.isEnabled)
        }
        XCTAssertFalse(app.navigationBars["Ракурс"].exists)
        app.buttons["open.places"].tap()
        app.buttons["place.poi.mir.001"].tap()
        XCTAssertTrue(app.staticTexts["card.poi.mir.001"].waitForExistence(timeout: 5))
    }
    func testPackageRetryRecovers() {
        app.launchArguments = ["-qa-package-once"]
        launchMir()
        XCTAssertTrue(app.buttons["package.retry"].waitForExistence(timeout: 10))
        app.buttons["package.retry"].tap()
        XCTAssertTrue(app.buttons["open.places"].waitForExistence(timeout: 30))
    }
    func testPersistentPackageFailure() {
        app.launchArguments = ["-qa-package-error"]
        launchMir()
        XCTAssertTrue(app.buttons["package.retry"].waitForExistence(timeout: 10))
        app.buttons["package.retry"].tap()
        XCTAssertTrue(app.buttons["Скопировать сведения об ошибке"].exists)
        XCTAssertFalse(app.buttons["open.places"].exists)
    }
    func testCameraFramesAndDragCancelsSelection() {
        launch()
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["marker.poi.mir.001"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["marker.poi.mir.004"].exists)
        let cold = XCTAttachment(screenshot: app.screenshot())
        cold.name = "build-15-SE18-cold-all-categories"
        cold.lifetime = .keepAlways
        add(cold)
        let marker = app.buttons["marker.story.mir.castle"]
        let start = marker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -80, dy: 0)))
        XCTAssertFalse(app.staticTexts["card.story.mir.castle"].exists)
        for scale in ["Общий план", "Ближе"] {
            let camera = app.buttons["camera.menu"]
            XCTAssertTrue(camera.isEnabled)
            camera.tap()
            XCTAssertTrue(app.navigationBars["Ракурс"].waitForExistence(timeout: 5))
            app.buttons[scale].tap()
            for angle in stride(from: 0, to: 360, by: 45) {
                app.buttons["camera.menu"].tap()
                app.buttons["\(angle)°"].tap()
                let frame = XCTAttachment(screenshot: app.screenshot())
                frame.name = "build-15-SE18-\(scale)-\(angle)"
                frame.lifetime = .keepAlways
                add(frame)
            }
        }
    }

    func testBlenderAndPrototypeProfilingLifecycle() {
        for (arguments, source) in [
            (["-profile-scene"], "prototype"),
            (["-profile-scene", "-scene-blender"], "blender")
        ] {
            launch(arguments)
            let cafe = app.buttons["marker.poi.mir.001"]
            XCTAssertTrue(cafe.waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertTrue(app.buttons["marker.story.mir.castle"].exists)
            XCTAssertTrue(app.buttons["marker.poi.mir.004"].exists)
            app.buttons["camera.menu"].tap()
            app.buttons["90°"].tap()
            let frame = XCTAttachment(screenshot: app.screenshot())
            frame.name = "build-15-SE18-\(source)-90"
            frame.lifetime = .keepAlways
            add(frame)

            let toggle = app.buttons["profile.scene.toggle"]
            XCTAssertEqual(toggle.label, "Закрыть карту")
            toggle.tap()
            XCTAssertEqual(toggle.label, "Открыть карту")
            XCTAssertFalse(cafe.exists)
            XCTAssertFalse(app.buttons["camera.menu"].isEnabled)
            XCTAssertTrue(app.buttons["open.places"].isEnabled)
            toggle.tap()
            XCTAssertTrue(cafe.waitForExistence(timeout: 20), app.debugDescription)
        }
    }

    func testMetricsSmokeCompletesForBothScenes() {
        for sourceArgs in [[], ["-scene-blender"]] as [[String]] {
            launch(["-qa-metrics", "-qa-camera-run", "-qa-metrics-smoke"] + sourceArgs)
            let predicate = NSPredicate(format: "label == %@", "Отчёт готов")
            let status = app.staticTexts["qa.metrics.status"]
            expectation(for: predicate, evaluatedWith: status)
            waitForExpectations(timeout: 35)
        }
    }


    func testBlenderPortraitReview() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-scene-blender"])
        let markerIDs = ["story.mir.castle", "poi.mir.001", "poi.mir.004"]
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 35))
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"].firstMatch
        XCTAssertTrue(scene.exists)
        for (scale, scaleName) in [("Общий план", "overview"), ("Ближе", "near")] {
            camera.tap()
            app.buttons[scale].tap()
            for angle in stride(from: 0, to: 360, by: 45) {
                camera.tap()
                app.buttons["\(angle)°"].tap()
                XCTAssertEqual(camera.value as? String, "\(angle)°")
                assertSceneMarkers(markerIDs)
                if scaleName == "near", angle == 90 {
                    let restaurant = app.buttons["marker.poi.mir.004"]
                    let expected = NSPredicate { _, _ in
                        restaurant.frame.midX < camera.frame.minX
                            && restaurant.frame.minY > scene.frame.midY + 80
                    }
                    expectation(for: expected, evaluatedWith: nil)
                    waitForExpectations(timeout: 5)
                }
                attachFrame("masonry-portrait-\(scaleName)-\(angle)")
            }

            for pass in 1...4 {
                let previousAngle = camera.value as? String
                let start = scene.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.71))
                let end = scene.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.71))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
                XCTAssertNotEqual(camera.value as? String, previousAngle, "Drag must turn the camera")
                assertSceneMarkers(markerIDs)
                attachFrame("masonry-portrait-\(scaleName)-drag-\(pass)")
            }
        }
    }

    func testPilotMarkerViews() {
        capturePilotViews(["-scene-blender", "-pilot-mir"], prefix: "pilot")
    }

    func testCityPilotShowcase() {
        captureCityShowcase("-scene-city")
    }

    func testExpandedCityPilotShowcase() {
        captureCityShowcase("-scene-city-expanded")
    }

    func testExpandedCityOverview() throws {
        XCUIDevice.shared.orientation = .portrait
        #if targetEnvironment(simulator)
        launch(["-scene-city-expanded", "-pilot-mir", "-qa-city-overview"])
        #else
        app.launchArguments = ["-qa-city-overview"]
        launchMir()
        XCTAssertTrue(app.buttons["open.places"].waitForExistence(timeout: 30))
        #endif
        let castleMarker = app.buttons["marker.story.mir.castle"]
        XCTAssertTrue(castleMarker.waitForExistence(timeout: 35), app.debugDescription)
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        camera.tap()
        app.buttons["Общий план"].tap()
        for angle in [0, 90, 180, 270] {
            camera.tap()
            app.buttons["\(angle)°"].tap()
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            let data = try XCTUnwrap(scene.value as? String)
            let values = data.split(separator: ",").compactMap { Double($0) }
            XCTAssertEqual(values.count, 10)
            let castle = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
            let market = CGRect(x: values[4], y: values[5], width: values[6], height: values[7])
            let safe = CGRect(origin: .zero, size: scene.frame.size).insetBy(dx: 24, dy: 70)
            XCTAssertTrue(safe.contains(castle), "Castle at \(angle)°")
            XCTAssertTrue(safe.contains(market), "Market square and churches at \(angle)°")
            XCTAssertGreaterThan(castle.width, values[8] * 1.24)
            XCTAssertGreaterThan(castle.height, values[9] * 1.24)
            let screenBounds = castle.offsetBy(dx: scene.frame.minX, dy: scene.frame.minY)
            let markers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker."))
                .allElementsBoundByIndex
            for marker in markers {
                XCTAssertFalse(marker.frame.intersects(screenBounds.insetBy(dx: -7, dy: -7)), marker.identifier)
            }
            for id in ["003", "005", "006"] {
                XCTAssertTrue(app.buttons["marker.poi.mir.\(id)"].isHittable, "Pilot \(id) at \(angle)°")
            }
            print("CITY_OVERVIEW", angle, data, markers.count)
            attachFrame("city-overview-\(angle)")
        }
    }

    func testNormalMirOverviewReference() throws {
        #if VIEZA_NESVIZH_CITY && targetEnvironment(simulator)
        XCUIDevice.shared.orientation = .portrait
        #if VIEZA_MIR_QUARTER
        app.launchArguments += ["-qa-city-overview"]
        #endif
        launchMir()
        let palace = app.buttons["marker.story.mir.castle"]
        XCTAssertTrue(palace.waitForExistence(timeout: 40))
        let camera = app.buttons["camera.menu"]
        #if VIEZA_MIR_QUARTER
        let scene = app.descendants(matching: .any)["mir.scene"].firstMatch
        func verifyWestClearance() throws {
            let sample = try XCTUnwrap(scene.value as? String)
            let values = sample.split(separator: ",").compactMap { Double($0) }
            XCTAssertGreaterThanOrEqual(values.count, 8, sample)
            guard values.count >= 8 else { return }
            let viewport = scene.frame
            let castle = CGRect(x: viewport.minX + values[0], y: viewport.minY + values[1],
                                width: values[2], height: values[3])
            XCTAssertGreaterThanOrEqual(castle.width, viewport.width * 0.08)
            XCTAssertTrue(viewport.insetBy(dx: 12, dy: 12).contains(castle))
            let markers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker.")).allElementsBoundByIndex
            XCTAssertGreaterThan(markers.count, 1)
            for marker in markers {
                XCTAssertFalse(marker.frame.intersects(castle.insetBy(dx: -9, dy: -9)), marker.identifier)
            }
            XCTAssertTrue(palace.isHittable)
            print("MIR-270 viewport \(viewport) castle \(castle) markers \(markers.count)")
        }
        #endif
        camera.tap()
        app.buttons["camera.light.evening"].tap()
        for angle in [0, 90, 180, 270] {
            camera.tap()
            app.buttons["camera.jump.overview"].tap()
            let direction = app.buttons["\(angle)°"]
            for _ in 0..<4 where !direction.isHittable {
                app.scrollViews.firstMatch.swipeUp(velocity: .slow)
            }
            direction.tap()
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            #if VIEZA_MIR_QUARTER
            if angle == 270 { try verifyWestClearance() }
            #endif
            attachFrame("mir-normal-\(angle)-evening")
        }
        camera.tap()
        app.buttons["camera.light.night"].tap()
        XCTAssertTrue(palace.waitForExistence(timeout: 8))
        #if VIEZA_MIR_QUARTER
        try verifyWestClearance()
        #endif
        attachFrame("mir-normal-270-night")
        #else
        throw XCTSkip("Сравнение с обычной сценой Мира выполняется на симуляторе сборки 33.")
        #endif
    }

    func testExpandedCityPilotCards() {
        launch(["-scene-city-expanded", "-pilot-mir"])
        for id in ["003", "005", "006"] {
            let marker = app.buttons["marker.poi.mir.\(id)"]
            XCTAssertTrue(marker.waitForExistence(timeout: 10))
            marker.tap()
            XCTAssertTrue(app.staticTexts["card.poi.mir.\(id)"].waitForExistence(timeout: 5))
            app.buttons["Готово"].tap()
        }
    }

    func testArtBaselineFrames() throws {
        try captureArtFrames(sceneFlag: "-scene-city-expanded", prefix: "baseline")
    }

    func testStreetsReviewFrames() throws {
        try captureStreetsFrames()
    }

    func testTabletopEntryAndReturnToMap() throws {
        #if VIEZA_TABLETOP && targetEnvironment(simulator)
        launchMir()
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        let tabletop = app.buttons["camera.tabletop"]
        expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: camera)
        waitForExpectations(timeout: 60)

        func openCamera() {
            for _ in 0..<3 {
                if tabletop.exists { return }
                camera.tap()
                if tabletop.waitForExistence(timeout: 2) { return }
            }
            XCTFail("The camera sheet did not open")
        }

        func waitForCameraSheetToClose() {
            expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: tabletop)
            waitForExpectations(timeout: 8)
        }

        openCamera()
        app.buttons["camera.light.night"].tap()
        waitForCameraSheetToClose()
        openCamera()
        app.buttons["camera.jump.overview"].tap()
        app.buttons["270°"].tap()
        waitForCameraSheetToClose()
        expectation(for: NSPredicate(format: "value == %@ AND hittable == true", "270°"), evaluatedWith: camera)
        waitForExpectations(timeout: 8)
        openCamera()
        XCTAssertTrue(tabletop.isHittable)
        attachFrame("tabletop-entry")

        for attempt in 0..<2 {
            tabletop.tap()
            XCTAssertTrue(app.staticTexts["AR недоступна"].waitForExistence(timeout: 8))
            XCTAssertFalse(scene.exists)
            if attempt == 0 { attachFrame("tabletop-simulator-unavailable") }
            app.buttons["tabletop.close"].tap()
            XCTAssertTrue(scene.waitForExistence(timeout: 10))
            XCTAssertEqual(camera.value as? String, "270°")
            XCTAssertTrue(app.buttons["marker.story.mir.castle"].isHittable)
            openCamera()
            XCTAssertTrue(app.buttons["camera.light.night"].isSelected)
        }
        app.buttons["Готово"].tap()
        waitForCameraSheetToClose()
        attachFrame("tabletop-return-to-map")
        openCamera()
        app.buttons["camera.light.evening"].tap()
        #else
        throw XCTSkip("Simulator fallback requires build 26")
        #endif
    }

    func testOfflineCastleVisitDemo() throws {
        #if VIEZA_WALK
        launchMir()
        let camera = app.buttons["camera.menu"]
        let places = app.buttons["open.places"]
        let parking = app.buttons["place.poi.mir.005"]
        let castle = app.staticTexts["card.story.mir.castle"]
        XCTAssertTrue(camera.waitForExistence(timeout: 60))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: camera)
        waitForExpectations(timeout: 45)
        camera.tap()
        let evening = app.buttons["camera.light.evening"]
        XCTAssertTrue(evening.waitForExistence(timeout: 8))
        evening.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: evening)
        waitForExpectations(timeout: 8)
        camera.tap()
        XCTAssertTrue(app.buttons["camera.jump.overview"].waitForExistence(timeout: 8))
        app.buttons["camera.jump.overview"].tap()
        app.buttons["270°"].tap()
        XCTAssertTrue(places.waitForExistence(timeout: 8))
        XCTAssertEqual(camera.value as? String, "270°")
        attachFrame("01-map")

        places.tap()
        XCTAssertTrue(parking.waitForExistence(timeout: 8))
        parking.tap()
        let start = app.buttons["walk.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        attachFrame("02-parking")
        start.tap()
        XCTAssertTrue(app.staticTexts["walk.step.0"].waitForExistence(timeout: 8))
        attachFrame("03-walk-start")

        let next = app.buttons["walk.next"]
        let arrive = app.buttons["walk.arrive"]
        #if VIEZA_SCENE_ROUTES
        let routeFrames = ["04-crossing", "05-steps", "06-square", "07-approach", "08-passage",
                           "09-courtyard", "10-return-approach", "11-mirum-yard", "12-mirum-arrival"]
        #else
        let routeFrames = ["04-crossing", "05-steps", "06-square", "07-approach", "08-tower"]
        #endif
        for (index, frame) in routeFrames.enumerated() {
            next.tap()
            XCTAssertTrue(app.staticTexts["walk.step.\(index + 1)"].waitForExistence(timeout: 5))
            attachFrame(frame)
        }
        XCTAssertTrue(arrive.exists)
        #if VIEZA_SCENE_ROUTES
        XCTAssertTrue(app.staticTexts["walk.step.9"].label.contains("Мирума"))
        #endif
        arrive.tap()
        XCTAssertTrue(castle.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["visit.castle"].exists)
        attachFrame("09-castle")

        let cafe = app.buttons["visit.cafe.poi.mir.001"]
        for _ in 0..<5 where !cafe.isHittable { app.swipeUp() }
        XCTAssertTrue(cafe.isHittable)
        XCTAssertTrue(app.buttons["visit.cafe.poi.mir.004"].exists)
        attachFrame("10-cafes")
        cafe.tap()
        let marker = app.buttons["marker.poi.mir.001"]
        XCTAssertTrue(marker.waitForExistence(timeout: 8))
        XCTAssertTrue(marker.isSelected)
        attachFrame("11-cafe-map")

        app.buttons["visit.return.castle"].tap()
        XCTAssertTrue(castle.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["camera.close"].isHittable)
        attachFrame("12-return-castle")
        app.buttons["place.card.done"].tap()
        XCTAssertTrue(camera.waitForExistence(timeout: 8))
        XCTAssertEqual(camera.value as? String, "270°")
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].isSelected)
        attachFrame("13-restored-map")
        #else
        throw XCTSkip("Тест предназначен для сборки 27.")
        #endif
    }

    func testFullscreenScene() throws {
        try XCTSkipUnless(usesFullscreen)
        XCUIDevice.shared.orientation = .portrait
        launchMir()
        let scene = app.descendants(matching: .any)["mir.scene"]
        let camera = app.buttons["camera.menu"]
        let sources = app.buttons["open.sources"]
        let marker = app.buttons["marker.story.mir.castle"]
        expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: camera)
        waitForExpectations(timeout: 60)

        func openCamera() {
            let evening = app.buttons["camera.light.evening"]
            for _ in 0..<3 {
                if evening.exists { return }
                camera.tap()
                if evening.waitForExistence(timeout: 2) { return }
            }
            XCTFail("The camera sheet did not open")
        }

        func verifyViewport() {
            let screen = app.frame
            let viewport = scene.frame
            XCTAssertEqual(viewport.minX, screen.minX, accuracy: 1)
            XCTAssertEqual(viewport.minY, screen.minY, accuracy: 1)
            XCTAssertEqual(viewport.maxX, screen.maxX, accuracy: 1)
            XCTAssertEqual(viewport.maxY, screen.maxY, accuracy: 1)
            XCTAssertGreaterThanOrEqual(camera.frame.minY, screen.height >= 800 ? 59 : 20)
            XCTAssertGreaterThanOrEqual(sources.frame.height, 44)
            XCTAssertLessThanOrEqual(sources.frame.maxY, screen.maxY - (screen.height >= 800 ? 27 : 8))
            XCTAssertTrue(screen.contains(sources.frame))
            XCTAssertTrue(sources.isHittable)
            XCTAssertTrue(marker.isHittable)
            XCTAssertLessThan(marker.frame.maxY, app.buttons["open.places"].frame.minY)
            print("FULLSCREEN", viewport, "camera", camera.frame, "attribution", sources.frame, "castle", marker.frame)
        }

        for phase in ["evening", "night"] {
            openCamera()
            let option = app.buttons["camera.light.\(phase)"]
            XCTAssertTrue(option.isHittable)
            option.tap()
            XCTAssertTrue(marker.waitForExistence(timeout: 10))
            verifyViewport()
            attachFrame("fullscreen-\(phase)")
        }

        sources.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.navigationBars["Источники"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Сведения сохранены на устройстве. Для открытия сайтов нужна связь."].exists)
        attachFrame("fullscreen-sources")
        app.buttons["Готово"].tap()
        XCTAssertTrue(marker.waitForExistence(timeout: 8))
        marker.tap()
        XCTAssertTrue(app.staticTexts["card.story.mir.castle"].waitForExistence(timeout: 8))
        attachFrame("fullscreen-marker")
        app.buttons["Готово"].tap()

        openCamera()
        app.buttons["camera.light.evening"].tap()
        openCamera()
        app.buttons["camera.far"].tap()
        XCTAssertTrue(marker.waitForExistence(timeout: 8))
        verifyViewport()
        attachFrame("fullscreen-clouds")
    }

    func testParkTour() throws {
        XCUIDevice.shared.orientation = .portrait
        let waterBuild = usesPond
        app.launchArguments = ["-qa-night-probe", "-qa-park-motion", "-mir.lighting.phase", "day"]
        launchMir()
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: camera)
        waitForExpectations(timeout: 60)
        let switchToEvening = app.buttons["camera.light.evening"]
        let switchToNight = app.buttons["camera.light.night"]
        camera.tap()
        XCTAssertEqual(switchToEvening.label, "Вечер")
        XCTAssertTrue(switchToEvening.isSelected)
        XCTAssertFalse(app.buttons["camera.light.day"].exists)
        XCTAssertFalse(app.buttons["camera.light.sunset"].exists)
        switchToEvening.tap()

        func choose(_ id: String, section: String, title: String) {
            camera.tap()
            let jump = app.buttons["camera.jump.\(section)"]
            if jump.isHittable { jump.tap() }
            let option = app.buttons[id]
            let scroll = app.scrollViews.firstMatch
            for _ in 0..<5 where !option.isHittable {
                scroll.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(option.isHittable, id)
            option.tap()
            expectation(for: NSPredicate(format: "value == %@ AND hittable == true", title), evaluatedWith: camera)
            waitForExpectations(timeout: 8)
        }

        let views = [
            ("gate", "parkGate", "Подход к въездной башне"),
            ("shore", "parkShore", "На берегу пруда"),
            ("grove", "parkGrove", "Восточный парк"),
            ("pond", "pondCastle", "Замок со стороны пруда"),
            ("west-aerial", "parkWestAerial", "Западный подход сверху"),
            ("north-aerial", "parkNorthAerial", "Северный парк сверху"),
            ("garden", "parkGarden", "Регулярный сад"),
            ("southeast-aerial", "parkSoutheastAerial", "Пруд и парк сверху")
        ]
        var eveningPoses: [String: Substring] = [:]

        func capture(_ name: String, day: Bool) throws {
            let sample = try XCTUnwrap(scene.value as? String)
            let pose = try XCTUnwrap(sample.split(separator: "|").first)
            if day { eveningPoses[name] = pose }
            else { XCTAssertEqual(eveningPoses[name], pose, name) }
            if waterBuild {
                XCTAssertTrue(sample.contains(",pond23"), sample)
                print("POND_POSE", name, day ? "evening" : "night", pose)
            }
            attachFrame("park-\(name)-\(day ? "evening" : "night")")
        }

        for evening in [true, false] {
            if !evening {
                camera.tap()
                switchToNight.tap()
            }
            expectation(for: NSPredicate(format: "value CONTAINS %@", evening ? "|sunset," : "|night,"),
                        evaluatedWith: scene)
            waitForExpectations(timeout: 15)
            if !waterBuild {
                camera.tap()
                app.buttons["camera.far"].tap()
                for angle in [0, 90, 180, 270] {
                    let id = "\(angle)°"
                    choose(id, section: "overview", title: id)
                    try capture("overview-\(angle)", day: evening)
                }
            }
            #if VIEZA_SCENE_ATMOSPHERE
            let waterViews = ["gate", "shore", "pond", "southeast-aerial"]
            #else
            let waterViews = ["shore", "pond", "southeast-aerial"]
            #endif
            for (name, id, title) in views where !waterBuild || waterViews.contains(name) {
                choose("city.camera.\(id)", section: "castle", title: title)
                try capture(name, day: evening)
            }
        }

        app.terminate()
        app.launchArguments = []
        launchMir()
        expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: camera)
        waitForExpectations(timeout: 60)
        camera.tap()
        XCTAssertTrue(switchToNight.isSelected)
        switchToEvening.tap()
    }

    func testParkMotionFrames() throws {
        XCUIDevice.shared.orientation = .portrait
        let waterBuild = usesPond
        let water = waterBuild ? 1 : 2
        let flags = ["-qa-night-probe", "-qa-park-motion", "-city-view", "pondCastle",
                     "-mir.lighting.phase", "evening"]
        app.launchArguments = flags
        launchMir()
        let scene = app.descendants(matching: .any)["mir.scene"]
        guard scene.waitForExistence(timeout: 30) else { return XCTFail(app.debugDescription) }
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", waterBuild ? ",pond23" : "|park,water:"),
                                              object: scene)
        if XCTWaiter.wait(for: [ready], timeout: 8) != .completed {
            return XCTFail(String(describing: scene.value))
        }
        let initial = try XCTUnwrap(scene.value as? String)
        XCTAssertTrue(initial.contains("|park,water:\(water)") && initial.contains("active:true"), initial)
        if waterBuild { XCTAssertTrue(initial.contains(",pond23"), initial) }
        let pose = initial.split(separator: "|").first
        for frame in 0..<8 {
            let sample = try XCTUnwrap(scene.value as? String)
            XCTAssertEqual(sample.split(separator: "|").first, pose)
            print("PARK_MOTION", frame, sample)
            attachFrame("park-motion-\(frame)")
            Thread.sleep(forTimeInterval: 0.85)
        }
        func steps(in sample: String?) throws -> Int {
            let count = sample?.components(separatedBy: ",steps:").last?.split(separator: ",").first
            return try XCTUnwrap(count.flatMap { Int($0) })
        }
        let beforeBackground = try steps(in: scene.value as? String)
        XCTAssertGreaterThan(beforeBackground, try steps(in: initial))
        let backgroundRequestedAt = Date()
        XCUIDevice.shared.press(.home)
        let backgroundedAt = Date()
        Thread.sleep(forTimeInterval: 5)
        let resumeRequestedAt = Date()
        app.activate()
        let resumed = try steps(in: scene.value as? String)
        let activeTime = backgroundedAt.timeIntervalSince(backgroundRequestedAt) + Date().timeIntervalSince(resumeRequestedAt)
        XCTAssertLessThanOrEqual(resumed - beforeBackground, Int((activeTime + 1.0) * 24))
        if waterBuild {
            app.terminate()
            app.launchArguments = Array(flags.dropLast()) + ["night"]
            launchMir()
            expectation(for: NSPredicate(format: "value CONTAINS %@ AND value CONTAINS %@",
                                         "|night,", ",pond23"), evaluatedWith: scene)
            waitForExpectations(timeout: 60)
            for frame in 0..<8 {
                let sample = try XCTUnwrap(scene.value as? String)
                XCTAssertEqual(sample.split(separator: "|").first, pose)
                print("POND_NIGHT", frame, sample)
                attachFrame("pond-night-motion-\(frame)")
                Thread.sleep(forTimeInterval: 0.68)
            }
        }
        app.terminate()
        app.launchArguments = flags + ["-qa-park-reduced"]
        launchMir()
        let paused = "|park,water:\(water),steps:0,birds:0,active:false"
        expectation(for: NSPredicate(format: "value CONTAINS %@", paused), evaluatedWith: scene)
        waitForExpectations(timeout: 60)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue((scene.value as? String)?.contains(paused) == true)
        attachFrame("park-motion-reduced")
    }

    func testHorizonViews() throws {
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-qa-night-probe", "-qa-horizon", "-qa-park-motion",
                               "-mir.lighting.phase", "evening"]
        launchMir()
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        expectation(for: NSPredicate(format: "value CONTAINS %@ AND value CONTAINS %@",
                                     "|horizon,3", ",pond23"), evaluatedWith: scene)
        waitForExpectations(timeout: 60)
        attachFrame("horizon-default-evening")

        func openCamera() {
            let evening = app.buttons["camera.light.evening"]
            for _ in 0..<3 {
                if evening.exists { return }
                camera.tap()
                if evening.waitForExistence(timeout: 2) { return }
            }
            XCTFail("The camera sheet did not open")
        }

        let angles = [0, 90, 180, 270].map { angle in
            ("overview-\(angle)", "\(angle)°", "\(angle)°", "overview")
        }
        let views = angles + [
            ("fields", "city.camera.horizonOutlook", "Поля за Миром", "overview"),
            ("pond", "city.camera.pondCastle", "Замок со стороны пруда", "castle"),
            ("shore", "city.camera.parkShore", "На берегу пруда", "castle")
        ]
        var poses: [String: Substring] = [:]
        for evening in [true, false] {
            if !evening {
                openCamera()
                app.buttons["camera.light.night"].tap()
                expectation(for: NSPredicate(format: "value CONTAINS %@", "|night,"), evaluatedWith: scene)
                waitForExpectations(timeout: 15)
                openCamera()
                app.buttons["Общий план"].tap()
            }
            for (name, id, title, section) in views {
                openCamera()
                app.buttons["camera.jump.\(section)"].tap()
                let option = app.buttons[id]
                let scroll = app.scrollViews.firstMatch
                for _ in 0..<5 where !option.isHittable { scroll.swipeUp(velocity: .slow) }
                XCTAssertTrue(option.isHittable, id)
                option.tap()
                expectation(for: NSPredicate(format: "value == %@ AND hittable == true", title), evaluatedWith: camera)
                waitForExpectations(timeout: 8)
                let sample = try XCTUnwrap(scene.value as? String)
                let pose = try XCTUnwrap(sample.split(separator: "|").first)
                if evening { poses[name] = pose }
                else { XCTAssertEqual(poses[name], pose, name) }
                print("HORIZON_POSE", name, evening ? "evening" : "night", pose)
                attachFrame("horizon-\(name)-\(evening ? "evening" : "night")")
                if id == "270°" {
                    XCTAssertTrue(app.buttons["marker.story.mir.castle"].isHittable)
                } else if name == "fields" {
                    XCTAssertFalse(app.buttons["marker.story.mir.castle"].exists)
                }
            }
        }
        openCamera()
        app.buttons["camera.light.evening"].tap()
    }

    func testStreetsCourtyardComparison() throws {
        try captureStreetsFrames(only: ["court", "well"])
    }

    func testStreetsPlantingsFrames() throws {
        try captureStreetsFrames(only: ["moat"])
    }

    private func captureStreetsFrames(only selectedDetails: Set<String>? = nil) throws {
        XCUIDevice.shared.orientation = .portrait
        let version = Bundle(for: Self.self).object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let baseline = version == "20"
        app.launchArguments = ["-qa-night-probe", "-qa-atmosphere", "-qa-streets-frames"]
        if baseline { app.launchArguments.append("-qa-streets-baseline") }
        launchMir()
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 45))
        XCTAssertTrue(app.buttons["mir.sound"].exists)
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        var dayPoses: [String: Substring] = [:]

        func choose(_ id: String, title: String? = nil) {
            camera.tap()
            let scroll = app.scrollViews.firstMatch
            XCTAssertTrue(scroll.waitForExistence(timeout: 4), id)
            let option = app.buttons[id]
            if !option.isHittable {
                let castleOptions = ["courtyard", "courtWell", "gatePassage", "castlePark", "castleMoat"]
                let section = id.hasSuffix("°") ? "overview"
                    : castleOptions.contains(where: { id.hasSuffix("." + $0) }) ? "castle" : "streets"
                let jump = app.buttons["camera.jump.\(section)"]
                if jump.isHittable { jump.tap() }
            }
            for _ in 0..<8 where !option.isHittable {
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.78))
                let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.46))
                start.press(forDuration: 0.10, thenDragTo: end)
            }
            XCTAssertTrue(option.isHittable, id)
            option.tap()
            if let title {
                expectation(for: NSPredicate(format: "value == %@ AND hittable == true", title), evaluatedWith: camera)
                waitForExpectations(timeout: 6)
            }
        }

        func capture(_ name: String, phase: String) throws {
            let sample = try XCTUnwrap(scene.value as? String)
            let fields = sample.split(separator: "|")
            guard fields.count == 6 else { return XCTFail(sample) }
            let lighting = fields[3].split(separator: ",")
            let bound = fields[5].split(separator: ",")
            guard lighting.count == 3, bound.count == 7 else { return XCTFail(sample) }
            XCTAssertEqual(lighting[0], Substring(phase))
            XCTAssertLessThanOrEqual(Int(lighting[1]) ?? 99, 7, sample)
            if baseline {
                XCTAssertEqual(fields[5], "streets,0,0,0,0,0,false")
            } else {
                for count in bound[1...5] { XCTAssertGreaterThan(Int(count) ?? 0, 0, sample) }
                XCTAssertEqual(bound[6], phase == "day" ? "false" : "true")
            }
            if phase == "day" { dayPoses[name] = fields[0] }
            else if let day = dayPoses[name] { XCTAssertEqual(fields[0], day, name) }
            print("STREETS_FRAME", name, phase, sample)
            attachFrame("streets-\(name)-\(phase)")
        }

        let details = [
            ("bridge", "litStreet", "Красноармейская у моста"),
            ("square", "squareClose", "Площадь вблизи"),
            ("approach", "mainStreet", "Красноармейская у площади"),
            ("kirova", "kirovaStreet", "Улица Кирова"),
            ("moskovskaya", "moskovskayaStreet", "Московская улица"),
            ("park", "castlePark", "Западный подход к замку"),
            ("moat", "castleMoat", "Деревья и кусты у рва"),
            ("court", "courtyard", "Внутренний двор замка"),
            ("well", "courtWell", "Колодец во дворе"),
            ("passage", "gatePassage", "Проезд замковых ворот"),
        ]
        for phase in ["day", "night"] {
            choose("camera.light.\(phase)")
            expectation(for: NSPredicate(format: "value CONTAINS %@", "|\(phase),"), evaluatedWith: scene)
            waitForExpectations(timeout: 10)
            let angles = selectedDetails == nil ? (phase == "night" ? [0, 90, 180, 270] : [270]) : []
            for azimuth in angles {
                choose("\(azimuth)°", title: "\(azimuth)°")
                try capture("overview\(azimuth)", phase: phase)
                if azimuth == 270 {
                    for id in ["003", "005", "006"] { XCTAssertTrue(app.buttons["marker.poi.mir.\(id)"].isHittable) }
                }
            }
            for (name, id, title) in details where selectedDetails?.contains(name) ?? true {
                choose("city.camera.\(id)", title: title)
                if ["court", "well", "passage"].contains(name) { XCTAssertFalse(app.buttons["marker.story.mir.castle"].exists) }
                try capture(name, phase: phase)
            }
        }
    }

    func testSceneAtmosphereMuteAndForeground() throws {
        #if VIEZA_SCENE_ATMOSPHERE
        app.launchArguments = ["-qa-night-probe", "-qa-atmosphere", "-city-view", "parkShore",
                               "-mir.lighting.phase", "evening"]
        launchMir()
        let camera = app.buttons["camera.menu"]
        let sound = app.buttons["mir.sound"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        XCTAssertTrue(camera.waitForExistence(timeout: 60))
        expectation(for: NSPredicate(format: "value CONTAINS %@", "|sunset,"), evaluatedWith: scene)
        waitForExpectations(timeout: 20)

        camera.tap()
        app.buttons["camera.light.night"].tap()
        expectation(for: NSPredicate(format: "value CONTAINS %@", "|night,"), evaluatedWith: scene)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(camera.value as? String, "На берегу пруда")
        if sound.value as? String == "Выключены" { sound.tap() }
        XCTAssertEqual(sound.value as? String, "Включены")
        sound.tap()
        XCTAssertEqual(sound.value as? String, "Выключены")
        sound.tap()
        XCTAssertEqual(sound.value as? String, "Включены")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertEqual(sound.value as? String, "Включены")
        XCTAssertEqual(camera.value as? String, "На берегу пруда")
        app.buttons["destinations.back"].tap()
        XCTAssertTrue(app.buttons["destination.mir"].waitForExistence(timeout: 10))
        #else
        throw XCTSkip("Requires the SceneAtmosphere scheme.")
        #endif
    }

    func testCenterAtmosphereAndViews() {
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-qa-night-probe", "-qa-atmosphere"]
        launchMir()
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        let sound = app.buttons["mir.sound"]
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 40))
        XCTAssertTrue(sound.exists)
        func choose(_ id: String, title: String? = nil) {
            camera.tap()
            let option = app.buttons[id]
            let scroll = app.scrollViews.firstMatch
            XCTAssertTrue(scroll.waitForExistence(timeout: 4), id)
            for _ in 0..<6 where !option.isHittable {
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.76))
                let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.46))
                start.press(forDuration: 0.10, thenDragTo: end)
            }
            XCTAssertTrue(option.isHittable, id)
            option.tap()
            if let title {
                expectation(for: NSPredicate(format: "value == %@", title), evaluatedWith: camera)
                waitForExpectations(timeout: 6)
            }
        }
        func expectScene(_ value: String) {
            expectation(for: NSPredicate(format: "value CONTAINS %@", value), evaluatedWith: scene)
            waitForExpectations(timeout: 10)
        }
        func selectLight(_ phase: String) {
            choose("camera.light.\(phase)")
            expectScene("|\(phase),")
        }

        var seen: Set<String> = []
        for azimuth in [0, 90, 180, 270] {
            choose("\(azimuth)°", title: "\(azimuth)°")
            let visible = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker.poi.mir.center."))
                .allElementsBoundByIndex.filter(\.isHittable).map(\.identifier)
            print("CENTER_POIS", azimuth, visible)
            seen.formUnion(visible)
        }
        XCTAssertEqual(seen.count, 3)
        for id in ["003", "005", "006"] { XCTAssertTrue(app.buttons["marker.poi.mir.\(id)"].isHittable) }
        attachFrame("center-overview270-day")
        selectLight("night")
        attachFrame("center-overview270-night")

        choose("camera.far")
        expectScene("|center,cloud:")
        XCTAssertFalse((scene.value as? String ?? "").contains("cloud:0,"))
        print("CENTER_CLOUDS_FAR", scene.value ?? "")
        attachFrame("center-far-night")
        selectLight("day")
        attachFrame("center-far-day")
        for azimuth in [0, 180] {
            choose("\(azimuth)°", title: "\(azimuth)°")
            attachFrame("center-static-clouds-\(azimuth)")
        }
        choose("270°", title: "270°")
        choose("Общий план", title: "270°")
        expectScene("cloud:0,")
        attachFrame("center-cloud-return-day")

        choose("city.camera.square", title: "Площадь 17 Сентября")
        expectScene("cloud:0,")
        attachFrame("center-square-day")
        selectLight("night")
        attachFrame("center-square-night")

        choose("city.camera.squareClose", title: "Площадь вблизи")
        selectLight("day")
        attachFrame("center-square-close-day")
        selectLight("night")
        attachFrame("center-square-close-night")

        choose("city.camera.ragnedaFront", title: "У кафе «Рагнеда»")
        attachFrame("center-ragneda-night")
        selectLight("day")
        attachFrame("center-ragneda-day")

        choose("city.camera.litStreet", title: "Красноармейская у моста")
        expectScene("traffic:true")
        attachFrame("center-traffic-near")
        if #available(iOS 26, *) {
            for _ in 0..<2 where !(scene.value as? String ?? "").contains("traffic:false") {
                scene.pinch(withScale: 0.33, velocity: -0.65)
            }
        } else {
            choose("camera.street.far", title: "Красноармейская у моста")
        }
        expectScene("traffic:false")
        attachFrame("center-traffic-far")
        if #available(iOS 26, *) {
            for _ in 0..<2 where !(scene.value as? String ?? "").contains("traffic:true") {
                scene.pinch(withScale: 2.8, velocity: 0.75)
            }
        } else {
            choose("camera.street.near", title: "Красноармейская у моста")
        }
        expectScene("traffic:true")

        let previous = sound.value as? String
        sound.tap()
        XCTAssertNotEqual(sound.value as? String, previous)
        sound.tap()
        XCTAssertEqual(sound.value as? String, previous)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertEqual(sound.value as? String, previous)
    }

    func testCenterCatalogue() {
        launchMir()
        XCTAssertTrue(app.buttons["mir.sound"].waitForExistence(timeout: 35))
        let venues = ["likhtarik", "ragneda", "mirsky-posad-restaurant"]
        app.buttons["open.places"].tap()
        let list = app.collectionViews.firstMatch
        for id in venues {
            let row = app.buttons["place.poi.mir.center.\(id)"]
            for _ in 0..<4 where !row.isHittable { list.swipeUp() }
            XCTAssertTrue(row.isHittable, id)
        }
        XCTAssertFalse(app.staticTexts["Дорога замков"].exists)
        app.buttons["place.poi.mir.center.mirsky-posad-restaurant"].tap()
        XCTAssertTrue(app.staticTexts["card.poi.mir.center.mirsky-posad-restaurant"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Расписание уточняйте у заведения перед посещением."].exists)
        attachFrame("center-venue-card")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Готово"].tap()
        app.buttons["open.layers"].tap()
        let cafes = app.switches["category.cafe"]
        XCTAssertTrue(cafes.exists)
        cafes.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(cafes.value as? String, "0")
        app.buttons["Готово"].tap()
        app.buttons["open.places"].tap()
        XCTAssertFalse(app.buttons["place.poi.mir.center.likhtarik"].exists)
        XCTAssertFalse(app.buttons["place.poi.mir.center.ragneda"].exists)
        app.buttons["Готово"].tap()
        app.buttons["open.layers"].tap()
        cafes.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func testCenterStreetPinch() {
        app.launchArguments = ["-qa-night-probe", "-qa-atmosphere", "-city-view", "litStreet"]
        launchMir()
        let scene = app.descendants(matching: .any)["mir.scene"]
        func waitForTraffic(_ enabled: Bool) {
            expectation(for: NSPredicate(format: "value CONTAINS %@", "traffic:\(enabled)"), evaluatedWith: scene)
            waitForExpectations(timeout: 15)
        }
        waitForTraffic(true)
        scene.pinch(withScale: 0.30, velocity: -0.65)
        waitForTraffic(false)
        scene.pinch(withScale: 3, velocity: 0.75)
        waitForTraffic(true)
    }

    func testLightingUserModes() throws {
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-qa-night-probe"]
        launchMir()
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 35))
        let camera = app.buttons["camera.menu"]
        let scene = app.descendants(matching: .any)["mir.scene"]
        let views = [
            ("pond", "city.camera.pondCastle", "Замок со стороны пруда"),
            ("street", "city.camera.litStreet", "Красноармейская у моста"),
            ("square", "city.camera.square", "Площадь 17 Сентября"),
            ("overview270", "270°", "270°")
        ]
        let phases = ["day", "sunset", "night"]
        for (name, cameraID, title) in views {
            camera.tap()
            let choice = app.buttons[cameraID]
            let scroll = app.scrollViews.firstMatch
            for _ in 0..<3 where !choice.isHittable { scroll.swipeUp() }
            XCTAssertTrue(choice.isHittable, cameraID)
            choice.tap()
            let picked = NSPredicate(format: "value == %@", title)
            expectation(for: picked, evaluatedWith: camera)
            waitForExpectations(timeout: 5)
            var referencePose: Substring?
            var referenceMarkers: [String: CGRect]?
            for phase in phases {
                camera.tap()
                let mode = app.buttons["camera.light.\(phase)"]
                let tappable = NSPredicate(format: "hittable == true AND enabled == true")
                expectation(for: tappable, evaluatedWith: mode)
                waitForExpectations(timeout: 5)
                mode.tap()
                let applied = NSPredicate(format: "value CONTAINS %@", "|\(phase),")
                expectation(for: applied, evaluatedWith: scene)
                waitForExpectations(timeout: 12)
                XCTAssertEqual(camera.value as? String, title)
                let probe = try XCTUnwrap(scene.value as? String)
                let fields = probe.split(separator: "|")
                guard fields.count == 4 else { return XCTFail(probe) }
                XCTAssertEqual(fields[2].hasSuffix(",true"), phase != "day", probe)
                let lighting = fields[3].split(separator: ",")
                guard lighting.count == 3 else { return XCTFail(probe) }
                let lightCount = Int(lighting[1])
                let reflection = Int(lighting[2])
                if phase == "day" {
                    XCTAssertEqual(lightCount, 0)
                } else {
                    XCTAssertTrue((1...7).contains(lightCount ?? 0))
                }
                XCTAssertEqual(reflection, name == "pond" && phase == "night" ? 100 : 0, probe)
                let markers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "marker."))
                    .allElementsBoundByIndex
                let positions = Dictionary(uniqueKeysWithValues: markers.map { ($0.identifier, $0.frame) })
                if let referencePose, let referenceMarkers {
                    XCTAssertEqual(fields[0], referencePose, "Camera moved at \(name)")
                    XCTAssertEqual(positions, referenceMarkers, "Marker geometry moved at \(name)")
                } else {
                    referencePose = fields[0]
                    referenceMarkers = positions
                }
                if name == "overview270" {
                    for id in ["003", "005", "006"] { XCTAssertTrue(app.buttons["marker.poi.mir.\(id)"].isHittable) }
                }
                print("LIGHTING_FRAME", name, phase, probe, markers.count)
                attachFrame("lighting-\(name)-\(phase)")
            }
        }
    }

    func testArtMaterialFrames() throws {
        try captureArtFrames(sceneFlag: "-scene-city-art", prefix: "materials")
    }

    func testArtLightFrames() throws {
        XCUIDevice.shared.orientation = .portrait
        for id in ["yards", "castle90", "southeastTower"] {
            launch(["-scene-city-art", "-qa-art-probe", "-city-view", id])
            let scene = app.descendants(matching: .any)["mir.scene"]
            let ready = NSPredicate(format: "value CONTAINS %@", "automatic:420.0")
            expectation(for: ready, evaluatedWith: scene)
            waitForExpectations(timeout: 20)
            try captureArtFrame("light-\(id)", expectShadows: true, requirePilot: false)
        }
    }

    private func captureArtFrames(sceneFlag: String, prefix: String) throws {
        XCUIDevice.shared.orientation = .portrait
        launch([sceneFlag, "-qa-art-probe", "-qa-art-baseline-light"])
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 35), app.debugDescription)
        let camera = app.buttons["camera.menu"]
        camera.tap()
        app.buttons["Общий план"].tap()
        for angle in [0, 90, 180, 270] {
            camera.tap()
            app.buttons["\(angle)°"].tap()
            XCTAssertEqual(camera.value as? String, "\(angle)°")
            try captureArtFrame("\(prefix)-overview-\(angle)", expectShadows: false, requirePilot: true)
        }
        let details = [("street", "Красноармейская и замок"), ("house", "Дом у поворота"),
                       ("yards", "Дворы и рельеф"), ("square", "Площадь 17 Сентября"),
                       ("castle90", "Замок · 90°"), ("southeastTower", "Юго-восточная башня")]
        for (id, title) in details {
            camera.tap()
            if id == "castle90" || id == "southeastTower" { app.scrollViews.firstMatch.swipeUp() }
            let choice = app.buttons["city.camera.\(id)"]
            let interactive = NSPredicate(format: "hittable == true")
            expectation(for: interactive, evaluatedWith: choice)
            waitForExpectations(timeout: 5)
            choice.tap()
            let changed = NSPredicate(format: "value == %@", title)
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: camera)], timeout: 5) != .completed {
                attachFrame("art-failed-\(prefix)-\(id)")
                XCTFail("Expected \(title), got \(camera.value as? String ?? "no camera label")")
            }
            try captureArtFrame("\(prefix)-\(id)", expectShadows: false, requirePilot: false)
        }
    }

    private func captureArtFrame(_ frame: String, expectShadows: Bool, requirePilot: Bool) throws {
        let probe = try XCTUnwrap(app.descendants(matching: .any)["mir.scene"].value as? String)
        let fields = probe.split(separator: "|")
        XCTAssertEqual(fields.count, 3)
        XCTAssertTrue(fields[2].hasPrefix("2600.0,"))
        XCTAssertEqual(fields[2].contains("automatic:420.0"), expectShadows)
        let pilot = ["003", "005", "006"].map { app.buttons["marker.poi.mir.\($0)"].isHittable }
        if requirePilot { XCTAssertTrue(pilot.allSatisfy { $0 }) }
        print("ART_FRAME", frame, probe, pilot.map { $0 ? "1" : "0" }.joined())
        attachFrame("art-\(frame)")
    }

    private func captureCityShowcase(_ sceneFlag: String) {
        capturePilotViews([sceneFlag, "-pilot-mir"], prefix: "city")
        let camera = app.buttons["camera.menu"]
        var viewpoints = [("street", "Красноармейская и замок"),
                          ("house", "Дом у поворота"), ("yards", "Дворы и рельеф")]
        if sceneFlag == "-scene-city-expanded" { viewpoints.append(("square", "Площадь 17 Сентября")) }
        for (id, title) in viewpoints {
            camera.tap()
            app.buttons["city.camera.\(id)"].tap()
            XCTAssertEqual(camera.value as? String, title)
            capturePilotFrame("city-\(id)")
        }
    }

    func testCityCastleCloseUps() {
        captureCityCastleCloseUps("-scene-city")
    }

    func testExpandedCityCastleCloseUps() {
        captureCityCastleCloseUps("-scene-city-expanded")
    }

    private func captureCityCastleCloseUps(_ sceneFlag: String) {
        XCUIDevice.shared.orientation = .portrait
        launch([sceneFlag, "-pilot-mir"])
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 35))
        let camera = app.buttons["camera.menu"]
        for angle in [0, 90, 180, 270] {
            camera.tap()
            app.scrollViews.firstMatch.swipeUp()
            app.buttons["city.camera.castle\(angle)"].tap()
            XCTAssertEqual(camera.value as? String, "Замок · \(angle)°")
            XCTAssertFalse(app.buttons["marker.story.mir.castle"].exists)
            attachFrame("city-castle-\(angle)")
        }
        if sceneFlag == "-scene-city-expanded" {
            camera.tap()
            app.scrollViews.firstMatch.swipeUp()
            app.buttons["city.camera.southeastTower"].tap()
            XCTAssertEqual(camera.value as? String, "Юго-восточная башня")
            attachFrame("city-southeast-tower")
        }
    }

    func testCityExpansionSameCamera() {
        XCUIDevice.shared.orientation = .portrait
        for (sceneFlag, name) in [("-scene-city", "previous"), ("-scene-city-expanded", "expanded")] {
            launch([sceneFlag, "-pilot-mir", "-city-view", "square"])
            let camera = app.buttons["camera.menu"]
            let ready = NSPredicate(format: "enabled == true")
            expectation(for: ready, evaluatedWith: camera)
            waitForExpectations(timeout: 35)
            XCTAssertEqual(camera.value as? String, "Площадь 17 Сентября")
            attachFrame("city-square-\(name)")
        }
    }

    func testBlenderCastleAtMaximumZoom() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-scene-blender"])
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 35))
        let camera = app.buttons["camera.menu"]
        camera.tap()
        app.buttons["180°"].tap()
        XCTAssertEqual(camera.value as? String, "180°")
        app.pinch(withScale: 3, velocity: 1.5)
        attachFrame("city-masonry-zoom-180")
    }

    private func capturePilotViews(_ args: [String], prefix: String) {
        XCUIDevice.shared.orientation = .portrait
        launch(args)
        XCTAssertTrue(app.buttons["marker.story.mir.castle"].waitForExistence(timeout: 35), app.debugDescription)
        let camera = app.buttons["camera.menu"]
        for (scale, label) in [("Общий план", "overview"), ("Ближе", "near")] {
            camera.tap()
            app.buttons[scale].tap()
            for angle in [0, 90, 180, 270] {
                camera.tap()
                app.buttons["\(angle)°"].tap()
                XCTAssertEqual(camera.value as? String, "\(angle)°")
                capturePilotFrame("\(prefix)-\(label)-\(angle)")
            }
        }
    }

    private func capturePilotFrame(_ name: String) {
        attachFrame(name)
        for id in ["003", "005", "006"] {
            let marker = app.buttons["marker.poi.mir.\(id)"]
            print("PILOT_FRAME", name, id, marker.exists ? String(describing: marker.frame) : "offscreen", marker.isHittable)
        }
    }

    private func assertSceneMarkers(_ ids: [String]) {
        let markers = ids.map { app.buttons["marker.\($0)"] }
        for marker in markers {
            XCTAssertTrue(marker.exists, marker.identifier)
            XCTAssertTrue(marker.isHittable, marker.identifier)
        }
        for (index, marker) in markers.enumerated() where marker.exists {
            for other in markers.dropFirst(index + 1) where other.exists {
                XCTAssertFalse(marker.frame.intersects(other.frame), "Markers overlap")
            }
        }
    }

    private func attachFrame(_ name: String) {
        let frame = XCTAttachment(screenshot: app.screenshot())
        frame.name = name
        frame.lifetime = .keepAlways
        add(frame)
    }
}
