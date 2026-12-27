import simd
import FelicityContracts

enum LeisureCollection: String, CaseIterable, Sendable {
    case fieldSports, concertHalls, holidayCoast, cityIcons, worldStories, peaceGardens, climateAction, scienceHistory, publicLife, youthLibraries

    var group: BuildingGroup {
        switch self {
        case .youthLibraries: .education
        case .fieldSports, .concertHalls, .holidayCoast: .leisureGroup
        case .cityIcons, .worldStories, .peaceGardens, .climateAction, .scienceHistory, .publicLife: .landmarksGroup
        }
    }
    var models: [BuildingAsset] {
        LeisureSite.allCases.filter { $0.collection == self }.map { BuildingAsset($0) }
    }
}

/// A permanent catalogue identity on the parcel. The underlying use still
/// drives staffing, admissions, service coverage and hotel room production.
enum LeisureSite: String, CaseIterable, Codable, Sendable {
    case footballGround, tennisClub, basketballCourt, sportsComplex
    case harbourArena, pearlDome
    case thermalBaths, islandResort, waterfrontPavilion, yachtClub
    case skyBeacon, commonwealthSquare, silkRoadCourt
    case resistanceMemorial, holocaustMemorial, labourMemorial, unGarden
    case climateForum, ozoneHall, apolloPlaza, farSideHall, genomeGallery, immunizationGarden
    case sanctuaryGarden, meetingBridge, remembranceQuay, berlinPassage, balanceCourt, choicePavilion

    case childrenLibrary, teenLibrary

    var label: String { "venue" + rawValue }
    var story: String { "story" + rawValue }
    var collection: LeisureCollection {
        switch self {
        case .childrenLibrary, .teenLibrary: .youthLibraries
        case .footballGround, .tennisClub, .basketballCourt, .sportsComplex: .fieldSports
        case .harbourArena, .pearlDome: .concertHalls
        case .thermalBaths, .islandResort, .waterfrontPavilion, .yachtClub: .holidayCoast
        case .skyBeacon, .commonwealthSquare: .cityIcons
        case .silkRoadCourt, .unGarden, .berlinPassage: .worldStories
        case .resistanceMemorial, .holocaustMemorial, .labourMemorial, .remembranceQuay: .peaceGardens
        case .climateForum, .ozoneHall: .climateAction
        case .apolloPlaza, .farSideHall, .genomeGallery, .immunizationGarden: .scienceHistory
        case .sanctuaryGarden, .meetingBridge, .balanceCourt, .choicePavilion: .publicLife
        }
    }
    var unique: Bool { collection.group == .landmarksGroup }
    var waterfront: Bool { self == .waterfrontPavilion || self == .yachtClub }

    struct Plan {
        let use: Use
        let size: V2
        let floors, jobs: Int
        let build, upkeep: Int64
        init(_ use: Use, _ size: V2, floors: Int, jobs: Int, build: Int64, upkeep: Int64) {
            self.use=use; self.size=size; self.floors=floors; self.jobs=jobs
            self.build=build; self.upkeep=upkeep
        }
    }
    var plan: Plan {
        switch self {
        case .childrenLibrary: .init(.publicLibrary,[32,28],floors:2,jobs:17,build:2_680_000,upkeep:14_800)
        case .teenLibrary: .init(.publicLibrary,[44,34],floors:3,jobs:29,build:4_360_000,upkeep:23_600)
        case .footballGround: .init(.stadium,[116,82],floors:2,jobs:35,build:4_650_000,upkeep:28_000)
        case .tennisClub: .init(.stadium,[42,38],floors:1,jobs:12,build:1_440_000,upkeep:9_400)
        case .basketballCourt: .init(.stadium,[36,24],floors:1,jobs:6,build:860_000,upkeep:5_200)
        case .sportsComplex: .init(.stadium,[136,98],floors:3,jobs:106,build:12_860_000,upkeep:78_000)
        case .harbourArena: .init(.stadium,[128,112],floors:4,jobs:126,build:15_800_000,upkeep:96_000)
        case .pearlDome: .init(.stadium,[234,202],floors:6,jobs:238,build:32_500_000,upkeep:188_000)
        case .thermalBaths: .init(.leisure,[48,38],floors:2,jobs:36,build:3_340_000,upkeep:16_200)
        case .islandResort: .init(.hotel,[104,76],floors:8,jobs:142,build:10_350_000,upkeep:52_000)
        case .waterfrontPavilion: .init(.operaHouse,[68,38],floors:3,jobs:85,build:8_400_000,upkeep:54_000)
        case .yachtClub: .init(.leisure,[58,42],floors:3,jobs:45,build:4_780_000,upkeep:22_000)
        case .skyBeacon: .init(.scienceCentre,[62,54],floors:24,jobs:112,build:21_600_000,upkeep:92_000)
        case .sanctuaryGarden: .init(.artMuseum,[64,50],floors:2,jobs:29,build:5_840_000,upkeep:28_400)
        case .remembranceQuay: .init(.artMuseum,[68,54],floors:1,jobs:27,build:5_300_000,upkeep:25_600)
        case .berlinPassage: .init(.artMuseum,[66,48],floors:1,jobs:26,build:4_990_000,upkeep:24_300)
        case .balanceCourt: .init(.artMuseum,[60,46],floors:2,jobs:21,build:4_790_000,upkeep:24_600)
        case .choicePavilion: .init(.artMuseum,[56,46],floors:1,jobs:18,build:3_930_000,upkeep:20_500)
        case .meetingBridge: .init(.artMuseum,[72,52],floors:1,jobs:16,build:4_360_000,upkeep:21_300)
        case .commonwealthSquare: .init(.artMuseum,[88,68],floors:1,jobs:28,build:7_400_000,upkeep:34_000)
        case .silkRoadCourt: .init(.artMuseum,[72,56],floors:2,jobs:38,build:6_820_000,upkeep:33_000)
        case .resistanceMemorial: .init(.artMuseum,[62,54],floors:2,jobs:34,build:5_600_000,upkeep:29_000)
        case .holocaustMemorial: .init(.artMuseum,[54,50],floors:1,jobs:26,build:4_900_000,upkeep:23_000)
        case .labourMemorial: .init(.artMuseum,[54,48],floors:1,jobs:16,build:3_750_000,upkeep:19_600)
        case .ozoneHall: .init(.scienceCentre,[64,52],floors:2,jobs:53,build:7_450_000,upkeep:37_500)
        case .unGarden: .init(.artMuseum,[64,56],floors:1,jobs:28,build:5_100_000,upkeep:25_000)
        case .climateForum: .init(.artMuseum,[74,58],floors:3,jobs:59,build:8_650_000,upkeep:42_000)
        case .apolloPlaza: .init(.scienceCentre,[64,54],floors:1,jobs:33,build:6_400_000,upkeep:31_000)
        case .genomeGallery: .init(.scienceCentre,[66,52],floors:3,jobs:62,build:8_150_000,upkeep:43_100)
        case .immunizationGarden: .init(.scienceCentre,[68,58],floors:2,jobs:35,build:5_240_000,upkeep:28_000)
        case .farSideHall: .init(.scienceCentre,[70,58],floors:3,jobs:74,build:8_850_000,upkeep:46_000)
        }
    }
}

