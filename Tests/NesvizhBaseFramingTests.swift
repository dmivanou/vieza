import XCTest
import RealityKit
import simd
@testable import Vieza

final class NesvizhBaseFramingTests: XCTestCase {
    @MainActor
    func testRealityKitLoadsTheExportWithinTheDeclaredEnvelope() async throws {
        #if VIEZA_NESVIZH_BASE
        let resource = NesvizhMap.resourceName
        let anchors = try NesvizhAnchors.load()
        let base = try NesvizhBaseFraming.load(sceneResource: resource, anchors: anchors)
        let url = try await PackageReader.blenderURL(name: resource, forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        let bounds = model.visualBounds(relativeTo: nil)
        let outline = base.rim + base.underside
        let minimum = outline.reduce(outline[0], simd_min)
        let maximum = outline.reduce(outline[0], simd_max)
        for axis in 0..<3 {
            XCTAssertGreaterThanOrEqual(bounds.min[axis], minimum[axis] - 1)
            XCTAssertLessThanOrEqual(bounds.max[axis], maximum[axis] + 1)
        }
        XCTAssertLessThan(bounds.min.y, -10, "The scene includes the sidewall and underside")
        #else
        throw XCTSkip("Основание входит в сборку 34.")
        #endif
    }

    @MainActor
    func testPackagedBaseAndAllPlacesFitTheOverviewAtEveryAngle() throws {
        #if VIEZA_NESVIZH_BASE
        XCTAssertEqual(NesvizhMap.resourceName, "Nesvizh.10")
        XCTAssertEqual(NesvizhMap.lightResourceName, "NesvizhLights.10")
        XCTAssertNil(Bundle.main.url(forResource: "Nesvizh.07", withExtension: "usdz"))
        let bytes = try PackageReader.checkedSceneBytes(name: NesvizhMap.catalogueName, extension: "json")
        let catalogue = try PackageReader.decode(bytes)
        let anchors = try NesvizhAnchors.load()
        let base = try NesvizhBaseFraming.load(sceneResource: NesvizhMap.resourceName, anchors: anchors)
        let walk = try NesvizhWalk.load(in: catalogue, sceneResource: NesvizhMap.resourceName)
        XCTAssertEqual(catalogue.stories.count, 4)
        XCTAssertEqual(catalogue.pois.count, 33)
        XCTAssertEqual(walk.plans.count, 3)
        let places = catalogue.places.map { $0.position.sceneXZ(relativeTo: anchors.origin) }
        XCTAssertTrue(places.allSatisfy { contains($0, in: base.rim) })
        let walkPoints = walk.plans.flatMap { $0.scenePoints(origin: anchors.origin) }
        XCTAssertEqual(walkPoints.count, 8_567)
        XCTAssertTrue(walkPoints.allSatisfy { contains(SIMD2(Double($0.x), Double($0.z)), in: base.rim) })
        for size in [CGSize(width: 375, height: 470), CGSize(width: 402, height: 640)] {
            let viewport = CGRect(origin: .zero, size: size).insetBy(dx: 31, dy: 35)
            for angle in 0..<360 {
                let camera = base.orbit(in: size, azimuth: Float(angle) * .pi / 180)
                let transform = simd_inverse(camera.transform)
                let fits = base.subjects.allSatisfy { point in
                    guard let screen = SceneProjection.point(world: point, worldToCamera: transform,
                        horizontalFOV: camera.horizontalFOV, size: size) else { return false }
                    return viewport.contains(screen)
                }
                XCTAssertTrue(fits, "\(size), \(angle)°")
            }
        }
        #else
        throw XCTSkip("Основание входит в сборку 34.")
        #endif
    }

    private func contains(_ point: SIMD2<Double>, in ring: [SIMD3<Float>]) -> Bool {
        var inside = false
        var previous = ring[ring.count - 1]
        for vertex in ring {
            let startZ = Double(previous.z)
            let endZ = Double(vertex.z)
            if (startZ > point.y) != (endZ > point.y) {
                let x = Double(previous.x) + Double(vertex.x - previous.x) * (point.y - startZ) / (endZ - startZ)
                if point.x < x { inside.toggle() }
            }
            previous = vertex
        }
        return inside
    }
}
