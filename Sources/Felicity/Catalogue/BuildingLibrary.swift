import simd
import Foundation

enum BuildingGroup:String,Sendable,CaseIterable {
    case homes,shops,industry,business,health,emergency,education,utilityGroup,transportGroup,leisureGroup,cultureGroup,landmarksGroup,wasteGroup,community,justice,governance,monitoring
    var label:String {"shelf"+rawValue}
    var symbol:String {
        switch self {
        case .homes:return "house.fill"
        case .shops:return "storefront.fill"
        case .industry:return "shippingbox.fill"
        case .business:return "building.2.fill"
        case .health:return "cross.case.fill"
        case .emergency:return "light.beacon.max.fill"
        case .education:return "graduationcap.fill"
        case .utilityGroup:return "bolt.fill"
        case .transportGroup:return "tram.fill"
        case .cultureGroup:return "theatermasks.fill"
        case .landmarksGroup:return "sparkles.rectangle.stack.fill"
        case .leisureGroup:return "figure.run"
        case .wasteGroup:return "arrow.3.trianglepath"
        case .community:return "building.columns.fill"
        case .justice:return "shield.lefthalf.filled"
        case .governance:return "building.columns.fill"
        case .monitoring:return "antenna.radiowaves.left.and.right"
        }
    }
    var color:Int {
        switch self {
        case .homes:return 0x84C58D
        case .shops:return 0x6CA8EB
        case .industry:return 0xE5AB5A
        case .business:return 0x949CE9
        case .health:return 0x54C8B9
        case .emergency:return 0xF57C61
        case .education:return 0xE2BC69
        case .utilityGroup:return 0xEBC35C
        case .transportGroup:return 0x58B1F1
        case .cultureGroup:return 0xC794E5
        case .landmarksGroup:return 0xF0BB71
        case .leisureGroup:return 0x96C967
        case .wasteGroup:return 0x81CDB2
        case .community:return 0xEB996E
        case .justice:return 0x899DE2
        case .governance:return 0x5CC8B1
        case .monitoring:return 0x92BFD9
        }
    }
    var types:[Use] { Use.allCases.filter{$0.group==self} }
}
extension Use {
    var group:BuildingGroup {
        switch self {
        case .cottage,.rowhouse,.apartment,.mixed,.affordable,.tower,.eco:return .homes
        case .retail,.department,.hotel,.leisure,.organic:return .shops
        case .works,.warehouse:return .industry
        case .office,.corporate,.tech,.finance:return .business
        case .clinic,.hospital,.traumaBase,.cemetery,.crematorium:return .health
        case .police,.fire,.shelter,.fireBase,.forestWatch,.disasterResponse,.evacuationHub:return .emergency
        case .kindergarten,.school,.middleSchool,.seniorHigh,.university,.college:return .education
        case .waterworks,.power,.solar,.transformer,.telecom,.heating,.wind:return .utilityGroup
        case .station,.garage,.port,.airport,.taxiStand:return .transportGroup
        case .park,.stadium:return .leisureGroup
        case .artMuseum,.publicLibrary,.scienceCentre,.operaHouse:return .cultureGroup
        case .garbage,.treatment,.maintenance,.snowDepot,.servicePoint:return .wasteGroup
        case .post,.bank,.welfareCenter,.postHub:return .community
        case .policeHQ,.jail,.prison:return .justice
        case .courthouse,.civicHall,.legalAid,.cityHall,.financeBureau,.prosecutorGeneral,.prosecutorOffice:return .governance
        case .quakeStation,.offshoreBuoy,.weatherRadar,.observatory:return .monitoring
        }
    }
}

