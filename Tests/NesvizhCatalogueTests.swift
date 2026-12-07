import RealityKit
import XCTest
import simd
@testable import Vieza

final class NesvizhCatalogueTests: XCTestCase {
    @MainActor
    func testEveryBundledPlaceCanBeCenteredBeyondTheInitialFrame() throws {
        #if VIEZA_NESVIZH_ATMOSPHERE
        let data = try PackageReader.checkedSceneBytes(name: NesvizhMap.catalogueName, extension: "json")
        let catalogue = try PackageReader.decode(data)
        XCTAssertEqual(catalogue.stories.count, 4)
        XCTAssertGreaterThan(catalogue.pois.count, 21)
        XCTAssertEqual(Set(catalogue.pois.compactMap(\.category)), Set(PlaceCategory.nesvizhCategories))
        let anchors = try NesvizhAnchors.load()
        let model = ModelEntity(mesh: .generateBox(size: [2000, 35, 1200]))
        let map = try NesvizhMap(model: model, anchors: anchors)
        let size = CGSize(width: 375, height: 550)
        var outside = 0
        for place in catalogue.places {
            let point = map.markerAnchor(for: place)
            let region = map.region(for: place)
            let centred = NesvizhOrbit(target: region.target, distance: region.distance(in: size), azimuth: .pi / 2)
            let projection = try XCTUnwrap(SceneProjection.point(world: point, worldToCamera: simd_inverse(centred.transform),
                                                                 horizontalFOV: centred.horizontalFOV, size: size))
            XCTAssertEqual(projection.x, size.width / 2, accuracy: 0.02, place.id)
            XCTAssertEqual(projection.y, size.height / 2, accuracy: 0.02, place.id)
            let isOutside = [Float(0), .pi / 2, .pi, 3 * .pi / 2].contains { angle in
                let orbit = NesvizhOrbit(target: map.overview.target, distance: map.overview.distance(in: size), azimuth: angle)
                guard let overviewPoint = SceneProjection.point(world: point, worldToCamera: simd_inverse(orbit.transform),
                                                                 horizontalFOV: orbit.horizontalFOV, size: size) else { return true }
                return !CGRect(origin: .zero, size: size).contains(overviewPoint)
            }
            if isOutside { outside += 1 }
            XCTAssertTrue(place.facts.allSatisfy { $0.key != "opening_hours" || $0.state == "verified" })
            if ["poi.nesvizh.osm.way.1172666792", "poi.nesvizh.osm.way.974538832"].contains(place.id) {
                XCTAssertTrue(place.facts.contains { $0.key == "access" && $0.state == "unknown" })
                XCTAssertNil(place.route)
            }
        }
        XCTAssertGreaterThan(outside, 0)
        #else
        throw XCTSkip("Расширенный каталог доступен в схеме Atmosphere.")
        #endif
    }

    func testCoincidentPlacesStayIndividuallySelectable() throws {
        #if VIEZA_NESVIZH_ATMOSPHERE
        let catalogue = try PackageReader.decode(PackageReader.checkedSceneBytes(name: "nesvizh.catalogue.06", extension: "json"))
        let landmark = try XCTUnwrap(catalogue.stories.first)
        let places = Array(catalogue.pois.prefix(2))
        XCTAssertEqual(places.count, 2)
        let anchor = CGPoint(x: 120, y: 250)
        let groups = NesvizhMarkerGroup.group(([landmark] + places).map { ($0, anchor) })
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].single?.id, landmark.id)
        XCTAssertEqual(groups[1].places.map(\.id), places.map(\.id))
        XCTAssertEqual(groups[1].anchor, anchor)
        #else
        throw XCTSkip("Расширенный каталог доступен в схеме Atmosphere.")
        #endif
    }
}
