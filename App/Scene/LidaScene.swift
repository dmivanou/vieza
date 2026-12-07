#if VIEZA_LIDA
import Foundation
import RealityKit
import simd
#if VIEZA_LIDA_NIGHT
import ImageIO
#endif

enum LidaLandmark: String, CaseIterable, Identifiable {
    case castle, gediminas, church

    var id: String { rawValue }

    var title: String {
        switch self {
        case .castle: "Лидский замок"
        case .gediminas: "Памятник Гедимину"
        case .church: "Крестовоздвиженский костёл"
        }
    }

    var subtitle: String {
        switch self {
        case .castle: "Крепость и внутренний двор"
        case .gediminas: "Конный памятник в сквере"
        case .church: "Костёл и западный притвор"
        }
    }

    var symbol: String {
        switch self {
        case .castle: "building.columns"
        case .gediminas: "figure.equestrian.sports"
        case .church: "building"
        }
    }

    var markerAnchor: String {
        switch self {
        case .castle: "CastleCourt"
        case .gediminas: "GediminasLabel"
        case .church: "ChurchLabel"
        }
    }

    func focus(at marker: SIMD3<Float>) -> NesvizhOrbit {
        switch self {
        case .castle:
            NesvizhOrbit(target: marker + [0, 8, 0], distance: 164, azimuth: -0.82, pitch: 0.47)
        case .gediminas:
            NesvizhOrbit(target: marker - [0, 3.3, 0], distance: 23, azimuth: .pi - 0.06, pitch: 0.19)
        case .church:
            NesvizhOrbit(target: marker + [15, 3.2, 0], distance: 74, azimuth: -1.04, pitch: 0.23)
        }
    }
}

@MainActor
struct LidaScene {
    private struct Coordinates: Decodable {
        struct Anchor: Decodable {
            let xyz: SIMD3<Float>
        }

        struct Overview: Decodable {
            let eye: SIMD3<Float>
            let target: SIMD3<Float>
            let horizontalFOVDegrees: Float
        }

        let anchors: [String: Anchor]
        let overview: Overview?
        let castleBounds: LidaCastleBounds
        #if VIEZA_LIDA_LIGHT
        let shore: Overview
        #endif
    }

    static let fallbackOverview = NesvizhOrbit(target: [20, 0, 35], distance: 2_009.916,
        azimuth: 0, pitch: 55 * .pi / 180, horizontalFOV: 26.126)
    #if VIEZA_LIDA_NIGHT
    static let easternShore = NesvizhOrbit(eye: [140, 4.5, 86], target: [1, 7, 5], horizontalFOV: 49.55028)
    #endif

    let model: Entity
    let overview: NesvizhOrbit
    let markers: [LidaLandmark: SIMD3<Float>]
    let footprint: MapFootprint
    let castleBounds: LidaCastleBounds
    #if VIEZA_LIDA_LIGHT
    var shore: NesvizhOrbit?
    var lighting: LidaLightManifest?
    #endif
    #if VIEZA_LIDA_NIGHT
    var lightOverlay: Entity?
    #endif
    #if VIEZA_LIDA_WEST
    var westApproach: LidaWestApproach?
    #endif
    #if VIEZA_LIDA_QUARTER
    var quarter: LidaQuarter?
    #endif
    #if VIEZA_LIDA_CONNECTIONS
    var connections: LidaConnections?
    var grillEntranceWash: Entity?
    #endif
    #if VIEZA_LIDA_COURTYARD
    var courtyard: LidaCourtyard?
    #endif
    #if VIEZA_LIDA_CASTLE_REVISION
    var castleRevision: LidaCastleRevision?
    #endif
    #if VIEZA_LIDA_COURTYARD_FINISH
    var courtyardFinish: LidaCourtyardFinish?
    #endif
    #if VIEZA_LIDA_CASTLE_STREET
    var castleStreet: LidaCastleStreet?
    #endif
    #if VIEZA_LIDA_CHURCH_SQUARE
    var churchSquare: LidaChurchSquare?
    #endif
    #if VIEZA_LIDA_SHORE_REVISION
    var eastWallReflection: LakeRenderer.MasonryWashData?
    #endif

