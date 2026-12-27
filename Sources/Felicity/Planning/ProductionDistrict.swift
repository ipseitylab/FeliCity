import Foundation
import FelicityContracts

enum PurchaseTerms:String,CaseIterable,Codable,Sendable {
    case normalOrders,districtContracts,cityMakers,extraSafetyStock
}

/// Each focus has a real end product. Production districts cover its inputs
/// before repeating. Stores and consolidation depots handle the end product.
enum SupplyFocus:String,CaseIterable,Codable,Sendable {
    case mealsChain,refreshmentsChain,medicalChain,homeChain,digitalChain,carChain,buildingChain
    case breadChain,kitchenChain,evChain,phoneChain,repairChain
    // Bakeries and central kitchens order flour through the agricultural zone.
    // Keep their recipes in the supply browser, outside the district catalogue.
    static var districtChoices:[Self] {allCases.filter{$0 != .breadChain && $0 != .kitchenChain}}
    var final:Product {
        switch self {
        case .mealsChain:.food
        case .refreshmentsChain:.snacks
        case .medicalChain:.medicine
        case .homeChain:.furniture
        case .digitalChain:.electronics
        case .carChain:.vehicle
        case .buildingChain:.concrete
        case .breadChain:.bread
        case .kitchenChain:.preparedMeals
        case .evChain:.electricCar
        case .phoneChain:.smartphone
        case .repairChain:.autoService
        }
    }
    var stages:[Product] {final.supplyStages}
    var anchor:SpecialUse? {
        switch self {
        case .breadChain:.bakery
        case .evChain:.evFactory
        case .phoneChain:.phoneFactory
        case .repairChain:.autoRepair
        default:nil
        }
    }
    var shop:SpecialUse? {
        switch self {
        case .kitchenChain:.mealCounter
        case .evChain:.evDealer
        case .phoneChain:.phoneShop
        default:nil
        }
    }
    var industrialStages:[Product] {
        // Reserve integrated circuits for the semiconductor district. A car
        // supplier needs a controller, but does not need its own wafer fab.
        var visited=Set<Product>(),line=[Product]()
        func include(_ p:Product) {
            guard p.componentFactory==nil,!p.professional,SpecialUse.chipPark.sector?.contains(p) != true,
                  visited.insert(p).inserted else{return}
            for input in p.ingredient {include(input)}
            line.append(p)
        }
        if anchor==nil {include(final)} else {for p in final.ingredient {include(p)}}
        return line
    }
    var retailProduct:Product {anchor?.primary == .commercial ? (final.ingredient.first ?? final):final}
    func output(_ lot:Lot,step:Int)->Product {
        guard lot.kind == .works else{return retailProduct}
        let items=industrialStages
        return items[step%items.count]
    }
}
extension Product {
    var componentFactory:SpecialUse? {
        switch self {case .displayPanel:.displayWorks;case .opticalSensor:.opticsWorks;default:nil}
    }
    /// A shared input (e.g. oil) appears once, even if multiple suppliers
    /// use it. Recipes can be inspected from both sides of a transaction.
    var supplyStages:[Product] {
        var used=Set<Product>(),order=[Product]()
        func append(_ kind:Product){
            guard used.insert(kind).inserted else{return}
            for input in kind.ingredient {append(input)}
            order.append(kind)
        }
        append(self)
        return order
    }
}
struct ProductionDistrict:Codable,Equatable,Sendable {
    var family:SupplyFocus?
    var stage:Product?
    var terms:PurchaseTerms?
    var equipment:WorksProcess?
    var empty:Bool {family==nil && terms==nil && equipment==nil}
    func applicable(to use:Use,branch:SpecialUse?)->Self? {
        let target=branch?.target ?? use
        guard target.primary == .industrial || target.primary == .commercial || target == .mixed else{return nil}
        var program=self
        // A quarry or a refinery must keep its licensed output.
        if branch != nil && branch != .distribution || target == .hotel || target == .leisure {program.family=nil}
        if target != .works {program.equipment=nil}
        if ![Use.works,.warehouse].contains(target),program.family?.anchor?.primary == .commercial {program.family=nil}
        if target != .works || program.family?.industrialStages.contains(where:{$0==program.stage}) != true {program.stage=nil}
        return program.empty ? nil:program
    }
    func apply(_ l:inout Lot,step:Int) {
        guard let p=applicable(to:l.kind,branch:l.industry) else{return}
        if let line=p.equipment {l.equipment=line}
        if let terms=p.terms {l.purchaseTerms=terms}
        if let focus=p.family {
            if l.kind == .works,let stage=p.stage,focus.industrialStages.contains(stage) {l.output=stage}
            else {l.output=focus.output(l,step:step)}
        }
    }
}
extension Lot {
    var procurement:PurchaseTerms {purchaseTerms ?? .normalOrders}
    var ingredientsToBuy:[Product] {
        if isBuffer || storefront && !makesOnSite {return [product]}
        return recipe
    }
    var keepsStock:Set<Product> {Set(linkedInputs+[product])}
}
extension Town {
    /// Retrofitting existing parcels is municipal capital expenditure.
    /// New private infill arrives with the designated equipment installed.
    mutating func commission(_ sites:[Int],program:ProductionDistrict?)throws {
        guard let program,!program.empty,!sites.isEmpty else{return}
        let order=Array(Set(sites)).sorted()
        guard order.allSatisfy({lots.indices.contains($0)}) else{throw Violation("noLot")}
        if let config=program.equipment {try refitIndustry(order,process:config)}
        var step=0
        for i in order {
            program.apply(&lots[i],step:step)
            if lots[i].kind == .works {step+=1}
        }
    }
}


