import Foundation

/// Portrait views for the Mir-city simulator preview.
enum CityViewpoint: String, Identifiable {
    case street, litStreet, house, yards, square, atlasSquare, squareClose, ragnedaFront, mainStreet, kirovaStreet, moskovskayaStreet
    case castle0, castle90, castle180, castle270, southeastTower, pondCastle, courtyard, courtWell, gatePassage, castlePark, castleMoat
    case parkGate, parkShore, parkGrove, parkWestAerial, parkNorthAerial, parkGarden, parkSoutheastAerial
    case horizonOutlook
    case squareNorth, squareEast, squareSouth, squareWest, squareMarket, squareYards, mirumGallery, mirumApproach, mirumThreshold

    static let streets: [Self] = [.street, .house, .yards]
    static let castleViews: [Self] = [.castle0, .castle90, .castle180, .castle270]
    static let parkAerialViews: [Self] = [.parkWestAerial, .parkNorthAerial, .parkGarden, .parkSoutheastAerial]
    static let squareReviewViews: [Self] = [.squareNorth, .squareEast, .squareSouth, .squareWest,
                                           .squareMarket, .squareYards, .mirumGallery, .mirumApproach, .mirumThreshold]
    // Centre of the outer footprint. The castle POI is anchored farther west.
    static let castleCenter = SIMD3<Float>(13, 10, -12)

    var id: String { rawValue }
    var title: String {
        switch self {
        case .street: "Красноармейская и замок"
        case .litStreet: "Красноармейская у моста"
        case .house: "Дом у поворота"
        case .yards: "Дворы и рельеф"
        case .square, .atlasSquare: "Площадь 17 Сентября"
        case .squareClose: "Площадь вблизи"
        case .squareNorth: "Площадь с севера"
        case .squareEast: "Площадь с востока"
        case .squareSouth: "Площадь с юга"
        case .squareWest: "Площадь с запада"
        case .squareMarket: "Восточный фронт площади"
        case .squareYards: "Дворы за площадью"
        case .mirumGallery: "Галерея «Мирума»"
        case .mirumApproach: "От улицы к «Мируму»"
        case .mirumThreshold: "У ступеней «Мирума»"
        case .ragnedaFront: "У кафе «Рагнеда»"
        case .mainStreet: "Красноармейская у площади"
        case .kirovaStreet: "Улица Кирова"
        case .moskovskayaStreet: "Московская улица"
        case .courtyard: "Внутренний двор замка"
        case .courtWell: "Колодец во дворе"
        case .gatePassage: "Проезд замковых ворот"
        case .castlePark: "Западный подход к замку"
        case .castleMoat: "Деревья и кусты у рва"
        case .parkGate: "Подход к въездной башне"
        case .parkShore: "На берегу пруда"
        case .parkGrove: "Восточный парк"
        case .parkWestAerial: "Западный подход сверху"
        case .parkNorthAerial: "Северный парк сверху"
        case .parkGarden: "Регулярный сад"
        case .parkSoutheastAerial: "Пруд и парк сверху"
        case .horizonOutlook: "Поля за Миром"
        case .castle0: "Замок · 0°"
        case .castle90: "Замок · 90°"
        case .castle180: "Замок · 180°"
        case .castle270: "Замок · 270°"
        case .southeastTower: "Юго-восточная башня"
        case .pondCastle: "Замок со стороны пруда"
        }
    }

    var isCastleCloseUp: Bool {
        [.pondCastle, .southeastTower, .courtyard, .courtWell, .gatePassage, .castlePark, .castleMoat,
         .parkGate, .parkShore, .parkGrove].contains(self)
            || Self.castleViews.contains(self) || Self.parkAerialViews.contains(self)
    }
    var allowsStreetGestures: Bool {
        switch self {
        case .street, .litStreet, .squareClose, .ragnedaFront, .mainStreet, .kirovaStreet, .moskovskayaStreet, .mirumGallery: true
        default: false
        }
    }

