import XCTest
import simd
@testable import Vieza

final class NesvizhFocusesTests: XCTestCase {
    func testAuthoredCamerasMatchCatalogueAndPreserveTargetsWhenZoomed() throws {
        #if VIEZA_NESVIZH_LANDMARKS
        let catalogue = try PackageReader.decode(PackageReader.checkedSceneBytes(name: "nesvizh.catalogue.07", extension: "json"))
        let focuses = try NesvizhFocuses.load(in: catalogue)
        XCTAssertEqual(Set(focuses.places.map(\.id)), [
            "poi.nesvizh.osm.way.128273504",
            "poi.nesvizh.osm.relation.14560689",
            "poi.nesvizh.osm.node.1555819665",
            "poi.nesvizh.osm.node.974408122"
        ])
        let size = CGSize(width: 393, height: 700)
        for focus in focuses.places {
            let orbit = focus.orbit(scale: 1)
            XCTAssertLessThan(simd_distance(orbit.eye, focus.eyeUSD), 0.001)
            XCTAssertEqual(orbit.horizontalFOV, focus.horizontalFOVDegrees)
            for scale: Float in [0.7, 1, 1.7] {
                let orbit = focus.orbit(scale: scale)
                let projected = try XCTUnwrap(SceneProjection.point(world: focus.targetUSD,
                    worldToCamera: simd_inverse(orbit.transform), horizontalFOV: orbit.horizontalFOV, size: size))
                XCTAssertEqual(projected.x, size.width / 2, accuracy: 0.02, focus.id)
                XCTAssertEqual(projected.y, size.height / 2, accuracy: 0.02, focus.id)
            }
        }
        #else
        throw XCTSkip("Авторские ракурсы включены в сборке 31.")
        #endif
    }
}