extension PlanningArea {
    var sector:[Product]? {
        if extraction != nil {return nil}
        return specialization?.sector
    }
    var balancesIndustry:Bool {
        (specialization==nil && base == .works && production?.stage==nil) || sector != nil
    }
    var requiredLines:[Product]? {sector ?? production?.family?.industrialStages}
}

extension SpecialUse {
    /// A complete district includes local processing. An explicitly selected
    /// resource overrides this mix for a dedicated extraction site.
    var advancedSector:Bool {
        switch self {case .chipPark,.lifeScience,.orbitalPark,.shipbuilding:true;default:false}
    }
    var sector:[Product]? {
        switch self {
        case .chipPark:[.silicaWafer,.logicDie,.microchip,.dramChip,.nandChip,.computeModule,.gpuBoard]
        case .orbitalPark:[.airframe,.flightElectronics,.launchVehicle,.orbitalSatellite]
        case .lifeScience:[.novelDrug,.biologicDrug,.medicalDevice]
        case .shipbuilding:[.hullBlock,.marineDrive,.marineSystems]
        case .agricultural:[.grain,.flour,.vegetables,.livestock,.preparedMeals,.cotton]
        case .forestry:[.timber,.lumber,.paper]
        case .quarry:[.ore,.stone,.coal,.minerals,.metal,.steel]
        case .oilExtraction:[.oil,.petrochemical,.plastic,.chemicals]
        case .refineries:[.petrochemical,.plastic,.chemicals]
        case .industrialTech:[.electronics,.vehicleControl,.batteryPack]
        case .autoWorks:[.autoParts,.vehicle]
        default:nil
        }
    }
}

/// Survey live tenants once per growth pass. A missing line takes precedence
/// over expansion, especially after a closure, demolition or change of use.
struct DistrictSupply {
    private var lines=[Product:Int]()
    private var plants=0,depots=0
    private var occupied:Float=0

    /// Leave a share of the developable land for each outstanding process.
    /// Road snapping and the clearance between titles consume some frontage.
    func allocation(in area:PlanningArea)->Float? {
        guard let limit=area.yardLimit,let required=area.requiredLines else{return nil}
        let missing=required.filter{lines[$0]==nil}.count
        guard missing>1 else{return nil}
        let share=(Float(area.outline.area)-occupied)/Float(missing)
        return share<Float(limit.area)*1.14 ? max(0,share):nil
    }

    mutating func include(_ lot:Lot) {
        occupied+=lot.footprint.x*lot.footprint.y
        guard lot.active,lot.enterprise?.solvent != false,lot.industry?.individual != true else{return}
        if lot.kind == .warehouse {depots+=1}
        if lot.kind == .works {lines[lot.product,default:0]+=1;plants+=1}
    }
    private static let general:[Product]=[.grain,.livestock,.food,.ore,.metal,.coal,.steel,.oil,.petrochemical,.plastic,
        .electronics,.autoParts,.timber,.lumber,.paper,.stone,.minerals,.concrete,.cotton,.textiles,.furniture,
        .beverage,.chemicals,.medicine,.batteryPack]
    func next(_ area:PlanningArea,quotes:[Product:Quotation]?)->(use:Use,product:Product) {
        let family=area.production?.family
        let options=area.requiredLines ?? Self.general
        if area.requiredLines != nil,let missing=options.first(where:{lines[$0]==nil}) {return (.works,missing)}
        func score(_ p:Product)->Float {
            let q=quotes?[p]
            let unmet=Float((q?.shortage ?? 0)+(q?.inbound ?? 0))
            let stock=Float(q?.offered ?? 0)
            let urgency=min(4,unmet/(stock+8))
            return (1+urgency+max(0,q?.pressure ?? 0))/Float(1+(lines[p] ?? 0))
        }
        let target=options.max{score($0)<score($1)}!
        // Licensed sector lots retain the selected building family. Only
        // mixed manufacturing zones interleave standalone freight depots.
        if area.specialization==nil && plants>=max(4,area.requiredLines == nil ? 0:options.count)+depots*6 {
            return (.warehouse,family?.retailProduct ?? target)
        }
        return (.works,target)
    }
}
