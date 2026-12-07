import RealityKit
import XCTest
@testable import Vieza

final class RefinedWaterTests: XCTestCase {
    func testShoreMixFollowsCameraAndFallsAwayAtOverviewHeight() {
        XCTAssertGreaterThan(SceneAtmosphere.shoreGain(eye: [-30, 5, 96], target: [14, 4, 38],
                                                       shore: SceneAtmosphere.mirShore), 0.85)
        XCTAssertGreaterThan(SceneAtmosphere.shoreGain(eye: [-301, 3, 109], target: [-279, 1, 115],
                                                       shore: SceneAtmosphere.nesvizhShore), 0.85)
        XCTAssertEqual(SceneAtmosphere.shoreGain(eye: [-700, 5, 430], target: [-680, 6, 414],
                                                 shore: SceneAtmosphere.nesvizhShore), 0)
        XCTAssertEqual(SceneAtmosphere.shoreGain(eye: [-286, 450, 110], target: [-286, 0, 110],
                                                 shore: SceneAtmosphere.nesvizhShore), 0)
    }

    @MainActor
    func testNesvizhBirdsPauseAndStayHiddenAtNight() {
        let motion = MirParkMotion(model: Entity(), root: Entity(), review: false,
                                   legacyRipples: false, nesvizh: true)
        motion.updateCamera(eye: [-286, 8, 110], phase: .sunset)
        for _ in 0..<140 { motion.step(0.1) }
        XCTAssertEqual(motion.birdsVisible, 0)
        for _ in 0..<35 { motion.step(0.1) }
        XCTAssertGreaterThan(motion.birdsVisible, 0)
        motion.pause()
        XCTAssertEqual(motion.birdsVisible, 0)
        motion.step(0.1)
        XCTAssertEqual(motion.birdsVisible, 0)
        motion.updateCamera(eye: [-286, 8, 110], phase: .night)
        for _ in 0..<600 { motion.step(0.1) }
        XCTAssertEqual(motion.birdsVisible, 0)
    }

    @MainActor
    func testMirReplacesOnlyPondSurfaceAndKeepsDynamicRenderer() async throws {
        #if VIEZA_SCENE_REFINEMENT && targetEnvironment(simulator)
        guard #available(iOS 26.0, *) else { throw XCTSkip("Dynamic water requires the newer simulator runtime.") }
        let water = try await MirPondAssets.load()
        XCTAssertEqual(water.surface.name, "WaterSurface")
        func formerPondMeshes(in entity: Entity) -> [Entity] {
            let matches = entity.name.hasPrefix("CastlePondSurface") && entity.components[ModelComponent.self] != nil
            return (matches ? [entity] : []) + entity.children.flatMap { formerPondMeshes(in: $0) }
        }
        let formerPond = formerPondMeshes(in: water.root)
        XCTAssertFalse(formerPond.isEmpty)
        XCTAssertTrue(formerPond.allSatisfy { !$0.isEnabled })
        let renderer = try MirPondRenderer(assets: water)
        renderer.updateCamera(eye: [75, 10, 105], phase: .sunset)
        for _ in 0..<20 where !renderer.hasRendered {
            renderer.step(delta: 0.08, animated: true)
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(renderer.hasRendered)
        XCTAssertGreaterThan(renderer.framesRendered, 0)
        #else
        throw XCTSkip("Landscape water is bundled in build 40.")
        #endif
    }

    @MainActor
    func testNesvizhReplacesBothSurfacesAndFreezesPhaseWhenMotionIsOff() async throws {
        #if VIEZA_SCENE_REFINEMENT && targetEnvironment(simulator)
        guard #available(iOS 26.0, *) else { throw XCTSkip("Dynamic water requires the newer simulator runtime.") }
        let modelURL = try await PackageReader.blenderURL(name: "Nesvizh.10", forceBadHash: false)
        let model = try await Entity(contentsOf: modelURL)
        let water = try await NesvizhMap.installRefinedWater(in: model)
        XCTAssertFalse(try XCTUnwrap(model.findEntity(named: "Environment")?.findEntity(named: "M010")).isEnabled)
        XCTAssertNotNil(model.findEntity(named: "MeadowBank40"))
        XCTAssertEqual(water.configuration.detailMasks.count, 2)
        let renderer = try RefinedWaterRenderer(assets: water)
        renderer.update(eye: [-275, 7, 100], phase: .day)
        for _ in 0..<20 where !renderer.hasRendered {
            renderer.step(0.08, animated: true)
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(renderer.hasRendered)
        XCTAssertGreaterThan(renderer.framesRendered, 0)
        let before = renderer.framesRendered
        for _ in 0..<5 { renderer.step(0.08, animated: false) }
        XCTAssertEqual(renderer.framesRendered, before)
        #else
        throw XCTSkip("Landscape water is bundled in build 40.")
        #endif
    }
}
