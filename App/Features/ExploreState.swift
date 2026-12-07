import SwiftUI
import os
import RealityKit

@MainActor @Observable final class ExploreState {
    var catalogue: Catalogue?
    var packageError: String?
    var scene: SceneAsset?
    var sceneClosed = false
    var sceneGeneration = 0
    private var sceneTask: Task<Void, Never>?
    var metricsEnabled: Bool { arguments.contains("-qa-metrics") }
    var profiling: Bool { arguments.contains("-profile-scene") || metricsEnabled }
    var metricsStatus = "Подготовка"
    @ObservationIgnored var metrics: SceneMetrics?
    @ObservationIgnored private var mountedGeneration: Int?
    var sceneMounted: Bool { mountedGeneration != nil }
    var sceneSource: SceneSource {
        #if targetEnvironment(simulator) || VIEZA_LIGHTING
        if arguments.contains("-scene-city-art") { return .artCity }
        #endif
        if arguments.contains("-scene-city-expanded") { return .expandedCity }
        if arguments.contains("-scene-city") { return .city }
        if arguments.contains("-scene-blender") { return .blender }
        if arguments.contains("-scene-prototype") || arguments.contains("-qa-metrics")
            || arguments.contains("-qa-candidates") { return .prototype }
        #if VIEZA_LIGHTING
        return .artCity
        #elseif targetEnvironment(simulator)
        return .prototype
        #else
        return .expandedCity
        #endif
    }
    var usesPilotCatalogue: Bool { arguments.contains("-pilot-mir") || sceneSource.usesExpandedOrbit }
    var usesCenterExperience: Bool {
        #if VIEZA_CENTER
        return sceneSource == .artCity
        #else
        return false
        #endif
    }
    var usesMirQuarter: Bool {
        #if VIEZA_MIR_QUARTER
        sceneSource == .artCity
        #else
        false
        #endif
    }
    var westOverviewWeight: Float {
        guard usesMirQuarter, cityViewpoint == nil, !isGuidedMap, mapTarget == nil, mapFocusID == nil else { return 0 }
        let start: Float = 0.70710677
        let t = max(0, min(1, (-sin(azimuth) - start) / (1 - start)))
        return t * t * (3 - 2 * t)
    }
    var usesStreetsExperience: Bool {
        #if VIEZA_STREETS
        return sceneSource == .artCity
        #else
        return false
        #endif
    }
    var offersStreetDetailViews: Bool {
        #if DEBUG
        usesStreetsExperience || (usesCenterExperience && arguments.contains("-qa-streets-baseline"))
        #else
        usesStreetsExperience
        #endif
    }
    var usesParkExperience: Bool {
        #if VIEZA_PARK
        return sceneSource == .artCity
        #else
        return false
        #endif
    }
    var usesPondExperience: Bool {
        #if VIEZA_WATER
        return usesParkExperience
        #else
        return false
        #endif
    }
    var usesHorizonExperience: Bool {
        #if VIEZA_HORIZON
        return usesParkExperience
        #else
        return false
        #endif
    }
    var usesFullscreenScene: Bool {
        #if VIEZA_FULLSCREEN
        return usesParkExperience
        #else
        return false
        #endif
    }
    var usesTabletop: Bool {
        #if VIEZA_TABLETOP
        return usesParkExperience
        #else
        return false
        #endif
    }
    var tabletopRequested = false
    var usesWalk: Bool {
        #if VIEZA_WALK
        usesParkExperience
        #else
        false
        #endif
    }
    private(set) var walk: MirWalk?
    var walkStepIndex: Int?
    var cafePreviewID: String?
    var walkProjection: [CGPoint?] = []
    var isGuidedMap: Bool { walkStepIndex != nil || cafePreviewID != nil }
    var walkStep: MirWalk.Step? {
        guard let walk, let walkStepIndex, walk.steps.indices.contains(walkStepIndex) else { return nil }
        return walk.steps[walkStepIndex]
    }
    var cafePreview: MirWalk.Dining? {
        walk?.dining.first { $0.id == cafePreviewID }
    }
    var lightingOptions: [MirTimeOfDay] {
        usesParkExperience ? [.sunset, .night] : MirTimeOfDay.allCases
    }
    func lightingTitle(_ phase: MirTimeOfDay) -> String {
        usesParkExperience && phase == .sunset ? "Вечер" : phase.title
    }
    func lightingID(_ phase: MirTimeOfDay) -> String {
        usesParkExperience && phase == .sunset ? "evening" : phase.rawValue
    }
    @ObservationIgnored lazy var atmosphere = MirAtmosphereAudio(preview: arguments.contains("-qa-atmosphere"))
    var cloudCeiling: CGFloat = 0
    var cityViewpoint: CityViewpoint? {
        didSet {
            if cityViewpoint != oldValue {
                streetCameraScale = 1
                streetCameraYaw = 0
                if cityViewpoint != nil { clearMapNavigation() }
            }
        }
    }
    var streetCameraScale: Float = 1
    var streetCameraYaw: Float = 0
    private static let lightingPreference = "mir.lighting.phase"
    var timeOfDay: MirTimeOfDay = .day {
        didSet {
            if usesParkExperience, oldValue != timeOfDay {
                UserDefaults.standard.set(lightingID(timeOfDay), forKey: Self.lightingPreference)
            }
        }
    }
    var nightLighting: NightSceneLighting?
    var centerLayers: CenterSceneLayers?
    var mirQuarterLayers: MirQuarterLayers?
    var gateLayer: Entity?
    var landscapeLayer: Entity?
    var streetLayers: StreetSceneLayers?
    var parkLayers: ParkSceneLayers?
    var pondAssets: MirPondAssets?
    var horizonLayer: MirHorizonLayer?
    var sceneError: String?
    var selectedID: String?
    var mapFootprint: MapFootprint?
    var mapTarget: SIMD3<Float>?
    var mapDistance: Float?
    var listCardPreviewID: String?
    private(set) var mapFocusID: String?
    var focusedMapPlace: Place? { catalogue?.places.first { $0.id == mapFocusID } }