    var camera: (eye: SIMD3<Float>, target: SIMD3<Float>, horizontalFOV: Float) {
        switch self {
        case .street:
            Self.blenderCamera(eye: [-228, 1.76, -24], target: [-188.2696, 2.1481, -28.6198], lens: 28)
        case .litStreet:
            ([-283, 4.2, -71], [-230, 1.1, -40], 54)
        case .house:
            Self.blenderCamera(eye: [-213, 1.82, -52], target: [-241.8743, 2.5779, -24.3288], lens: 60)
        case .yards:
            Self.blenderCamera(eye: [-272, 61, 57], target: [-236, 43.9068, 45], lens: 35)
        case .square:
            ([-615, 135, -130], [-455, 2, -285], 57)
        case .atlasSquare:
            ([-548, 142, -192], [-455, 2, -285], 52)
        case .squareClose:
            ([-490, 23, -227], [-420, 6, -287], 66)
        case .squareNorth:
            ([-455, 99, -475], [-455, 2, -285], 60)
        case .squareEast:
            ([-265, 99, -285], [-455, 2, -285], 60)
        case .squareSouth:
            ([-455, 99, -95], [-455, 2, -285], 60)
        case .squareWest:
            ([-645, 99, -285], [-455, 2, -285], 60)
        case .squareMarket:
            ([-460, 49, -268], [-406, 1, -286], 54)
        case .squareYards:
            ([-347, 49, -280], [-403, 1, -287], 56)
        case .mirumGallery:
            ([-219.34664, 3.645, -6.08158], [-206.03953, 2.075, -3.76784], 55)
        case .mirumApproach:
            ([-222.68255, 2.295, -12.05834], [-205.59325, 1.685, -3.44639], 58)
        case .mirumThreshold:
            ([-210.37356, 2.195, -10.15543], [-205.40662, 1.195, -3.31196], 49)
        case .ragnedaFront:
            ([-505.949, 2.40, -249.980], [-516.993, 2.02, -267.293], 59)
        case .mainStreet:
            ([-420, 6, -194], [-354, 1, -145], 61)
        case .kirovaStreet:
            ([-685, 8, -235], [-656, 1.6, -293], 64)
        case .moskovskayaStreet:
            ([-359, 4.3, -248], [-329, 1.9, -302], 64)
        case .courtyard:
            ([19, 9, -13], [-5.5, 3.2, -7], 76)
        case .courtWell:
            ([7.51, 2.65, 3.53], [-1.79, 2.35, -3.10], 49)
        case .gatePassage:
            ([-26.1, 1.74, -21.95], [-14.7, 1.84, -18.1], 77)
        case .castlePark:
            ([-111, 8, 10], [-60, 2, -26], 62)
        case .castleMoat:
            ([-84, 4, -62], [-65, 2, -51], 64)
        case .parkGate:
            ([-80, 2.1, -4], [-24, 4, -21], 67)
        case .parkShore:
            ([-32, 4.6, 96], [14, 4, 38], 62)
        case .parkGrove:
            ([87, 2.4, -60], [57, 2.8, -69], 63)
        case .parkWestAerial:
            ([-94, 35, -42], [-40, 0, -16], 68)
        case .parkNorthAerial:
            ([-118, 48, -177], [-92, 0, -112], 67)
        case .parkGarden:
            ([4, 69, -164], [82, 1, -186], 78)
        case .parkSoutheastAerial:
            ([207, 54, 119], [134, 2, 7], 71)
        case .horizonOutlook:
            ([181, 39, 17], [506, 4, -34], 73)
        case .castle0: Self.castleCamera(azimuth: 0)
        case .castle90: Self.castleCamera(azimuth: 90)
        case .castle180: Self.castleCamera(azimuth: 180)
        case .castle270: Self.castleCamera(azimuth: 270)
        case .southeastTower:
            ([54, 29, 85], [27, 14, 20], 40)
        case .pondCastle:
            ([55, 14, 150], [12, 10, 10], 48)
        }
    }

    // Blender east/north/up becomes RealityKit east/up/south.
    private static func blenderCamera(eye: SIMD3<Float>, target: SIMD3<Float>, lens: Float)
        -> (SIMD3<Float>, SIMD3<Float>, Float) {
        (eye, target, 2 * atan(18 / lens) * 180 / .pi)
    }

    private static func castleCamera(azimuth: Float) -> (SIMD3<Float>, SIMD3<Float>, Float) {
        let angle = azimuth * .pi / 180
        let offset = SIMD3<Float>(119 * sin(angle), 126, 119 * cos(angle))
        return (castleCenter + offset, castleCenter, 48)
    }
}