    static func load() async throws -> Self {
        let bytes = try PackageReader.checkedSceneBytes(name: "LidaAtlas.coordinates", extension: "json")
        let contract = try JSONDecoder().decode(Coordinates.self, from: bytes)
        let url = try await PackageReader.blenderURL(name: "LidaAtlas", forceBadHash: false)
        let model = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        var positions: [String: SIMD3<Float>] = [:]
        for (name, anchor) in contract.anchors {
            guard let entity = model.findEntity(named: name) else { throw ContentFailure(code: "LIDA_ANCHOR") }
            let point = entity.position(relativeTo: model)
            guard simd_distance(point, anchor.xyz) < 0.01 else { throw ContentFailure(code: "LIDA_ANCHOR") }
            positions[name] = point
        }
        var markers: [LidaLandmark: SIMD3<Float>] = [:]
        for landmark in LidaLandmark.allCases {
            guard let point = positions[landmark.markerAnchor] else { throw ContentFailure(code: "LIDA_ANCHOR") }
            markers[landmark] = point
        }
        prepare(model)
        guard let geometry = model.findEntity(named: "Geometry") else { throw ContentFailure(code: "LIDA_GEOMETRY") }
        let bounds = geometry.visualBounds(relativeTo: model)
        let lo = bounds.min
        let hi = bounds.max
        guard lo.x.isFinite, lo.z.isFinite, hi.x - lo.x > 2, hi.z - lo.z > 2 else {
            throw ContentFailure(code: "LIDA_BOUNDS")
        }
        let footprint = MapFootprint(ring: [
            [lo.x, lo.z], [hi.x, lo.z], [hi.x, hi.z], [lo.x, hi.z]
        ])
        let overview = contract.overview.map { NesvizhOrbit(eye: $0.eye, target: $0.target, horizontalFOV: $0.horizontalFOVDegrees) }
            ?? fallbackOverview
        var scene = Self(model: model, overview: overview, markers: markers, footprint: footprint, castleBounds: contract.castleBounds)
        #if VIEZA_LIDA_LIGHT
        scene.shore = NesvizhOrbit(eye: contract.shore.eye, target: contract.shore.target,
                                  horizontalFOV: contract.shore.horizontalFOVDegrees)
        scene.lighting = try LidaLightManifest.load()
        #endif
        #if VIEZA_LIDA_NIGHT
        let overlayURL = try await PackageReader.blenderURL(name: "Lida-10-overlay", forceBadHash: false)
        let overlay = try await Entity(contentsOf: overlayURL)
        try Task.checkCancellation()
        prepareLightOverlay(overlay)
        try await applyLightMask(to: overlay, mesh: "MasonryWash", atlas: "Lida-10-masonry-atlas", emission: 0.78)
        try await applyLightMask(to: overlay, mesh: "PavingPools", atlas: "Lida-10-paving-atlas", emission: 1)
        #if VIEZA_LIDA_WEST
        let westURL = try await PackageReader.blenderURL(name: "Lida-11-west", forceBadHash: false)
        let west = try await Entity(contentsOf: westURL)
        try Task.checkCancellation()
        prepareLightOverlay(west)
        let nightLayers = Entity()
        nightLayers.addChild(overlay)
        nightLayers.addChild(west)
        nightLayers.isEnabled = false
        scene.lightOverlay = nightLayers
        scene.westApproach = try LidaWestApproach.load()
        #else
        overlay.isEnabled = false
        scene.lightOverlay = overlay
        #endif
        #endif
        #if VIEZA_LIDA_QUARTER
        do {
            let (quarter, replaced) = try await LidaQuarter.load(replacing: geometry)
            prepare(quarter.model)
            model.addChild(quarter.model)
            for entity in replaced { entity.isEnabled = false }
            scene.quarter = quarter
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The base atlas remains usable if the optional local detail cannot be applied.
            NSLog("Vieža: Lida quarter unavailable: %@", String(describing: error))
        }
        #endif
        #if VIEZA_LIDA_CONNECTIONS
        do {
            let connections = try await LidaConnections.load()
            prepare(connections.model)
            model.addChild(connections.model)
            scene.connections = connections
            do {
                let wash = try LidaEntranceWash.load()
                model.addChild(wash)
                scene.grillEntranceWash = wash
            } catch {
                NSLog("Vieža: Lida entrance surface wash unavailable: %@", String(describing: error))
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            NSLog("Vieža: Lida connections unavailable: %@", String(describing: error))
        }
        #endif
        #if VIEZA_LIDA_COURTYARD
        do {
            let arguments = ProcessInfo.processInfo.arguments
            let courtBaseline = arguments.contains("--lida-courtyard-baseline")
            #if VIEZA_LIDA_COURTYARD_FINISH
            let showPreviousCourt = courtBaseline && !arguments.contains("--lida-castle-baseline")
                && !arguments.contains("--lida-materials-baseline")
            #elseif VIEZA_LIDA_CASTLE_REVISION
            let showPreviousCourt = courtBaseline && !arguments.contains("--lida-castle-baseline")
            #else
            let showPreviousCourt = courtBaseline
            #endif
            let courtyard = try await LidaCourtyard.load(
                baseline: showPreviousCourt,
                includePhoto: arguments.contains("--lida-courtyard-photo-camera"))
            if let layer = courtyard.layer {
                prepare(layer)
                model.addChild(layer)
            }
            scene.courtyard = courtyard
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            NSLog("Vieža: Lida courtyard unavailable: %@", String(describing: error))
        }
        #endif
        #if VIEZA_LIDA_CASTLE_REVISION
        do {
            let arguments = ProcessInfo.processInfo.arguments
            let previousBaseline = arguments.contains("--lida-castle-baseline") || arguments.contains("--lida-courtyard-baseline")
            #if VIEZA_LIDA_COURTYARD_FINISH
            let baseline = previousBaseline && !arguments.contains("--lida-materials-baseline")
            #else
            let baseline = previousBaseline
            #endif
            let revision = try await LidaCastleRevision.load(geometry: geometry, courtyard: scene.courtyard?.layer,
                                                           baseline: baseline)
            if let layer = revision.layer {
                prepare(layer)
                model.addChild(layer)
                for mesh in revision.replaced { mesh.isEnabled = false }
            }
            scene.castleRevision = revision
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            NSLog("Vieža: Lida castle revision unavailable: %@", String(describing: error))
        }
        #endif
        #if VIEZA_LIDA_COURTYARD_FINISH
        if let gallery = scene.castleRevision?.layer,
           !ProcessInfo.processInfo.arguments.contains("--lida-materials-baseline") {
            do {
                let finish = try await LidaCourtyardFinish.load(geometry: geometry, courtyard: scene.courtyard?.layer,
                                                                gallery: gallery)
                prepare(finish.layer)
                model.addChild(finish.layer)
                finish.attachWash(to: model)
                for mesh in finish.replaced { mesh.isEnabled = false }
                scene.courtyardFinish = finish
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Vieža: Lida courtyard finish unavailable: %@", String(describing: error))
            }
        }
        #endif
        #if VIEZA_LIDA_CASTLE_STREET
        if let quarter = scene.quarter, !ProcessInfo.processInfo.arguments.contains("--lida-street-baseline") {
            do {
                let street = try await LidaCastleStreet.load(geometry: geometry, quarter: quarter.model)
                prepare(street.model)
                model.addChild(street.model)
                for mesh in street.replaced { mesh.isEnabled = false }
                scene.castleStreet = street
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Vieža: Lida Castle Street unavailable: %@", String(describing: error))
            }
        }
        #endif
        #if VIEZA_LIDA_CHURCH_SQUARE
        if !ProcessInfo.processInfo.arguments.contains("--lida-church-square-baseline"),
           let entrance = positions["ChurchEntrance"], let monument = positions["Gediminas"] {
            do {
                let churchSquare = try await LidaChurchSquare.load(
                    geometry: geometry, churchEntrance: entrance, monumentBase: monument)
                prepare(churchSquare.model)
                model.addChild(churchSquare.model)
                for mesh in churchSquare.replaced { mesh.isEnabled = false }
                scene.churchSquare = churchSquare
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Vieža: Lida church square unavailable: %@", String(describing: error))
            }
        }
        #endif
        #if VIEZA_LIDA_SHORE_REVISION
        if !ProcessInfo.processInfo.arguments.contains("--lida-shore-baseline") {
            do {
                let shore = try await LidaAtlasLayer.load(geometry: geometry, layout: "Lida-19-shore-layout")
                prepare(shore.model)
                model.addChild(shore.model)
                for mesh in shore.replaced { mesh.isEnabled = false }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Vieža: Lida shore revision unavailable: %@", String(describing: error))
            }
            do {
                let url = try await PackageReader.blenderURL(name: "Lida-19-east-wall", forceBadHash: false)
                let wall = try await Entity(contentsOf: url)
                let reflection = try LakeRenderer.MasonryWashData(
                    vertices: PackageReader.checkedSceneBytes(name: "Lida-19-east-wall-masonry", extension: "bin"),
                    atlas: PackageReader.checkedSceneBytes(name: "Lida-19-east-wall-atlas", extension: "dat"))
                prepareLightOverlay(wall)
                try await applyLightMask(to: wall, mesh: "EastWallWash", atlas: "Lida-19-east-wall-atlas",
                                         emission: 0.78)
                try Task.checkCancellation()
                scene.lightOverlay?.addChild(wall)
                scene.eastWallReflection = reflection
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Vieža: Lida east wall light unavailable: %@", String(describing: error))
            }
        }
        #endif
        #if VIEZA_LIDA_CITY_BLOCKS
        if !ProcessInfo.processInfo.arguments.contains("--lida-blocks-baseline") {
            do {
                let blocks = try await LidaAtlasLayer.load(
                    geometry: geometry, layout: "Lida-20-blocks-layout", quarter: scene.quarter?.model)
                prepare(blocks.model)
                model.addChild(blocks.model)
                for mesh in blocks.replaced { mesh.isEnabled = false }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                NSLog("Vieža: Lida city blocks unavailable: %@", String(describing: error))
            }
        }
        #endif
        return scene
    }

    #if VIEZA_LIDA_CITY_BLOCKS
    static func qaCourtyardCamera() throws -> NesvizhOrbit {
        let bytes = try PackageReader.checkedSceneBytes(name: "Lida-20-courtyard-camera", extension: "json")
        let camera = try JSONDecoder().decode(Coordinates.Overview.self, from: bytes)
        guard camera.eye.indices.allSatisfy({ camera.eye[$0].isFinite && camera.target[$0].isFinite }),
              simd_distance(camera.eye, camera.target) > 1,
              (10...110).contains(camera.horizontalFOVDegrees) else {
            throw ContentFailure(code: "LIDA_BLOCKS_CAMERA")
        }
        return NesvizhOrbit(eye: camera.eye, target: camera.target, horizontalFOV: camera.horizontalFOVDegrees)
    }
    #endif

    #if VIEZA_LIDA_NIGHT
    private static func prepareLightOverlay(_ entity: Entity) {
        entity.components.remove(CollisionComponent.self)
        entity.components.remove(InputTargetComponent.self)
        entity.components.remove(AccessibilityComponent.self)
        for child in entity.children { prepareLightOverlay(child) }
    }

    private static func applyLightMask(to overlay: Entity, mesh: String, atlas: String, emission: Float) async throws {
        guard let entity = overlay.findEntity(named: mesh), var model = entity.components[ModelComponent.self],
              let url = Bundle.main.url(forResource: atlas, withExtension: "dat"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let alpha = CGContext(data: nil, width: image.width, height: image.height,
                                    bitsPerComponent: 8, bytesPerRow: image.width, space: nil,
                                    bitmapInfo: .init(rawValue: CGImageAlphaInfo.alphaOnly.rawValue)), let pixels = alpha.data
        else { throw ContentFailure(code: "LIDA_LIGHT_MASK") }
        alpha.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = Data(bytes: pixels, count: alpha.bytesPerRow * alpha.height)
        guard let provider = CGDataProvider(data: bytes as CFData),
              let mask = CGImage(width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 8,
                                 bytesPerRow: alpha.bytesPerRow, space: CGColorSpaceCreateDeviceGray(),
                                 bitmapInfo: .init(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
                                 decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw ContentFailure(code: "LIDA_LIGHT_MASK") }
        let texture = try await TextureResource(image: mask, withName: "\(mesh)Opacity", options: .init(semantic: .raw))
        model.materials = try model.materials.map { material in
            guard var material = material as? PhysicallyBasedMaterial else { throw ContentFailure(code: "LIDA_LIGHT_MATERIAL") }
            material.blending = .transparent(opacity: .init(texture: .init(texture)))
            material.opacityThreshold = nil
            material.emissiveIntensity = emission
            material.writesDepth = false
            return material
        }
        entity.components.set(model)
    }
    #endif

    private static func prepare(_ entity: Entity) {
        // Keep the distant landscape material and its authored transparency.
        guard entity.name != "Horizon" else { return }
        entity.components.remove(PerspectiveCameraComponent.self)
        entity.components.remove(OrthographicCameraComponent.self)
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                guard var surface = material as? PhysicallyBasedMaterial else { return material }
                surface.faceCulling = .none
                return surface
            }
            entity.components.set(model)
        }
        for child in entity.children { prepare(child) }
    }
}
#endif