/// Stable variant codes, independent of locale and display order. Missing
/// values in pre-catalogue saves select the original procedural buildings.
enum BuildingEdition:String,CaseIterable,Codable,Sendable {
    case local,district,regional
    var index:Int {switch self {case .local:0;case .district:1;case .regional:2}}
    func choose<T>(_ a:T,_ b:T,_ c:T)->T {
        switch self {case .local:a;case .district:b;case .regional:c}
    }
}
/// Roles with identical portraits retain individual gameplay IDs and save keys.
/// Both the offline baker and the UI resolve them through this single list.
enum CataloguePortrait {
    static func key(_ id:String)->String {
        if id=="warehouse-district" {return "works-district"}
        guard let dash=id.lastIndex(of:"-") else{return id}
        let base:String
        switch id[..<dash] {
        case "servicePoint":base="snowDepot"
        case "district-financialCentre":base="finance"
        case "district-transitHeights":base="tower"
        case "evacuationHub":base="shelter"
        case "court-rowhouse":base="court-cottage"
        case "court-affordable":base="court-mixed"
        default:return id
        }
        return base+id[dash...]
    }
}

struct BuildingAsset:Equatable,Hashable,Identifiable,Sendable {
    let use:Use
    let edition:BuildingEdition
    let specialization:SpecialUse?
    let radio:ExchangeNode?
    let leisureSite:LeisureSite?
    var compactStadium=false
    var group:BuildingGroup {leisureSite?.collection.group ?? use.group}
    init(_ site:LeisureSite) {
        leisureSite=site;use=site.plan.use;edition = .regional;radio=nil;specialization=nil
    }
    init(_ use:Use,_ edition:BuildingEdition,branch:SpecialUse?=nil,radio:ExchangeNode?=nil,compactStadium:Bool=false){
        self.compactStadium=use == .stadium && compactStadium
        leisureSite=nil
        self.radio=use == .telecom ? radio ?? edition.choose(.voiceGSM,.urbanNR,.satelliteEarth):nil
        self.use=use;self.edition=use.uniqueInstitution ? .district:edition;specialization=branch?.primary==use.primary ? branch:nil
    }
    var id:String {if let leisureSite{return "venue-"+leisureSite.rawValue};if let radio{return "telecom-"+radio.rawValue};return (specialization.map{"district-"+$0.rawValue} ?? use.rawValue)+"-"+edition.rawValue}
    var label:String {
        if use.uniqueInstitution {return use.rawValue}
        return leisureSite?.label ?? radio?.rawValue ?? specialization?.label ?? "model"+use.rawValue+String(edition.index)
    }
    static let branches=SpecialUse.allCases.flatMap{b in BuildingEdition.allCases.map{BuildingAsset(b.primary.principal,$0,branch:b)}}
    static let all=Use.allCases.filter{$0 != .telecom}.flatMap{BuildingAsset($0,.district).variants}+stations
    static let stations=ExchangeNode.stations.map{BuildingAsset(.telecom,$0.grade,radio:$0)}
    static let catalogue=all+branches+LeisureSite.allCases.map{BuildingAsset($0)}
    var variants:[BuildingAsset] {
        if use.uniqueInstitution {return [self]}
        if let leisureSite {return leisureSite.collection.models}
        return use == .telecom ? Self.stations:BuildingEdition.allCases.map{BuildingAsset(use,$0,branch:specialization)}
    }
    static let index=Dictionary(uniqueKeysWithValues:catalogue.map{($0.id,$0)})
    var totalPrice:Int64 {price+(specialization?.premium ?? 0)}
    var footprint:V2 {
        if let leisureSite {return leisureSite.plan.size}
        switch use {
        case .cityHall:return [86,74]
        case .financeBureau:return [60,58]
        case .prosecutorGeneral:return [74,66]
        case .prosecutorOffice:return edition.choose([42,46],[50,54],[64,62])
        case .courthouse:return edition.choose([32,26],[48,37],[74,52])
        case .civicHall:return edition.choose([36,27],[52,41],[84,54])
        case .legalAid:return edition.choose([23,21],[34,28],[53,38])
        case .kindergarten:return edition.choose([26,23],[35,31],[46,38])
        case .seniorHigh:return edition.choose([38,32],[94,76],[154,111])
        case .school:return edition.choose([29,23],[78,60],[124,96])
        case .middleSchool:return edition.choose([32,25],[86,67],[138,105])
        case .traumaBase,.fireBase:return edition.choose([23,23],[44,34],[49,44])
        case .cottage:return edition.choose([16,19],[22,23],[28,23])
        case .rowhouse:return edition.choose([18,20],[22,21],[31,25])
        case .park,.cemetery:return edition.choose([17,18],[25,24],[41,34])
        case .forestWatch,.weatherRadar,.offshoreBuoy,.quakeStation,.taxiStand,.telecom:
            return edition.choose([14,16],[21,21],[30,26])
        case .stadium where !compactStadium:return edition.choose([66,46],[122,82],[176,136])
        case .power,.treatment,.solar,.waterworks,.garbage,.wind,.port,.airport,.stadium:
            return edition.choose([24,22],[34,29],[46,40])
        case .artMuseum,.publicLibrary,.scienceCentre,.operaHouse:return edition.choose([23,23],[34,30],[48,38])
        case .hospital,.university,.college,.prison,.policeHQ,.disasterResponse:
            return edition.choose([21,23],[30,27],[42,36])
        case .works,.warehouse,.maintenance:
            return edition.choose([19,21],[24,24],[36,29])
        default:return edition.choose([17,19],[22,22],[32,27])
        }
    }
    var floors:Int {
        if let leisureSite {return leisureSite.plan.floors}
        if let specialization {
            switch specialization {
            case .agricultural,.forestry,.quarry,.oilExtraction,.recovery:return 1
            case .refineries,.autoWorks,.distribution,.bakery,.autoRepair:return 2
            case .spaceport:return 12
            case .shipbuilding,.dryDock:return 6
            case .lifeScience,.chipPark,.opticsWorks,.displayWorks,.orbitalPark:return 3
            case .evFactory:return 4
            case .mealCounter,.evDealer,.phoneShop:return 1
            case .industrialTech,.pharmaceutical,.phoneFactory:return edition.choose(3,4,5)
            case .cloudDistrict:return edition.choose(2,3,4)
            case .acceleratorLab,.dataLab,.modelLab,.mobilePay,.internetHub,.aiStudio,.consultancy,.financialInfo,.creativeStudio,.thinkTank,.policyInstitute,.gameStudio,.soundStage,.chipDesign,.softwareCampus,.researchPark:return edition.choose(4,6,8)
            case .gardenTerrace:return edition.choose(2,3,3)
            case .cooperative,.studentLiving:return edition.choose(5,8,11)
            case .nightMarket,.freshMarket,.foodHall:return edition.choose(1,2,3)
            default:return BuildingAsset(specialization.target,edition).floors
            }
        }
        switch use {
        case .traumaBase:return edition.choose(2,2,8)
        case .fireBase:return edition.choose(2,2,4)
        case .hospital:return edition.choose(5,8,12)
        case .cottage,.rowhouse:return edition.choose(1,2,3)
        // Open platforms, switchgear and tanks have a single working level.
        // The mast, gantry or water tower contributes height, not floors.
        case .park,.solar,.wind,.offshoreBuoy,.cemetery,.taxiStand,.transformer,.waterworks,.treatment,.quakeStation,.station:return 1
        case .garage:return edition.choose(1,4,2)
        case .cityHall:return 9
        case .financeBureau:return 6
        case .prosecutorGeneral:return 8
        case .prosecutorOffice:return edition.choose(3,4,6)
        case .courthouse:return edition.choose(3,4,7)
        case .civicHall:return edition.choose(3,6,10)
        case .legalAid:return edition.choose(2,3,5)
        case .kindergarten:return edition.choose(1,2,3)
        case .seniorHigh:return edition.choose(4,5,6)
        case .school:return edition.choose(2,3,4)
        case .middleSchool:return edition.choose(3,4,5)
        case .clinic,.fire,.police,.welfareCenter:return edition.choose(2,3,5)
        default:return edition.choose(max(1,use.floors*2/3),use.floors,use.floors+max(1,use.floors/4))
        }
    }
    var price:Int64 {
        if let leisureSite {return leisureSite.plan.build}
        if let radio{return radio.profile.build}
        switch use {
        case .cityHall:return 11_800_000
        case .financeBureau:return 5_700_000
        case .prosecutorGeneral:return 9_500_000
        case .prosecutorOffice:return edition.choose(1_950_000,3_900_000,7_600_000)
        case .courthouse:return edition.choose(3_600_000,7_200_000,14_600_000)
        case .civicHall:return edition.choose(2_900_000,6_650_000,12_880_000)
        case .legalAid:return edition.choose(1_450_000,2_780_000,5_630_000)
        case .kindergarten:return edition.choose(830_000,1_320_000,2_480_000)
        case .seniorHigh:return edition.choose(3_140_000,7_350_000,14_870_000)
        case .school:return edition.choose(1_680_000,3_870_000,8_940_000)
        case .middleSchool:return edition.choose(2_260_000,5_810_000,11_320_000)
        case .traumaBase:return edition.choose(2_850_000,5_850_000,11_400_000)
        case .fireBase:return edition.choose(2_650_000,5_200_000,9_700_000)
        default:return use.build*edition.choose(68,100,172)/100
        }
    }
    var upkeep:Int64 {
        if let leisureSite {return leisureSite.plan.upkeep}
        if let radio{return radio.profile.daily}
        switch use {
        case .cityHall:return 68_000
        case .financeBureau:return 33_000
        case .prosecutorGeneral:return 72_000
        case .prosecutorOffice:return edition.choose(15_500,27_000,46_000)
        case .courthouse:return edition.choose(29_400,51_900,96_300)
        case .civicHall:return edition.choose(23_200,41_700,79_800)
        case .legalAid:return edition.choose(11_200,23_800,39_600)
        case .kindergarten:return edition.choose(7_200,13_890,23_900)
        case .seniorHigh:return edition.choose(25_700,58_290,108_800)
        case .school:return edition.choose(14_300,32_800,74_200)
        case .middleSchool:return edition.choose(19_800,45_390,91_400)
        case .traumaBase:return edition.choose(28_000,52_000,108_000)
        case .fireBase:return edition.choose(26_000,48_000,85_000)
        default:return use.upkeep*edition.choose(64,100,158)/100
        }
    }
    var housing:Int {
        if let specialization {return specialization.housing}
        return use.capacity==0 ? 0:max(1,use.capacity*edition.choose(62,100,165)/100)
    }
    var jobs:Int {
        if let leisureSite {return leisureSite.plan.jobs}
        if let radio{return radio.profile.staff}
        if let specialization{return specialization.employment}
        switch use {
        case .courthouse:return edition.choose(17,45,97)
        case .civicHall:return edition.choose(27,64,148)
        case .legalAid:return edition.choose(14,29,56)
        case .kindergarten:return edition.choose(9,17,32)
        case .seniorHigh:return edition.choose(32,64,112)
        case .school:return edition.choose(15,34,73)
        case .middleSchool:return edition.choose(23,52,93)
        case .traumaBase:return edition.choose(14,29,92)
        case .fireBase:return edition.choose(15,28,56)
        default:return use.jobs*edition.choose(66,100,162)/100
        }
    }
    var serviceScale:Float {
        if use.category != 3 || radio != nil {return 1}
        return edition.choose(0.76,1,1.39)
    }
    var drones:Int {use == .fireBase ? edition.choose(1,1,2):use == .police || use == .policeHQ ? edition.choose(1,2,3):0}
    var helidecks:Int {
        switch use {
        case .traumaBase,.fireBase:edition.choose(1,2,3)
        case .policeHQ:1
        default:0
        }
    }
    var aircraft:Int {drones+helidecks}
    var airDuty:FleetDuty {
        switch use {
        case .police,.policeHQ:.airPatrol
        case .hospital,.clinic,.traumaBase:.airAmbulance
        default:.rescueAirDuty
        }
    }
    var radius:Float {edition.choose(6500,12000,18000)}
    var fleet:Int {
        if use == .traumaBase || use == .fireBase {return aircraft+(edition == .regional ? 2:0)}
        if use.jobsServed.isEmpty {return 0}
        let n=use == .disasterResponse ? 11:use == .garbage || use == .post ? 7:5
        return edition.choose(max(1,n/2),n,n+3)+aircraft
    }
    var treatmentPlaces:Int? {
        switch use {
        case .traumaBase:return edition.choose(4,10,76)
        case .clinic:return edition.choose(16,30,51)
        case .hospital:return edition.choose(90,185,315)
        default:return nil
        }
    }
    var plant:Engineering? {
        var e=Engineering()
        switch use {
        case .garbage:e.waste=edition.choose(.collectionDepot,.transferStation,.recovery)
        case .power:e.generator=edition.choose(.gasTurbine,.geothermal,.incineration)
        case .waterworks:e.intake=edition.choose(.well,.storageTower,.desalination)
        case .transformer:e.transformer=edition.choose(7600,15800,23500)
        case .treatment:e.treatment=edition.choose(.ecoFilter,.conventional,.inlandTreatment)
        case .heating:e.heating=edition.choose(.heatPump,.boiler,.geothermalHeat)
        case .telecom:e.phone=radio ?? .urbanNR
        default:return nil
        }
        return e
    }
    var parking:ParkingModule? {
        use == .garage ? ParkingModule(type:edition.choose(.surfaceLot,.parkingDeck,.underground)):nil
    }
    var roles:[CallKind] {
        if use == .traumaBase && edition == .regional {return [.airMedic,.paramedic]}
        if use == .fireBase && edition == .regional {return [.airSuppression,.searchUnit]}
        return use.jobsServed
    }
    func makeLot(id:Int=1,at p:V2 = .zero,axis:V2=[1,0],road:Int=1,index:Int=0,district:Int=0,born:Int=0)->Lot {
        var result=Lot(id:id,kind:use,center:p,tangent:axis,road:road,index:index,district:district,born:born)
        result.leisureSite=leisureSite
        if use == .stadium && leisureSite==nil && !compactStadium {result.fullSizeStadium=true}
        result.edition=edition;result.plant=plant;result.parking=parking
        return result
    }
}
extension Lot {
    /// Zoning promotion changes the use but retains the purchased parcel.
    var asset:BuildingAsset? {
        if let leisureSite {return BuildingAsset(leisureSite)}
        guard let edition else{return nil}
        return BuildingAsset(license?.parent ?? kind,edition,radio:plant?.phone,compactStadium:fullSizeStadium != true)
    }
    var appearance:BuildingAsset? {
        if let leisureSite {return BuildingAsset(leisureSite)}
        guard let edition else{return nil}
        return BuildingAsset(customization?.exterior ?? license?.parent ?? kind,edition,branch:industry,radio:plant?.phone,compactStadium:fullSizeStadium != true)
    }
    var footprint:V2 {
        if let leisureSite {return leisureSite.plan.size}
        if let wing{return wing.unit.dimensions}
        if let compound{return compound.footprint}
        if let yard{return yard.size}
        return appearance?.footprint ?? [22,22]
    }
    var operatingCost:Int64 {if let yard,let asset{return Int64(Float(asset.upkeep)*yard.scale(asset))};if let wing{return max(wing.unit.asset.upkeep,wing.unit.price/340)};return (asset?.upkeep ?? kind.upkeep)*Int64(blockCount)}
    var operatingRoles:[CallKind] {
        if wing?.unit == .airControl || wing?.unit == .hangarBay || wing?.unit == .bedTower {return []}
        var roles=asset?.roles ?? kind.jobsServed
        if campus?.sockets[4] == .helipad {
            switch kind {
            case .clinic,.hospital:roles.append(.airMedic)
            case .fire:roles.append(.airSuppression);roles.append(.rescueAir)
            case .shelter,.station,.port,.airport,.disasterResponse:roles.append(.rescueAir)
            default:break
            }
        }
        return roles
    }
}
