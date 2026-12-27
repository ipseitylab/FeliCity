import Foundation
import simd
import FelicityContracts

enum LandUse:String,CaseIterable,Codable,Sendable {
    case residential,commercial,industrial,business,civic
    var label:String {"zone_"+rawValue}
    // Keep the two service markets distinct in the save and demand model.
    var service:Bool {self == .commercial || self == .business}
    var heading:String {service ? "serviceZone":label}
    static let headings:[Self]=[.residential,.commercial,.industrial]
    var colour:Int {
        switch self {
        case .residential:0x87d29a
        case .commercial:0x77bdff
        case .industrial:0xf1b251
        case .business:0xbf9af3
        case .civic:0x95dbd1
        }
    }
    var principal:Use {
        switch self{
        case .residential:.apartment
        case .commercial:.retail
        case .industrial:.works
        case .business:.office
        case .civic:.school
        }
    }
    var branches:[SpecialUse] {SpecialUse.allCases.filter{$0.primary==self && !$0.individual}}
}
enum ServiceField:String,CaseIterable,Sendable {
    case consumerSector,knowledgeSector,creativeSector
    var base:Use {self == .consumerSector ? .retail:.office}
    var branches:[SpecialUse] {base.primary.branches.filter{$0.field==self}}
}
extension SpecialUse {
    var field:ServiceField? {
        switch self {
        case .creativeStudio,.gameStudio,.soundStage,.mediaQuarter,.thinkTank,.policyInstitute:return .creativeSector
        default:return primary == .business ? .knowledgeSector:primary == .commercial ? .consumerSector:nil
        }
    }
}
extension Use {
    var primary:LandUse {
        switch self {
        case .office,.corporate,.finance,.tech:return .business
        case .works,.warehouse:return .industrial
        default:return category==0 ? .residential:category==1 ? .commercial:.civic
        }
    }
}
enum Research:String,Codable,Sendable,CaseIterable {
    case gridTech,greenTech,roadTech,housingTrust,campusGrant,techParks,digitalEconomy,circularEconomy
    case artsCouncil,resortEconomy,regionalMarket,financialCharter,rapidTransit,railFreight,airAndSea,metroRegion
    var parents:[Research]{
        switch self {
        case .gridTech,.roadTech,.housingTrust,.artsCouncil:return []
        case .greenTech:return [.gridTech]
        case .campusGrant:return [.housingTrust]
        case .techParks:return [.gridTech,.campusGrant]
        case .digitalEconomy:return [.campusGrant]
        case .circularEconomy:return [.greenTech,.railFreight]
        case .resortEconomy:return [.artsCouncil,.roadTech]
        case .regionalMarket:return [.roadTech]
        case .financialCharter:return [.regionalMarket,.digitalEconomy]
        case .rapidTransit,.railFreight:return [.roadTech]
        case .airAndSea:return [.railFreight,.resortEconomy]
        case .metroRegion:return [.rapidTransit,.financialCharter,.greenTech]
        }
    }
    var points:Int {
        switch self {
        case .metroRegion:5
        case .airAndSea,.techParks,.financialCharter:3
        case .regionalMarket,.rapidTransit,.railFreight,.resortEconomy,.circularEconomy,.digitalEconomy:2
        default:1
        }
    }
}
enum SpecialUse:String,Codable,CaseIterable,Sendable {
    case gardenTerrace,cooperative,liveWork,studentLiving,greenHousing,transitHeights
    case freshMarket,designerShops,nightMarket,touristStrip,foodHall
    case agricultural,forestry,quarry,oilExtraction,refineries,industrialTech,pharmaceutical,autoWorks,recovery,distribution
    case softwareCampus,researchPark,mediaQuarter,financialCentre,cloudDistrict
    case bakery,evFactory,phoneFactory,autoRepair,mealCounter,evDealer,phoneShop
    case chipPark,orbitalPark,lifeScience,shipbuilding,displayWorks,opticsWorks,spaceport,dryDock,chipDesign
    case internetHub,aiStudio,consultancy,financialInfo,creativeStudio,thinkTank,policyInstitute,gameStudio,soundStage
    case acceleratorLab,dataLab,modelLab,mobilePay
    // Earlier previews licensed the kitchen on its own. The meal output,
    // stock, shipments and lot ID live on the lot and need no conversion.
    init(from decoder:Decoder)throws {
        let box=try decoder.singleValueContainer()
        let name=try box.decode(String.self)
        if name=="centralKitchen" {self = .agricultural;return}
        guard let value=Self(rawValue:name) else {
            throw DecodingError.dataCorruptedError(in:box,debugDescription:"Unknown land use")
        }
        self=value
    }
    var label:String{"focus_"+rawValue}
    /// These businesses are placed explicitly. Painting a new district
    /// around one should never turn its assembly line into a quarry.
    var individual:Bool {chain != nil || dedicatedProduct != nil}
    var dedicatedProduct:Product? {
        switch self {
        case .displayWorks:.displayPanel
        case .opticsWorks:.opticalSensor
        case .spaceport:.launchService
        case .policyInstitute:.policyAdvice
        case .dryDock:.merchantShip
        default:nil
        }
    }
    var chain:SupplyFocus? {
        switch self {
        case .bakery:.breadChain
        case .mealCounter:.kitchenChain
        case .evFactory,.evDealer:.evChain
        case .phoneFactory,.phoneShop:.phoneChain
        case .autoRepair:.repairChain
        default:nil
        }
    }
    var tradingPartner:SpecialUse? {
        guard let chain,let factory=chain.anchor,let store=chain.shop else{return nil}
        return self == factory ? store:factory
    }
    var areaOnly:Bool {primary == .industrial && !individual && self != .distribution}
    var preferredSize:BuildingEdition {
        switch self {
        case .evFactory,.phoneFactory,.spaceport,.dryDock:.regional
        case .displayWorks,.opticsWorks:.district
        case .evDealer,.autoRepair:.district
        default:.local
        }
    }
    var primary:LandUse {target.primary}
    var target:Use{
        switch self{
        case .gardenTerrace:.rowhouse
        case .cooperative,.studentLiving:.affordable
        case .liveWork:.mixed
        case .greenHousing:.eco
        case .transitHeights:.tower
        case .freshMarket:.organic
        case .designerShops:.department
        case .nightMarket:.leisure
        case .touristStrip:.hotel
        case .foodHall,.bakery,.autoRepair,.mealCounter,.evDealer,.phoneShop:.retail
        case .distribution:.warehouse
        case .acceleratorLab,.modelLab,.dataLab,.internetHub,.aiStudio,.chipDesign,.softwareCampus,.researchPark:.tech
        case .consultancy,.creativeStudio,.thinkTank,.policyInstitute,.gameStudio,.soundStage:.office
        case .financialInfo,.mobilePay:.finance
        case .mediaQuarter:.office
        case .financialCentre:.finance
        case .cloudDistrict:.corporate
        default:.works
        }
    }
    var unlock:Research? {
        switch self{
        case .bakery,.mealCounter,.autoRepair,.phoneShop,.evDealer,.gardenTerrace,.freshMarket,.agricultural,.forestry,.foodHall,.quarry:return nil
        case .cooperative,.liveWork:return .housingTrust
        case .studentLiving:return .campusGrant
        case .greenHousing:return .greenTech
        case .transitHeights:return .rapidTransit
        case .designerShops:return .regionalMarket
        case .creativeStudio,.gameStudio,.soundStage,.nightMarket,.mediaQuarter:return .artsCouncil
        case .touristStrip:return .resortEconomy
        case .oilExtraction,.refineries:return .gridTech
        case .chipDesign,.chipPark,.orbitalPark,.lifeScience,.displayWorks,.opticsWorks,.spaceport,.industrialTech,.pharmaceutical,.phoneFactory,.researchPark:return .techParks
        case .recovery:return .circularEconomy
        case .shipbuilding,.dryDock,.distribution,.autoWorks,.evFactory:return .railFreight
        case .dataLab,.consultancy,.internetHub,.softwareCampus,.cloudDistrict:return .digitalEconomy
        case .mobilePay,.financialInfo,.financialCentre:return .financialCharter
        case .acceleratorLab,.aiStudio,.modelLab:return .techParks
        case .thinkTank:return .campusGrant
        case .policyInstitute:return .metroRegion
        }
    }
    var skill:Int {
        switch self {
        case .acceleratorLab,.dataLab,.modelLab,.mobilePay,.internetHub,.consultancy,.aiStudio,.financialInfo,.thinkTank,.policyInstitute,.chipDesign,.chipPark,.orbitalPark,.lifeScience,.spaceport,.opticsWorks,.phoneFactory,.industrialTech,.pharmaceutical,.researchPark,.softwareCampus,.cloudDistrict,.financialCentre:4
        case .shipbuilding,.dryDock,.displayWorks:3
        case .creativeStudio,.gameStudio,.soundStage,.evFactory,.mediaQuarter,.autoWorks,.refineries,.touristStrip:3
        case .autoRepair,.evDealer,.phoneShop:2
        case .agricultural,.quarry,.forestry,.freshMarket,.recovery,.distribution:1
        default:target.qualification
        }
    }
    func product(_ id:Int)->Product? {
        if let chain {return chain.final}
        if let dedicatedProduct {return dedicatedProduct}
        if advancedSector,let mix=sector {return mix[id%mix.count]}
        return switch self{
        case .agricultural:[Product.grain,.livestock,.vegetables,.cotton][id%4]
        case .forestry:.timber
        case .quarry:id%3==0 ? .stone:.ore
        case .oilExtraction:.oil
        case .refineries:[Product.petrochemical,.chemicals,.plastic][id%3]
        case .industrialTech:.electronics
        case .pharmaceutical:.medicine
        case .autoWorks:.vehicle
        case .recovery:id%2==0 ? .paper:.minerals
        case .distribution:[Product.electronics,.food,.steel,.medicine][id%4]
        case .chipDesign:.chipIP
        case .internetHub:.connectivity
        case .aiStudio:.aiService
        case .consultancy:.consulting
        case .financialInfo:.marketData
        case .creativeStudio:.creativeIP
        case .thinkTank:.researchReport
        case .policyInstitute:.policyAdvice
        case .gameStudio:.interactiveArt
        case .soundStage:.soundtrack
        case .softwareCampus:.software
        case .researchPark:.researchService
        case .acceleratorLab:.gpuDesign
        case .dataLab:.dataService
        case .modelLab:.foundationModel
        case .mobilePay:.mobileSettlement
        case .cloudDistrict:.cloudCompute
        case .financialCentre:.banking
        case .mediaQuarter:.media
        case .liveWork,.foodHall:.food
        case .freshMarket:id%3==1 ? .fish:.vegetables
        case .designerShops:.furniture
        case .nightMarket:.recreation
        case .touristStrip:.rooms
        default:nil
        }
    }
    var premium:Int64 {Int64(34000+skill*38000+(unlock?.points ?? 0)*22000)}
    var employment:Int {
        switch self {
        case .internetHub:207
        case .aiStudio:173
        case .consultancy:128
        case .financialInfo:160
        case .creativeStudio:99
        case .thinkTank:92
        case .policyInstitute:107
        case .gameStudio:141
        case .soundStage:86
        case .acceleratorLab:189
        case .dataLab:156
        case .modelLab:243
        case .mobilePay:205
        case .chipDesign:182
        case .chipPark:172
        case .orbitalPark:157
        case .lifeScience:143
        case .shipbuilding:185
        case .displayWorks:136
        case .opticsWorks:113
        case .spaceport:229
        case .dryDock:247
        case .evFactory:218
        case .phoneFactory:164
        case .bakery:9
        case .autoRepair:14
        case .evDealer:23
        case .phoneShop:10
        case .mealCounter:12
        case .industrialTech:142
        case .pharmaceutical:118
        case .autoWorks:176
        case .researchPark:168
        case .softwareCampus:232
        case .cloudDistrict:67
        case .mediaQuarter:112
        case .financialCentre:274
        case .agricultural:31
        case .quarry,.forestry,.oilExtraction:48
        case .distribution:57
        case .foodHall,.nightMarket:46
        default:target.jobs
        }
    }
    var housing:Int {
        switch self {
        case .studentLiving:148
        case .cooperative:122
        case .transitHeights:310
        case .gardenTerrace:22
        default:target.capacity
        }
    }
    var utilities:V3 { // electricity, water, data
        switch self{
        case .modelLab:V3(2.1,1.2,4.1)
        case .dataLab,.acceleratorLab,.mobilePay:V3(1.45,0.94,3.3)
        case .aiStudio:V3(1.35,0.91,2.45)
        case .internetHub,.gameStudio,.financialInfo:V3(1.28,0.88,2.65)
        case .consultancy,.thinkTank,.policyInstitute,.creativeStudio,.soundStage:V3(0.96,0.88,1.49)
        case .chipDesign:V3(1.4,0.79,2.7)
        case .chipPark:V3(2.9,3.6,2.4)
        case .orbitalPark:V3(2.1,1.4,2.5)
        case .lifeScience:V3(1.9,2.3,1.9)
        case .shipbuilding:V3(2.5,1.7,1.2)
        case .displayWorks:V3(2.5,2.2,1.7)
        case .opticsWorks:V3(1.6,1.75,2.3)
        case .spaceport:V3(2.1,1.9,2.6)
        case .dryDock:V3(2.6,1.65,1.2)
        case .bakery:V3(1.34,1.21,0.68)
        case .phoneFactory,.industrialTech:V3(2.18,2.53,3.2)
        case .cloudDistrict:V3(5.6,1.7,8.5)
        case .pharmaceutical:V3(1.56,1.86,2.3)
        case .researchPark,.softwareCampus:V3(1.12,0.92,1.79)
        case .agricultural:V3(0.7,3.4,0.52)
        case .refineries,.evFactory,.autoWorks:V3(2.37,2.1,1.3)
        case .greenHousing:V3(0.76,0.61,1.2)
        case .cooperative:V3(0.9,0.84,0.92)
        default:V3(repeating:1)
        }
    }
    var pollution:Float {
        switch self {
        case .chipPark:0.32
        case .orbitalPark:0.61
        case .lifeScience:0.39
        case .shipbuilding:1.36
        case .displayWorks:0.5
        case .opticsWorks:0.29
        case .spaceport:1
        case .dryDock:1.32
        case .greenHousing:0.08
        case .phoneFactory,.industrialTech,.pharmaceutical:0.22
        case .oilExtraction,.refineries:1.54
        case .recovery,.agricultural:0.67
        case .forestry:0.48
        default:1
        }
    }
    var rent:Float {
        switch self{
        case .studentLiving:0.57
        case .cooperative:0.71
        case .transitHeights:1.18
        case .gardenTerrace:1.07
        default:1
        }
    }
}
struct ZoningLicense:Codable,Sendable,Equatable {
    var parent:Use
    var previous:Product?
    var branch:SpecialUse
    var reservedHomes:Int
    var issued:Int
    var grade=1
    var progress:Float=0
    var suitability:Float=0
    var valid:Bool {
        parent.primary==branch.primary && (0...2000).contains(reservedHomes) && (1...5).contains(grade)
        && (-1...1).contains(progress) && (0...1).contains(suitability) && (0...51_000_000).contains(issued)
    }
    mutating func evaluate(_ lot:Lot,_ services:Catchment,_ field:EcologyCell,_ hour:Int) {
        let utilities=lot.reliability
        let school=services.education
        let workforce=lot.jobs==0 ? Float(lot.residents)/Float(max(lot.housing,1)):Float(lot.workers)/Float(lot.jobs)
        let fit:Float
        switch branch{
        case .studentLiving,.researchPark:fit=min(1,school*0.72+services.station*0.28)
        case .transitHeights:fit=services.station
        case .greenHousing,.gardenTerrace:fit=clamp(0.8+services.park*0.25-field.pollution.x,0,1)
        case .creativeStudio,.mediaQuarter,.soundStage,.gameStudio:fit=clamp(services.park*0.35+services.station*0.3+school*0.35,0,1)
        case .nightMarket,.touristStrip:fit=clamp(services.park*0.48+services.station*0.32+services.safety*0.2,0,1)
        case .acceleratorLab,.dataLab,.modelLab,.mobilePay,.internetHub,.consultancy,.aiStudio,.financialInfo,.thinkTank,.policyInstitute,.chipDesign,.chipPark,.orbitalPark,.lifeScience,.spaceport,.opticsWorks,.displayWorks,.phoneFactory,.industrialTech,.pharmaceutical,.softwareCampus,.cloudDistrict,.financialCentre:
            let skill=lot.enterprise?.skills ?? 0.38
            let signal=lot.delivery?.businessAccess ?? 0
            fit=min(1,0.51*skill+0.33*signal+0.16*school)
        default:fit=lot.quality
        }
        let target=clamp((0.37*workforce+0.63*fit)*utilities,0,1)
        suitability=mixF(suitability,target,hour==issued ? 1:0.36)
        let delta=clamp((suitability-0.39-Float(grade)*0.048)*0.55,-0.12,0.21)
        progress=clamp(progress+delta,-1,1)
        guard lot.customization?.levelLock != true else{return}
        if progress>=0.999 && grade<5 {grade+=1;progress=0}
        if progress <= -0.999 && grade>1 {grade-=1;progress=0}
    }
}
extension Lot {
    // Existing cloud centres retained their original connectivity line in
    // saves. Switching only the service leaves the building and orders intact.
    var dataReadiness:Float {
        guard let d=delivery else{return 1}
        return min(d.electric,d.water,d.businessAccess)
    }
    mutating func setCompute(_ enabled:Bool) {
        guard industry == .cloudDistrict else{return}
        output=enabled ? .cloudCompute:.connectivity
    }
    var farmKitchen:Bool {industry == .agricultural && product == .preparedMeals}
    var skill:Int {farmKitchen ? 2:license?.branch.skill ?? kind.qualification}
    var industry:SpecialUse? {license?.branch}
    var utilityScale:V3 {
        let base=farmKitchen ? V3(1.26,1.67,0.81):industry?.utilities ?? V3(repeating:1)
        return kind == .works ? base*process.utilities:base
    }
    var specializationGain:Float {
        guard let license else{return 1}
        return 0.84+license.suitability*0.31+Float(license.grade-1)*0.061
    }
    mutating func specialize(_ branch:SpecialUse?,hour:Int)throws{
        if license?.branch==branch{return}
        guard leisureSite==nil else{throw Violation("zoneMismatch")}
        let priorService=supportService
        let root=license?.parent ?? kind
        guard branch==nil || branch?.primary==root.primary else{throw Violation("zoneMismatch")}
        let source=license != nil ? license?.previous:output
        if let branch {
            let record=ZoningLicense(parent:root,previous:source,branch:branch,reservedHomes:max(residents,license?.reservedHomes ?? 0),issued:hour)
            kind=branch.target;output=branch.product(id);license=record
        }else{
            kind=root;license=nil;output=source
            if housing<residents {
                var rules=customization ?? PropertyRules()
                rules.housing=residents;customization=rules
            }
        }
        if supportService != priorService {enterprise?.subscriptionHours=nil}
        if branch != .cloudDistrict {enterprise?.computeHours=nil}
        workers=min(workers,jobs)
        if let firm=enterprise {enterprise?.review=hour;enterprise?.skills=firm.skills*0.83}
    }
}
extension Town {
    func allows(_ key:Research)->Bool {development.contains(key.rawValue) || (try? treasury.sandbox)==true}
    func canStudy(_ key:Research)->Bool {
        !allows(key) && points>=key.points && key.parents.allSatisfy{allows($0)}
    }
    mutating func research(_ key:Research)throws{
        guard canStudy(key) else{throw Violation("studyPrerequisite")}
        development.insert(key.rawValue)
    }
    func permit(_ policy:SpecialUse?)throws{
        if let required=policy?.unlock,!allows(required){throw Violation("studyPrerequisite")}
    }
    mutating func designate(_ indices:[Int],as choice:SpecialUse?)throws{
        try permit(choice)
        let affected=Array(Set(indices)).sorted()
        guard !affected.isEmpty,affected.allSatisfy({lots.indices.contains($0) &&
            lots[$0].wing==nil && lots[$0].leisureSite==nil && lots[$0].kind.primary != .civic && (choice==nil || lots[$0].kind.primary==choice?.primary)})
            else{throw Violation("zoneMismatch")}
        let selected=affected.filter{lots[$0].industry != choice}
        if selected.isEmpty{return}
        if choice != .spaceport && selected.contains(where:{lots[$0].yard?.ordinary==false}) {throw Violation("zoneMismatch")}
        try pay(Int64(selected.count)*(choice?.premium ?? 16000))
        for i in selected {try lots[i].specialize(choice,hour:hour)}
        services=nil
    }
    mutating func advanceSpecialties(_ graph:StreetGraph,_ book:inout CivicJournal){
        guard hour%24==0 else{return}
        let growing=Set((areas ?? []).filter{$0.growth && $0.base.category==0}.map(\.id))
        guard !growing.isEmpty || lots.contains(where:{$0.license != nil}) else{return}
        let coverage=coverage(graph)
        for i in lots.indices {
            guard var permit=lots[i].license else{
                if let area=lots[i].areaID,growing.contains(area),
                   lots[i].readyToExpand(hour,cover:coverage[i],value:price(at:i).index) {
                    lots[i].level+=1
                    book.newStructures=true
                }
                continue
            }
            let before=permit.grade
            permit.evaluate(lots[i],coverage[i],environment.local(lots[i].center),hour)
            if permit.grade != before {
                book.newStructures=true
            }
            lots[i].license=permit
        }
    }
}
