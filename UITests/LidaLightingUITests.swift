import XCTest

#if VIEZA_LIDA_LIGHT
final class LidaLightingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testPhasesKeepCameraAndShoreReturnsToPreviousOverview() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.270"].tap()
        let overview = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(overview.contains("270°"))
        XCTAssertTrue(overview.hasSuffix("День"))

        select("sunset", in: app)
        XCTAssertEqual(map.value as? String, overview.replacingOccurrences(of: "День", with: "Закат"))
        app.buttons["lida.shore.open"].tap()
        XCTAssertTrue((map.value as? String)?.hasPrefix("У озера") == true)
        XCTAssertTrue((map.value as? String)?.hasSuffix("Закат") == true)

        select("night", in: app)
        XCTAssertTrue((map.value as? String)?.hasPrefix("У озера") == true)
        XCTAssertTrue((map.value as? String)?.hasSuffix("Ночь") == true)
        #if VIEZA_LIDA_NIGHT
        let original = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(original.contains("12°"))
        app.buttons["lida.shore.views"].tap()
        app.buttons["lida.shore.east"].tap()
        let east = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(east.contains("60°"))
        XCTAssertTrue(east.hasSuffix("Ночь"))
        app.buttons["lida.shore.views"].tap()
        app.buttons["lida.shore.original"].tap()
        XCTAssertEqual(map.value as? String, original)
        #endif
        app.buttons["lida.shore.back"].tap()
        XCTAssertEqual(map.value as? String, overview.replacingOccurrences(of: "День", with: "Ночь"))
        XCTAssertTrue(app.buttons["lida.marker.castle"].isHittable)

        select("day", in: app)
        XCTAssertEqual(map.value as? String, overview)
    }

    #if VIEZA_LIDA_NIGHT
    @MainActor
    func testNightGediminasFocusReturnsToTheSameOverview() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.180"].tap()
        select("night", in: app)
        let overview = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(overview.contains("180°"))
        XCTAssertTrue(overview.hasSuffix("Ночь"))

        let marker = app.buttons["lida.marker.gediminas"]
        XCTAssertTrue(marker.isHittable)
        XCTAssertEqual(marker.frame.width, 46, accuracy: 2)
        marker.tap()
        XCTAssertTrue(app.staticTexts["lida.focus.title"].waitForExistence(timeout: 5))
        XCTAssertTrue((map.value as? String)?.hasPrefix("Памятник Гедимину") == true)
        XCTAssertTrue((map.value as? String)?.hasSuffix("Ночь") == true)
        app.buttons["lida.overview"].tap()
        XCTAssertEqual(map.value as? String, overview)
    }
    #endif

    #if VIEZA_LIDA_WEST
    @MainActor
    func testWestApproachKeepsSelectableMarkersAtOverviewAndZoom() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.270"].tap()
        select("night", in: app)
        let overview = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(overview.contains("270°"))
        XCTAssertTrue(overview.contains("2010 м"))
        let gateLabel = app.staticTexts["lida.west.gate.label"]
        XCTAssertTrue(gateLabel.exists)
        for name in ["castle", "gediminas", "church"] {
            let marker = app.buttons["lida.marker.\(name)"]
            XCTAssertTrue(marker.isHittable, name)
            XCTAssertEqual(marker.frame.width, 46, accuracy: 2, name)
        }

        app.buttons["lida.views"].tap()
        app.buttons["lida.zoom.in"].tap()
        let closer = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(closer.contains("270°"))
        XCTAssertTrue(closer.contains("1523 м"))
        let castle = app.buttons["lida.marker.castle"]
        XCTAssertTrue(castle.isHittable)
        castle.tap()
        XCTAssertTrue(app.staticTexts["lida.focus.title"].waitForExistence(timeout: 5))
        app.buttons["lida.overview"].tap()
        XCTAssertEqual(map.value as? String, closer)
        map.pinch(withScale: 2.6, velocity: 2)
        map.pinch(withScale: 2.6, velocity: 2)
        XCTAssertFalse(gateLabel.exists)
    }
    #endif

    #if VIEZA_LIDA_QUARTER
    @MainActor
    func testQuarterCatalogueAndMapReturnToPreviousCamera() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.270"].tap()
        let overview = try XCTUnwrap(map.value as? String)

        app.buttons["lida.places"].tap()
        let catalogue = app.buttons["lida.quarter.open"]
        XCTAssertTrue(catalogue.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["lida.quarter.place.hygge"].exists)
        XCTAssertTrue(app.buttons["lida.quarter.place.grill1323"].exists)
        catalogue.tap()
        let back = app.buttons["lida.quarter.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let quarter = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(quarter.hasPrefix("Квартал у замка"))

        for (id, title) in [("tavlai", "Дом Валентина Тавлая"), ("grill1323", "Гриль-бар 1323")] {
            let place = app.buttons["lida.quarter.marker.\(id)"]
            XCTAssertTrue(place.isHittable, id)
            XCTAssertEqual(place.frame.width, 46, accuracy: 2, id)
            place.tap()
            let heading = app.staticTexts["lida.quarter.focus.title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            XCTAssertEqual(heading.label, title)
            app.buttons["lida.quarter.place.back"].tap()
            XCTAssertEqual(map.value as? String, quarter)
        }

        let parking = app.buttons["lida.quarter.marker.parking_south"]
        XCTAssertTrue(parking.isHittable)
        XCTAssertEqual(parking.frame.width, 46, accuracy: 2)
        parking.tap()
        XCTAssertTrue(app.staticTexts["lida.quarter.focus.title"].waitForExistence(timeout: 5))
        XCTAssertTrue((map.value as? String)?.hasPrefix("Парковка") == true)
        XCTAssertTrue(app.staticTexts["lida.quarter.focus.accuracy"].exists)
        app.buttons["lida.quarter.place.back"].tap()
        XCTAssertEqual(map.value as? String, quarter)

        back.tap()
        XCTAssertEqual(map.value as? String, overview)
        app.buttons["lida.places"].tap()
        let cafe = app.buttons["lida.quarter.place.hygge"]
        XCTAssertTrue(cafe.waitForExistence(timeout: 5))
        cafe.tap()
        XCTAssertTrue(app.staticTexts["lida.quarter.focus.title"].waitForExistence(timeout: 5))
        XCTAssertTrue((map.value as? String)?.hasPrefix("Хюгге") == true)
        app.buttons["lida.quarter.place.back"].tap()
        XCTAssertEqual(map.value as? String, overview)
    }
    #endif

    #if VIEZA_LIDA_CONNECTIONS
    @MainActor
    func testLidaConnectionsFocusAcrossThreePlacesAndReturnsFromCafe() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        let original = try XCTUnwrap(map.value as? String)
        app.buttons["lida.places"].tap()
        app.buttons["lida.connections.open"].tap()
        let parking = app.buttons["lida.connections.marker.parking"]
        XCTAssertTrue(parking.waitForExistence(timeout: 5))
        XCTAssertTrue(parking.isHittable)
        XCTAssertEqual(parking.frame.width, 46, accuracy: 2)
        XCTAssertTrue(app.buttons["lida.connections.marker.gate"].isHittable)
        XCTAssertTrue(app.buttons["lida.connections.marker.grill"].isHittable)
        let overview = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(overview.contains("270°"))

        parking.tap()
        let guidance = app.staticTexts["lida.connections.guidance"]
        XCTAssertTrue(guidance.label.contains("выход с парковки не подтверждён"))
        app.buttons["lida.connections.place.gate"].tap()
        XCTAssertEqual(app.staticTexts["lida.connections.title"].label, "Западные ворота")
        app.buttons["lida.views"].tap()
        let portal = try XCTUnwrap(map.value as? String)
        app.buttons["lida.zoom.in"].tap()
        XCTAssertNotEqual(map.value as? String, portal)
        app.buttons["lida.connections.place.grill"].tap()
        XCTAssertEqual(app.staticTexts["lida.connections.title"].label, "Гриль-бар 1323")
        app.buttons["lida.connections.back"].tap()
        XCTAssertEqual(map.value as? String, overview)

        select("night", in: app)
        let nightOverview = overview.replacingOccurrences(of: "День", with: "Ночь")
        let phaseUpdate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", nightOverview), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [phaseUpdate], timeout: 5), .completed)
        app.buttons["lida.connections.marker.grill"].tap()
        XCTAssertTrue((map.value as? String)?.hasSuffix("Ночь") == true)
        app.buttons["lida.connections.back"].tap()
        XCTAssertEqual(map.value as? String, nightOverview)
        app.buttons["lida.connections.back"].tap()
        XCTAssertEqual(map.value as? String, original.replacingOccurrences(of: "День", with: "Ночь"))
    }
    #endif

    #if VIEZA_LIDA_COURTYARD
    @MainActor
    func testCourtyardFromCastleRestoresZoomAndPhase() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        app.buttons["lida.marker.castle"].tap()
        let open = app.buttons["lida.courtyard.open.castle"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let originalFocus = try XCTUnwrap(map.value as? String)
        app.buttons["lida.views"].tap()
        app.buttons["lida.zoom.in"].tap()
        let zoomed = try XCTUnwrap(map.value as? String)
        XCTAssertNotEqual(zoomed, originalFocus)
        select("night", in: app)
        let nightFocus = zoomed.replacingOccurrences(of: "День", with: "Ночь")
        waitForMapValue(nightFocus, map: map)

        open.tap()
        XCTAssertTrue(app.staticTexts["lida.courtyard.title"].waitForExistence(timeout: 5))
        let reverse = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(reverse.hasPrefix("Двор замка, К западным воротам"))
        app.buttons["lida.courtyard.views"].tap()
        app.buttons["lida.courtyard.view.from_entry"].tap()
        let entrance = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(entrance.hasPrefix("Двор замка, От западных ворот"))
        XCTAssertNotEqual(entrance, reverse)
        select("day", in: app)
        waitForMapValue(entrance.replacingOccurrences(of: "Ночь", with: "День"), map: map)
        app.buttons["lida.courtyard.back"].tap()
        waitForMapValue(nightFocus, map: map)
        XCTAssertTrue(open.isHittable)
    }

    @MainActor
    func testCourtyardFromWestGateReturnsToGateCard() throws {
        let app = openLida()
        let map = app.otherElements["lida.map"]
        app.buttons["lida.places"].tap()
        app.buttons["lida.connections.open"].tap()
        app.buttons["lida.connections.marker.gate"].tap()
        let open = app.buttons["lida.courtyard.open.gate"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let gate = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(gate.hasPrefix("Западные ворота"))
        open.tap()
        XCTAssertTrue(app.staticTexts["lida.courtyard.title"].waitForExistence(timeout: 5))
        XCTAssertTrue((map.value as? String)?.hasPrefix("Двор замка, К западным воротам") == true)
        app.buttons["lida.courtyard.back"].tap()
        waitForMapValue(gate, map: map)
        XCTAssertTrue(open.isHittable)
    }

    @MainActor
    private func waitForMapValue(_ value: String, map: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let matching = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [matching], timeout: 5), .completed,
                       "Map value was \(String(describing: map.value))", file: file, line: line)
    }
    #endif

    #if VIEZA_LIDA_CASTLE_REVISION
    @MainActor
    func testCastleRevisionBaselineMatchesCourtyardGalleryAndShoreCameras() throws {
        let withRevision = try castleRevisionCameraValues(baseline: false)
        let baseline = try castleRevisionCameraValues(baseline: true)
        XCTAssertEqual(withRevision, baseline)
    }

    @MainActor
    private func castleRevisionCameraValues(baseline: Bool) throws -> [String] {
        var flags = ["--lida-gallery-camera"]
        if baseline { flags.append("--lida-castle-baseline") }
        let app = openLida(launchArguments: flags)
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        app.buttons["lida.marker.castle"].tap()
        let open = app.buttons["lida.courtyard.open.castle"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let previous = try XCTUnwrap(map.value as? String)
        open.tap()
        XCTAssertTrue(app.staticTexts["lida.courtyard.title"].waitForExistence(timeout: 5))
        let court = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(court.hasPrefix("Двор замка, К западным воротам"))
        app.buttons["lida.courtyard.views"].tap()
        app.buttons["lida.courtyard.view.gallery"].tap()
        let gallery = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(gallery.hasPrefix("Двор замка, Галерея крупно"))
        app.buttons["lida.courtyard.back"].tap()
        waitForMapValue(previous, map: map)
        app.buttons["lida.overview"].tap()
        app.buttons["lida.shore.open"].tap()
        let original = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(original.hasPrefix("У озера"))
        app.buttons["lida.shore.views"].tap()
        app.buttons["lida.shore.east"].tap()
        let east = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(east.hasPrefix("У озера"))
        XCTAssertNotEqual(east, original)
        return [court, gallery, original, east]
    }
    #endif

    #if VIEZA_LIDA_CITY_BLOCKS
    @MainActor
    func testCityBlocksMatchesFourDaytimeViewsAndCourtyardCamera() throws {
        let current = try cityBlocksViews(baseline: false)
        let baseline = try cityBlocksViews(baseline: true)
        XCTAssertEqual(current, baseline)
    }

    @MainActor
    private func cityBlocksViews(baseline: Bool) throws -> [String] {
        let arguments = baseline ? ["--lida-blocks-baseline"] : []
        let app = openLida(launchArguments: arguments)
        let map = app.otherElements["lida.map"]
        var values: [String] = []
        for angle in [0, 90, 180, 270] {
            app.buttons["lida.views"].tap()
            app.buttons["lida.view.\(angle)"].tap()
            let camera = try XCTUnwrap(map.value as? String)
            XCTAssertTrue(camera.hasPrefix("Обзор, \(angle)°") && camera.hasSuffix("День"), camera)
            values.append(camera)
        }
        app.terminate()
        let courtyard = openLida(launchArguments: arguments + ["--lida-blocks-courtyard"])
        defer { courtyard.terminate() }
        let courtyardMap = courtyard.otherElements["lida.map"]
        let close = try XCTUnwrap(courtyardMap.value as? String)
        XCTAssertTrue(close.hasPrefix("Обзор") && close.hasSuffix("День"), close)
        XCTAssertFalse(close.contains("2010 м"), close)
        courtyard.buttons["lida.views"].tap()
        courtyard.buttons["lida.zoom.in"].tap()
        XCTAssertNotEqual(courtyardMap.value as? String, close)
        courtyard.buttons["lida.views"].tap()
        courtyard.buttons["lida.view.reset"].tap()
        waitForMapValue(values[0], map: courtyardMap)
        return values + [close]
    }

    @MainActor
    func testCityBlocksOrdinaryGestureRotatesTowardTownAtSunset() throws {
        let app = openLida()
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        select("sunset", in: app)
        let before = try XCTUnwrap(map.value as? String)
        let start = map.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.25))
        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.25))
        start.press(forDuration: 0.14, thenDragTo: end)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", before), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        let rotated = try XCTUnwrap(map.value as? String)
        let pose = rotated.components(separatedBy: ", ")
        let azimuth = try XCTUnwrap(pose.dropFirst().first.flatMap { Int($0.dropLast()) })
        XCTAssertTrue((30...145).contains(azimuth), rotated)
        XCTAssertTrue(rotated.hasSuffix("Закат"), rotated)
        XCTAssertEqual(Array(pose.dropFirst(2)), Array(before.components(separatedBy: ", ").dropFirst(2)))
    }
    #endif

    #if VIEZA_LIDA_SHORE_REVISION
    @MainActor
    func testShoreRevisionKeepsMatchedCamerasWithBaselineAndReflectionControl() throws {
        let current = try shoreRevisionCameras(arguments: [])
        let baseline = try shoreRevisionCameras(arguments: ["--lida-shore-baseline"])
        let reflectionOff = try shoreRevisionCameras(arguments: ["--lida-no-reflection"])
        XCTAssertEqual(current, baseline)
        XCTAssertEqual(current, reflectionOff)
    }

    @MainActor
    private func shoreRevisionCameras(arguments: [String]) throws -> [String] {
        let app = openLida(launchArguments: arguments)
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        let starting = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(starting.hasPrefix("Обзор, 0°") && starting.hasSuffix("День"), starting)
        app.buttons["lida.shore.open"].tap()
        let primary = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(primary.hasPrefix("У озера, 12°") && primary.hasSuffix("День"), primary)
        app.buttons["lida.shore.views"].tap()
        app.buttons["lida.shore.east"].tap()
        let east = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(east.hasPrefix("У озера, 60°") && east.hasSuffix("День"), east)
        select("sunset", in: app)
        waitForMapValue(east.replacingOccurrences(of: "День", with: "Закат"), map: map)
        let sunset = try XCTUnwrap(map.value as? String)
        select("night", in: app)
        waitForMapValue(east.replacingOccurrences(of: "День", with: "Ночь"), map: map)
        let night = try XCTUnwrap(map.value as? String)
        app.buttons["lida.shore.back"].tap()
        waitForMapValue(starting.replacingOccurrences(of: "День", with: "Ночь"), map: map)
        return [starting, primary, sunset, night]
    }
    #endif

    #if VIEZA_LIDA_CHURCH_SQUARE
    @MainActor
    func testChurchSquareKeepsMatchedDayAndSunsetCameras() throws {
        let current = try churchSquareCameras(baseline: false)
        let baseline = try churchSquareCameras(baseline: true)
        XCTAssertEqual(current, baseline)
    }

    @MainActor
    private func churchSquareCameras(baseline: Bool) throws -> [String] {
        let app = openLida(launchArguments: baseline ? ["--lida-church-square-baseline"] : [])
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        var values: [String] = []
        for (phase, title) in [("day", "День"), ("sunset", "Закат")] {
            if phase != "day" { select(phase, in: app) }
            for angle in [180, 270] {
                app.buttons["lida.views"].tap()
                app.buttons["lida.view.\(angle)"].tap()
                let value = try XCTUnwrap(map.value as? String)
                XCTAssertTrue(value.hasPrefix("Обзор, \(angle)°") && value.hasSuffix(title), value)
                for id in ["church", "gediminas"] {
                    let pin = app.buttons["lida.marker.\(id)"]
                    XCTAssertTrue(pin.isHittable, id)
                    XCTAssertEqual(pin.frame.width, 46, accuracy: 2, id)
                }
                values.append(value)
            }
        }
        return values
    }

    @MainActor
    func testChurchSquareRotatesAndRestoresCameraAndPhaseFromBothCards() throws {
        let app = openLida()
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.180"].tap()
        select("sunset", in: app)
        let before = try XCTUnwrap(map.value as? String)
        let start = map.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.22))
        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.22))
        start.press(forDuration: 0.14, thenDragTo: end)
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", before), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        let overview = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(overview.hasPrefix("Обзор") && overview.hasSuffix("Закат"), overview)

        for (id, title) in [("church", "Крестовоздвиженский костёл"), ("gediminas", "Памятник Гедимину")] {
            let pin = app.buttons["lida.marker.\(id)"]
            XCTAssertTrue(pin.isHittable, id)
            pin.tap()
            let heading = app.staticTexts["lida.focus.title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            XCTAssertEqual(heading.label, title)
            if id == "church" {
                let focus = try XCTUnwrap(map.value as? String)
                XCTAssertTrue(focus.hasPrefix(title), focus)
            }
            select("day", in: app)
            XCTAssertTrue((map.value as? String)?.hasSuffix("День") == true)
            app.buttons["lida.overview"].tap()
            waitForMapValue(overview, map: map)
        }
    }
    #endif

    #if VIEZA_LIDA_CASTLE_STREET
    @MainActor
    func testCastleStreetMatchedQuarterCamerasAndDistinctAddresses() throws {
        let final = try castleStreetQuarterValues(baseline: false)
        let baseline = try castleStreetQuarterValues(baseline: true)
        XCTAssertEqual(final, baseline)
    }

    @MainActor
    private func castleStreetQuarterValues(baseline: Bool) throws -> [String] {
        var arguments = ["--lida-street-qa-cameras"]
        if baseline { arguments.append("--lida-street-baseline") }
        let app = openLida(launchArguments: arguments)
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        let overview = try XCTUnwrap(map.value as? String)
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.quarter"].tap()
        XCTAssertTrue(app.buttons["lida.quarter.back"].waitForExistence(timeout: 5))

        var values: [String] = []
        for angle in [191, 254] {
            app.buttons["lida.views"].tap()
            app.buttons["lida.quarter.qa.\(angle)"].tap()
            let value = try XCTUnwrap(map.value as? String)
            XCTAssertTrue(value.hasPrefix("Квартал у замка, \(angle)°"), value)
            values.append(value)
            let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            frame.name = "\(baseline ? "baseline" : "final")-quarter-\(angle)"
            frame.lifetime = .keepAlways
            add(frame)
            if !baseline {
                for (id, name) in [("hygge", "Хюгге"), ("big_smak", "Биг Смак"),
                                   ("tavlai", "Дом Валентина Тавлая"), ("grill1323", "Гриль-бар 1323")] {
                    let marker = app.buttons["lida.quarter.marker.\(id)"]
                    XCTAssertTrue(marker.isHittable, id)
                    XCTAssertEqual(marker.frame.width, 46, accuracy: 2, id)
                    marker.tap()
                    let heading = app.staticTexts["lida.quarter.focus.title"]
                    XCTAssertTrue(heading.waitForExistence(timeout: 5))
                    XCTAssertEqual(heading.label, name)
                    if id == "big_smak" || id == "hygge" {
                        XCTAssertTrue(app.staticTexts["Замковая ул., 3"].exists)
                    }
                    app.buttons["lida.quarter.place.back"].tap()
                    waitForMapValue(value, map: map)
                }
            }
        }
        app.buttons["lida.quarter.back"].tap()
        waitForMapValue(overview, map: map)
        return values
    }

    @MainActor
    func testCastleStreetSunsetGestureThenTavlaiCardAndReturn() throws {
        let app = openLida(launchArguments: ["--lida-street-qa-cameras"])
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        app.buttons["lida.views"].tap()
        app.buttons["lida.view.quarter"].tap()
        XCTAssertTrue(app.buttons["lida.quarter.back"].waitForExistence(timeout: 5))
        select("sunset", in: app)
        app.buttons["lida.views"].tap()
        app.buttons["lida.quarter.qa.191"].tap()
        let before = try XCTUnwrap(map.value as? String)
        let start = map.coordinate(withNormalizedOffset: CGVector(dx: 0.29, dy: 0.26))
        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.26))
        start.press(forDuration: 0.14, thenDragTo: end)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", before), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        let rotated = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(rotated.hasPrefix("Квартал у замка") && rotated.contains("Закат"), rotated)
        let museum = app.buttons["lida.quarter.marker.tavlai"]
        XCTAssertTrue(museum.isHittable)
        museum.tap()
        let title = app.staticTexts["lida.quarter.focus.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Дом Валентина Тавлая")
        let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        frame.name = "sunset-tavlai-card"
        frame.lifetime = .keepAlways
        add(frame)
        app.buttons["lida.quarter.place.back"].tap()
        waitForMapValue(rotated, map: map)
    }
    #endif

    #if VIEZA_LIDA_COURTYARD_FINISH
    @MainActor
    func testCourtyardNightGateCapture() throws {
        let app = openLida()
        defer { app.terminate() }
        app.buttons["lida.marker.castle"].tap()
        let open = app.buttons["lida.courtyard.open.castle"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.staticTexts["lida.courtyard.title"].waitForExistence(timeout: 5))
        let map = app.otherElements["lida.map"]
        let gate = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(gate.hasPrefix("Двор замка, К западным воротам"))
        select("night", in: app)
        waitForMapValue(gate.replacingOccurrences(of: "День", with: "Ночь"), map: map)
        let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        frame.name = "r3-night-gate-probe"
        frame.lifetime = .keepAlways
        add(frame)
    }

    @MainActor
    func testCourtyardFinishComparisonKeepsBothCamerasAcrossThreePhases() throws {
        let final = try courtyardFinishValues(baseline: false)
        let baseline = try courtyardFinishValues(baseline: true)
        XCTAssertEqual(final, baseline)
    }

    @MainActor
    private func courtyardFinishValues(baseline: Bool) throws -> [String] {
        var flags = ["--lida-gallery-camera"]
        if baseline { flags.append("--lida-materials-baseline") }
        let app = openLida(launchArguments: flags)
        defer { app.terminate() }
        let map = app.otherElements["lida.map"]
        app.buttons["lida.marker.castle"].tap()
        let open = app.buttons["lida.courtyard.open.castle"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        let previous = try XCTUnwrap(map.value as? String)
        open.tap()
        XCTAssertTrue(app.staticTexts["lida.courtyard.title"].waitForExistence(timeout: 5))
        let gate = try XCTUnwrap(map.value as? String)
        app.buttons["lida.courtyard.views"].tap()
        app.buttons["lida.courtyard.view.gallery"].tap()
        let gallery = try XCTUnwrap(map.value as? String)
        XCTAssertTrue(gate.hasPrefix("Двор замка, К западным воротам"))
        XCTAssertTrue(gallery.hasPrefix("Двор замка, Галерея крупно"))
        var values = [gate, gallery]
        for (id, title) in [("sunset", "Закат"), ("night", "Ночь")] {
            select(id, in: app)
            let expectedGallery = gallery.replacingOccurrences(of: "День", with: title)
            waitForMapValue(expectedGallery, map: map)
            values.append(try XCTUnwrap(map.value as? String))
            app.buttons["lida.courtyard.views"].tap()
            app.buttons["lida.courtyard.view.back_to_gate"].tap()
            waitForMapValue(gate.replacingOccurrences(of: "День", with: title), map: map)
            values.append(try XCTUnwrap(map.value as? String))
            app.buttons["lida.courtyard.views"].tap()
            app.buttons["lida.courtyard.view.gallery"].tap()
            waitForMapValue(expectedGallery, map: map)
        }
        app.buttons["lida.courtyard.back"].tap()
        waitForMapValue(previous, map: map)
        return values
    }
    #endif

    @MainActor
    private func openLida(launchArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += launchArguments
        app.launchInDestinationList()
        let destination = app.buttons["destination.lida"]
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        if !destination.isHittable { app.swipeUp() }
        destination.tap()
        XCTAssertTrue(app.otherElements["lida.map"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    private func select(_ phase: String, in app: XCUIApplication) {
        app.buttons["lida.phase"].tap()
        app.buttons["lida.phase.\(phase)"].tap()
    }
}
#endif