extension Town {
    // Count the live parcels, including construction sites and ruins. There
    // is no independent counter to desynchronise on demolition or undo.
    func validateLeisureSites() throws {
        var seen = Set<LeisureSite>()
        for lot in lots {
            guard let site = lot.leisureSite else { continue }
            guard lot.kind == site.plan.use, lot.edition == .regional,
                  lot.wing == nil, lot.license == nil, lot.yard == nil,
                  lot.customization?.exterior == nil, lot.customization?.shell == nil,
                  !site.unique || seen.insert(site).inserted else { throw Violation("badFile") }
        }
    }
}

extension Plot {
    /// The street is on +z. Sample the view from the rear terrace, keeping
    /// the plot itself on dry land even for tidal and riverfront projects.
    func facesWater(_ land: Land) -> Bool {
        for step in 1...12 {
            let row = center - z * (half.y + 8 * Float(step))
            for lane in -2...2 {
                let p = row + x * (Float(lane) * half.x * 0.46)
                if land.territory.allows(p), land.depth(p) >= 0.35 { return true }
            }
        }
        return false
    }
}

extension BuildingAsset {
    var leisureView: (yaw: Float, pitch: Float)? {
        switch leisureSite {
        case .skyBeacon: return (-0.24,0.23)
        case .remembranceQuay: return (-0.20,0.51)
        case .balanceCourt: return (-0.33,0.45)
        case .choicePavilion: return (-0.12,0.72)
        case .berlinPassage: return (-0.32,0.42)
        case .meetingBridge: return (-0.31,0.55)
        case .thermalBaths, .islandResort, .yachtClub: return (-2.55,0.58)
        case .commonwealthSquare: return (-0.23,0.36)
        case .resistanceMemorial: return (-0.18,0.285)
        case .harbourArena: return (-0.59,0.43)
        case .pearlDome: return (-0.53,0.47)
        case .footballGround, .tennisClub, .sportsComplex, .basketballCourt: return (-0.48,0.78)
        case nil:
            if schoolSite != nil {return (-0.46,0.605)}
            if use == .stadium || use == .park {return (-0.53,0.7)}
            if use == .artMuseum {return (-0.62,0.43)}
            return nil
        default: return (-0.61,0.54)
        }
    }
}

extension Exterior {
    mutating func leisureModel(_ site: LeisureSite) {
        switch site {
        case .childrenLibrary: childrenLibrary()
        case .teenLibrary: teenLibrary()
        case .footballGround: footballGround()
        case .tennisClub: tennisClub()
        case .basketballCourt: basketballCourt()
        case .sportsComplex: sportsComplex()
        case .harbourArena: harbourArena()
        case .pearlDome: pearlDome()
        case .thermalBaths: thermalBaths()
        case .islandResort: islandResort()
        case .waterfrontPavilion: waterfrontPavilion()
        case .yachtClub: yachtClub()
        case .skyBeacon: skyBeacon()
        case .sanctuaryGarden: sanctuaryGarden()
        case .meetingBridge: meetingBridge()
        case .remembranceQuay: remembranceQuay()
        case .berlinPassage: berlinPassage()
        case .balanceCourt: balanceCourt()
        case .choicePavilion: choicePavilion()
        case .commonwealthSquare: commonwealthSquare()
        case .silkRoadCourt: silkRoadCourt()
        case .resistanceMemorial: antiFascistHall()
        case .holocaustMemorial: holocaustMemorial()
        case .unGarden: unGarden()
        case .labourMemorial: labourMemorial()
        case .ozoneHall: ozoneHall()
        case .climateForum: climateForum()
        case .apolloPlaza: apolloPlaza()
        case .farSideHall: farSideHall()
        case .genomeGallery: genomeGallery()
        case .immunizationGarden: immunizationGarden()
        }
    }
}

extension Lot {
    var isConcertArena: Bool {
        kind == .stadium && wing == nil && (leisureSite == .harbourArena || leisureSite == .pearlDome)
    }
    var canHostMajorEvent: Bool {
        isConcertArena || ((kind == .stadium || kind == .artMuseum) && leisureSite == nil && wing == nil)
    }
}
