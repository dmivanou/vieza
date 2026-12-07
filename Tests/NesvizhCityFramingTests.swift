import XCTest
import simd
@testable import Vieza

final class NesvizhCityFramingTests: XCTestCase {
    @MainActor
    func testAllRouteVariantsAndFourRoofsFitThroughoutAnOrbit() throws {
        #if VIEZA_NESVIZH_CITY
        let catalogue = try PackageReader.decode(PackageReader.checkedSceneBytes(name: "nesvizh.catalogue.07", extension: "json"))
        let walk = try NesvizhWalk.load(in: catalogue, sceneResource: NesvizhMap.resourceName)
        let anchors = try NesvizhAnchors.load()
        let cities = try NesvizhCityFraming(anchors: anchors, walk: walk)
        let roofs = NesvizhLandmark.allCases.compactMap { anchors.roof(of: $0) }
        let route = walk.plans.flatMap { $0.scenePoints(origin: anchors.origin) }
        let points = roofs + route + cities.subjects
        for size in [CGSize(width: 375, height: 495), CGSize(width: 402, height: 667)] {
            let usefulArea = CGRect(origin: .zero, size: size).insetBy(dx: 24, dy: 28)
            for angle in stride(from: 0, to: 360, by: 5) {
                let orbit = cities.orbit(in: size, azimuth: Float(angle) * .pi / 180)
                let transform = simd_inverse(orbit.transform)
                let allVisible = points.allSatisfy { world in
                    guard let projected = SceneProjection.point(world: world, worldToCamera: transform,
                        horizontalFOV: orbit.horizontalFOV, size: size) else { return false }
                    return usefulArea.contains(projected)
                }
                XCTAssertTrue(allVisible, "\(size), \(angle)°")
                XCTAssertEqual(orbit.target, cities.target)
            }
        }
        #else
        throw XCTSkip("Общий план города включён в сборке 33.")
        #endif
    }
}