    func selectMapPlace(_ id: String) {
        selectedID = id
        guard MapInteraction.focusesPlaces, !isGuidedMap else { return }
        clearMapNavigation()
        cityViewpoint = nil
        mapFocusID = id
        if !MapInteraction.allowsFreePan { distance = 650 }
    }

    func panMap(to target: SIMD3<Float>, distance: Float) {
        mapFocusID = nil
        mapTarget = target
        mapDistance = distance
    }

    func clearMapNavigation() {
        mapTarget = nil
        mapDistance = nil
        mapFocusID = nil
    }

    func resetMapOverview() {
        cityViewpoint = nil
        azimuth = 0
        if MapInteraction.focusesPlaces {
            clearMapNavigation()
            selectedID = nil
            distance = 650
        }
    }
    var categories = Set(PlaceCategory.mirCategories)
    var azimuth: Float = 0
    var distance: Float = 550
    var projected: [String: CGPoint] = [:]
    var castleProjection: CGRect?
    #if DEBUG
    var overviewMeasurement = ""
    var parkMotionMeasurement = ""
    #endif
    var panel: Panel?
    var attempts = 0
    var loading = false
    let arguments: [String]
    var reviewsMirSquare: Bool {
        #if DEBUG && targetEnvironment(simulator)
        arguments.contains("-qa-mir-square")
        #else
        false
        #endif
    }
    private(set) var reviewGalleryProgress: Float?
    @ObservationIgnored private var galleryReviewTask: Task<Void, Never>?

    func reviewGalleryApproach() {
        guard reviewsMirSquare else { return }
        cancelGalleryReviewApproach()
        cityViewpoint = .mirumApproach
        reviewGalleryProgress = 0
        galleryReviewTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            let start = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let progress = min(1, Float((ProcessInfo.processInfo.systemUptime - start) / 4))
                reviewGalleryProgress = progress
                guard progress < 1 else { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func cancelGalleryReviewApproach() {
        galleryReviewTask?.cancel()
        galleryReviewTask = nil
        reviewGalleryProgress = nil
    }
    private let logger = Logger(subsystem: "by.dima.vieza", category: "Content")
    enum Panel: String, Identifiable { case places, layers, sources, camera; var id: String { rawValue } }
    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.arguments = arguments
        if usesParkExperience {
            let saved = UserDefaults.standard.string(forKey: Self.lightingPreference)
            timeOfDay = saved == "night" ? .night : .sunset
            if saved == "day" || saved == "sunset" {
                UserDefaults.standard.set("evening", forKey: Self.lightingPreference)
            }
            distance = 650
        }
        if sceneSource != .prototype, let flag = arguments.firstIndex(of: "-city-view"),
           arguments.indices.contains(flag + 1) {
            let viewpoint = CityViewpoint(rawValue: arguments[flag + 1])
            if (viewpoint != .horizonOutlook || usesHorizonExperience),
               sceneSource.supportsCityViews || viewpoint?.isCastleCloseUp == true {
                cityViewpoint = viewpoint
            }
        }
    }
    var visible: [Place] {
        guard let catalogue else { return [] }
        if walkStepIndex != nil { return [] }
        if let cafePreviewID { return catalogue.pois.filter { $0.id == cafePreviewID } }
        return catalogue.visible(categories: categories)
    }
    var selected: Place? { catalogue?.places.first { $0.id == selectedID } }
    func setCategory(_ category: PlaceCategory, enabled: Bool) {
        if enabled { categories.insert(category) } else { categories.remove(category) }
        if let place = selected, let category = place.category, !categories.contains(category) {
            selectedID = nil
            if mapFocusID == place.id { clearMapNavigation() }
        }
    }
    func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        attempts += 1
        packageError = nil
        do {
            let broken = arguments.contains("-qa-package-error") || (arguments.contains("-qa-package-once") && attempts == 1)
            let fault = ["json", "schema", "duplicate", "source"].first { arguments.contains("-qa-package-" + $0) }
            let package = try await PackageReader.load(candidates: arguments.contains("-qa-candidates"), broken: broken,
                                                       fault: fault, pilot: usesPilotCatalogue, center: usesCenterExperience)
            try Task.checkCancellation()
            catalogue = package
            if usesWalk {
                do {
                    walk = try PackageReader.walk(in: package, on: Fact.minskDay(Date()))
                } catch {
                    walk = nil
                    logger.error("Walk unavailable: \(error.localizedDescription, privacy: .public)")
                }
            }
            logger.info("catalogue-ready revision=\(package.revision)")
        } catch is CancellationError { return }
        catch { packageError = error.localizedDescription; return }
        openScene()
        await sceneTask?.value
    }

    func openScene() {
        guard sceneTask == nil, scene == nil else { return }
        sceneGeneration += 1
        sceneClosed = false
        sceneError = nil
        metrics?.record("scene_open_requested")
        if profiling {
            SceneProfile.opened(sceneSource)
            SceneProfile.thermal(ProcessInfo.processInfo.thermalState)
        }
        if arguments.contains("-qa-model-error") { sceneError = "QA_MODEL"; return }
        let generation = sceneGeneration
        sceneTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.sceneGeneration == generation { self.sceneTask = nil }
            }
            do {
                let badHash = self.arguments.contains("-qa-scene-hash")
                let asset: SceneAsset
                if let name = self.usesParkExperience ? "Mir-park-base" : self.sceneSource.usdzResourceName {
                    let url = try await PackageReader.blenderURL(name: name, forceBadHash: badHash)
                    try Task.checkCancellation()
                    asset = .blender(try await Entity(contentsOf: url))
                } else {
                    asset = .prototype(try await PackageReader.scene(forceBadHash: badHash))
                }
                let night = self.sceneSource == .artCity ? try await NightSceneLighting.load() : nil
                let center = self.usesCenterExperience ? try await CenterSceneLayers.load() : nil
                let mirQuarter = self.usesMirQuarter ? try await MirQuarterLayers.load() : nil
                let streets = self.usesStreetsExperience ? try await StreetSceneLayers.load() : nil
                let park = self.usesParkExperience ? try await ParkSceneLayers.load() : nil
                let pond = self.usesPondExperience ? try await MirPondAssets.load() : nil
                let horizon = self.usesHorizonExperience ? try await MirHorizonLayer.load() : nil
                let footprint = MapInteraction.allowsFreePan && self.usesParkExperience ? try MapFootprint.loadMir() : nil
                let gate: Entity?
                if MapInteraction.focusesPlaces && self.usesParkExperience {
                    let url = try await PackageReader.blenderURL(name: "Mir-gate-39", forceBadHash: false)
                    gate = try await Entity(contentsOf: url)
                } else {
                    gate = nil
                }
                #if VIEZA_SCENE_REFINEMENT
                let landscape: Entity?
                if self.usesParkExperience {
                    let url = try await PackageReader.blenderURL(name: "Mir-landscape-40", forceBadHash: false)
                    landscape = try await Entity(contentsOf: url)
                } else {
                    landscape = nil
                }
                #else
                let landscape: Entity? = nil
                #endif
                try Task.checkCancellation()
                self.nightLighting = night
                self.centerLayers = center
                self.mirQuarterLayers = mirQuarter
                self.streetLayers = streets
                self.parkLayers = park
                self.pondAssets = pond
                self.horizonLayer = horizon
                self.mapFootprint = footprint
                self.gateLayer = gate
                self.landscapeLayer = landscape
                self.scene = asset
                self.logger.info("scene-data-ready model=\(self.sceneSource.rawValue, privacy: .public)")
            } catch is CancellationError { return }
            catch {
                if !Task.isCancelled { self.sceneError = error.localizedDescription }
            }
        }
    }

    func closeScene(error: String? = nil) {
        cancelGalleryReviewApproach()
        metrics?.record("scene_close_requested", detail: error)
        if profiling { SceneProfile.closed(sceneSource) }
        sceneGeneration += 1
        sceneTask?.cancel()
        sceneTask = nil
        scene = nil
        nightLighting = nil
        centerLayers = nil
        mirQuarterLayers = nil
        streetLayers = nil
        parkLayers = nil
        mapFootprint = nil
        gateLayer = nil
        landscapeLayer = nil
        clearMapNavigation()
        pondAssets = nil
        horizonLayer = nil
        cloudCeiling = 0
        projected = [:]
        walkProjection = []
        castleProjection = nil
        sceneError = error
        sceneClosed = error == nil
    }
    func updateSceneMount(_ mounted: Bool, generation: Int) {
        if mounted {
            guard generation == sceneGeneration else { return }
            mountedGeneration = generation
            metrics?.record("scene_mounted")
        } else if mountedGeneration == generation {
            mountedGeneration = nil
            metrics?.record("scene_unmounted")
        }
    }

}
