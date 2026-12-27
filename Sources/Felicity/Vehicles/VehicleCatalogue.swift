import Foundation
import simd
import FelicityContracts
import CivicCore

enum PowerSource:String,Codable,CaseIterable,Sendable {case batteryDrive,hybridDrive,fuelDrive,railElectric}
enum VehicleGroup:String,CaseIterable,Sendable {
    case motorCars,urbanCabs,busFleet,railFleet,lightVans,largeTrucks,rescueFleet,aerialFleet,deliveryFleet
    var items:[VehicleModel] {VehicleModel.allCases.filter{$0.group==self}}
}
enum FleetPaint:Int,CaseIterable,Sendable,Codable {
    case privateUse,cityTaxi,policeService,healthService,fireService,postalService,parcelService,foodService,civicTransit,publicWorks
    var color:Int {
        switch self {
        case .privateUse:return 0x42677b
        case .cityTaxi:return 0xf3bc36
        case .policeService:return 0xe2e7eb
        case .healthService:return 0xf2f5ef
        case .fireService:return 0xbb2b21
        case .postalService:return 0x235b4e
        case .parcelService:return 0xe9dfc4
        case .foodService:return 0xe4a82a
        case .civicTransit:return 0x1b858e
        case .publicWorks:return 0xe0902f
        }
    }
}

enum VehicleModel:String,CaseIterable,Codable,Sendable,Identifiable {
    // Independent silhouettes and trim. Livery and propulsion are distinct
    // from the traffic engine's route permissions.
    case cirrus,estuary,swiftback,citrine,vector,prism,solace,lagoon
    case cabrioletPod
    case shuttle8,city12,link16
    case urbanEMU,regionalEMU,rapid250,rapid300,railCoach,rapidBus,freightLoco,urbanCoach,regionalCoach,cargoWagon
    case compactVan,cargoVan,stepVan
    case boxTruck,voltTruck,tractorTrailer
    case ambulance,emergencyVan,patrolSUV,fireTender,rescueRig
    case rescueRotor,airLift,patrolQuad,cargoQuad
    case courierMoto,courierScooter,deliveryBot
    case tern78,heron180,atlasFreighter
    case localEMU,rapid350
    case ladderTruck,attackRotor,suppressionLift,waterDrone
    case lark186,stratus296,aurora556,halcyonF,titanF
    var fixedWing:Bool {airliner != nil}
    var articulatedBus:Bool {self == .link16 || self == .rapidBus}
    var id:String {rawValue}
    var label:String {"car"+rawValue}
    var group:VehicleGroup {
        switch self{
        case .cirrus,.estuary,.swiftback,.citrine,.vector,.prism,.solace,.lagoon:.motorCars
        case .cabrioletPod:.urbanCabs
        case .shuttle8,.city12,.link16,.rapidBus:.busFleet
        case .urbanEMU,.regionalEMU,.localEMU,.rapid250,.rapid300,.rapid350,.railCoach,.freightLoco,.urbanCoach,.regionalCoach,.cargoWagon:.railFleet
        case .compactVan,.cargoVan,.stepVan:.lightVans
        case .boxTruck,.voltTruck,.tractorTrailer:.largeTrucks
        case .ambulance,.emergencyVan,.patrolSUV,.fireTender,.rescueRig,.ladderTruck:.rescueFleet
        case .rescueRotor,.airLift,.patrolQuad,.cargoQuad,.tern78,.heron180,.atlasFreighter,.attackRotor,.suppressionLift,.waterDrone,.lark186,.stratus296,.aurora556,.halcyonF,.titanF:.aerialFleet
        case .courierMoto,.courierScooter,.deliveryBot:.deliveryFleet
        }
    }
    var power:PowerSource {
        switch self {
        case .tern78,.heron180,.atlasFreighter,.citrine,.city12,.boxTruck,.tractorTrailer,.stepVan,.ambulance,.fireTender,.rescueRig,.rescueRotor,.courierMoto,.attackRotor,.ladderTruck,.lark186,.stratus296,.aurora556,.halcyonF,.titanF:return .fuelDrive
        case .vector,.lagoon,.patrolSUV,.cargoVan:return .hybridDrive
        case .urbanEMU,.regionalEMU,.localEMU,.rapid250,.rapid300,.rapid350,.railCoach,.freightLoco,.urbanCoach,.regionalCoach,.cargoWagon:return .railElectric
        default:return .batteryDrive
        }
    }
    var fuel:Bool {power == .fuelDrive || power == .hybridDrive}
    var long:Float {
        switch self {
        case .cirrus:4.73
        case .estuary:4.58
        case .swiftback:5.06
        case .citrine:4.18
        case .vector,.patrolSUV:4.86
        case .prism:5.58
        case .solace:5.17
        case .lagoon:5.32
        case .cabrioletPod:3.81
        case .shuttle8:8
        case .city12:12
        case .link16:16
        case .urbanEMU,.urbanCoach:19.04
        case .regionalEMU,.regionalCoach:23.6
        case .rapid250,.rapid300:25.2
        case .localEMU:23.6
        case .rapid350:26.4
        case .railCoach:24.5
        case .rapidBus:16
        case .cargoWagon:16.6
        case .freightLoco:20
        case .compactVan:4.34
        case .cargoVan:5.37
        case .stepVan,.emergencyVan:5.92
        case .boxTruck:8.46
        case .voltTruck:9.2
        case .tractorTrailer:15.8
        case .ambulance:6.24
        case .ladderTruck:10.84
        case .attackRotor:12.4
        case .suppressionLift:9.15
        case .waterDrone:2.48
        case .fireTender:8.46
        case .rescueRig:6.92
        case .rescueRotor:11.23
        case .airLift:8.84
        case .patrolQuad:1.19
        case .cargoQuad:1.72
        case .courierMoto,.courierScooter:2.08
        case .deliveryBot:2.44
        case .lark186,.stratus296,.aurora556,.halcyonF,.titanF:airliner!.length
        case .tern78:27.6
        case .heron180:38.4
        case .atlasFreighter:49.6
        }
    }
    var roadMode:RoadUser? {
        switch self {case .courierMoto:.motorcycle;case .courierScooter:.electricCycle;default:nil}
    }
    var isRotor:Bool {self == .rescueRotor || self == .attackRotor}
    var isLift:Bool {self == .airLift || self == .suppressionLift}
    var isDrone:Bool {self == .patrolQuad || self == .waterDrone || self == .cargoQuad}
    var aerial:Bool {group == .aerialFleet}
    var taxi:Bool {group == .motorCars || self == .cabrioletPod}
    var isRail:Bool {group == .railFleet}
    var isCargo:Bool {group == .largeTrucks || group == .lightVans || group == .deliveryFleet || self == .cargoQuad}
    var vehicleIndex:Int {
        switch group {
        case .motorCars,.urbanCabs:0
        case .busFleet:2
        case .railFleet:3
        case .aerialFleet:fixedWing ? 7:6
        case .rescueFleet:self == .patrolSUV ? 0:1
        case .lightVans,.largeTrucks:1
        case .deliveryFleet:self == .deliveryBot ? 1:0
        }
    }
    var topSpeed:Float {
        switch self {
        case .rapid250:250
        case .rapid300:300
        case .localEMU:120
        case .rapid350:350
        case .regionalEMU,.regionalCoach:160
        case .urbanEMU,.urbanCoach:94
        case .rapidBus:85
        case .freightLoco,.cargoWagon:122
        case .railCoach:350
        case .shuttle8:72
        case .city12:82
        case .link16:78
        case .deliveryBot:27
        case .courierScooter:25
        case .courierMoto:76
        case .lark186:844
        case .stratus296:907
        case .aurora556:903
        case .halcyonF:898
        case .titanF:904
        case .tern78:764
        case .heron180:862
        case .atlasFreighter:828
        case .ladderTruck:89
        case .fireTender:102
        case .attackRotor:234
        case .suppressionLift:181
        case .waterDrone:83
        case .rescueRotor:243
        case .airLift:196
        case .cargoQuad:62
        case .patrolQuad:79
        case .boxTruck,.voltTruck,.tractorTrailer:102
        default:128
        }
    }
    var carrying:Int {
        switch self {
        case .deliveryBot:24
        case .cargoQuad:2
        case .courierMoto,.courierScooter:5
        case .compactVan:84
        case .cargoVan,.stepVan:210
        case .boxTruck,.voltTruck:720
        case .tractorTrailer:1680
        case .shuttle8:39
        case .city12:72
        case .link16:116
        case .rapidBus:142
        case .cabrioletPod:2
        case .airLift:4
        case .lark186,.stratus296,.aurora556,.halcyonF,.titanF:airliner!.capacity
        case .tern78:78
        case .heron180:180
        case .atlasFreighter:1420
        case .rescueRotor:6
        case .lagoon,.solace:7
        default:4
        }
    }
    var portraitPaint:FleetPaint {
        switch self {
        case .tern78,.heron180,.atlasFreighter,.lark186,.stratus296,.aurora556,.halcyonF,.titanF:return .civicTransit
        case .cabrioletPod:return .cityTaxi
        case .patrolSUV,.patrolQuad:return .policeService
        case .ambulance,.emergencyVan,.rescueRotor:return .healthService
        case .fireTender,.rescueRig,.ladderTruck,.attackRotor,.suppressionLift,.waterDrone:return .fireService
        case .compactVan:return .postalService
        case .cargoVan,.stepVan,.tractorTrailer,.deliveryBot:return .parcelService
        case .courierMoto,.courierScooter,.cargoQuad:return .foodService
        default:return isRail || group == .busFleet ? .civicTransit:.privateUse
        }
    }
    static let cars=VehicleGroup.motorCars.items
    static let taxis=cars+[.cabrioletPod]
    static let trucks=VehicleGroup.largeTrucks.items
    static let vans=VehicleGroup.lightVans.items
    static let air:[VehicleModel]=[.rescueRotor,.airLift]
    static func choose(_ choices:[Self],seed:Int)->Self?{
        guard !choices.isEmpty else{return nil}
        let n=min(choices.count-1,Int(hashF(seed)*Float(choices.count)))
        return choices[n]
    }
    static func owner(_ number:Int)->Self {
        let index=Int(fel_owner_model(UInt32(truncatingIfNeeded:number)))
        return index==8 ? .courierMoto:index==9 ? .courierScooter:cars[index]
    }
}

/// Vehicle overrides are stored per use, not just per district. A model can
/// participate in several fleets while retaining a single exterior.
enum FleetDuty:String,CaseIterable,Codable,Sendable {
    case taxiDuty,patrolDuty,airPatrol,medicalDuty,airAmbulance,fireDuty,rescueAirDuty
    case postDuty,logisticsDuty,mealDuty,parcelDuty,worksDuty,freightDuty,coachDuty,railDuty,courtDuty
    var choices:[VehicleModel] {
        switch self {
        case .taxiDuty:VehicleModel.taxis
        case .courtDuty:[.lagoon,.solace,.stepVan]
        case .patrolDuty:[.patrolSUV,.estuary,.vector,.cirrus,.swiftback]
        case .airPatrol:[.patrolQuad,.rescueRotor,.airLift]
        case .medicalDuty:[.ambulance,.emergencyVan]
        case .airAmbulance:VehicleModel.air
        case .rescueAirDuty:[.attackRotor,.suppressionLift,.waterDrone,.rescueRotor,.airLift]
        case .fireDuty:[.fireTender,.ladderTruck,.rescueRig]
        case .postDuty:[.compactVan,.cargoVan,.stepVan,.deliveryBot]
        case .logisticsDuty:VehicleModel.trucks
        case .mealDuty:[.courierMoto,.courierScooter,.cargoQuad,.deliveryBot]
        case .parcelDuty:[.compactVan,.cargoVan,.stepVan,.cargoQuad,.deliveryBot]
        case .worksDuty:[.rescueRig,.cargoVan,.boxTruck,.voltTruck]
        case .freightDuty:VehicleModel.trucks+VehicleModel.vans
        case .coachDuty:[.shuttle8,.city12,.link16,.rapidBus]
        case .railDuty:[.localEMU,.regionalEMU,.rapid250,.rapid300,.rapid350]
        }
    }
    var paint:FleetPaint {
        switch self {
        case .taxiDuty:.cityTaxi
        case .patrolDuty,.airPatrol,.courtDuty:.policeService
        case .medicalDuty,.airAmbulance:.healthService
        case .fireDuty,.rescueAirDuty:.fireService
        case .postDuty:.postalService
        case .logisticsDuty,.parcelDuty:.parcelService
        case .mealDuty:.foodService
        case .worksDuty:.publicWorks
        case .freightDuty:.privateUse
        case .coachDuty,.railDuty:.civicTransit
        }
    }
}
struct FleetSelection:Sendable,Codable,Equatable {
    var enabled=[FleetDuty:[VehicleModel]]()
    var valid:Bool {
        enabled.allSatisfy { duty,list in
            !list.isEmpty && list.count<=duty.choices.count && Set(list).count==list.count && list.allSatisfy{duty.choices.contains($0)}
        }
    }
    mutating func toggle(_ model:VehicleModel,duty:FleetDuty) {
        guard duty.choices.contains(model) else{return}
        var items=enabled[duty] ?? duty.choices
        if items.contains(model) {
            if items.count==1 {return}
            items.removeAll{$0==model}
        }else{items.append(model)}
        enabled[duty]=duty.choices.filter{items.contains($0)}
    }
    func select(_ duty:FleetDuty,seed:Int,eligible:[VehicleModel]?=nil,allowFuel:Bool=true)->VehicleModel?{
        let pool=(enabled[duty] ?? duty.choices).filter{(allowFuel || !$0.fuel) && (eligible?.contains($0) ?? true)}
        if duty == .airPatrol,pool.contains(.patrolQuad),hashF(seed &* 423 &+ 513)<0.76 {return .patrolQuad}
        if duty == .taxiDuty,pool.count>1,pool.contains(.cabrioletPod) {
            if hashF(seed &* 511 &+ 113)<0.043 {return .cabrioletPod}
            return VehicleModel.choose(pool.filter{$0 != .cabrioletPod},seed:seed)
        }
        return VehicleModel.choose(pool,seed:seed)
    }
}
extension Lot {
    var duties:[FleetDuty] {
        var result=[FleetDuty]()
        switch kind {
        case .traumaBase:result=asset?.edition == .regional ? [.airAmbulance,.medicalDuty]:[.airAmbulance]
        case .clinic,.hospital:result=[.medicalDuty]
        case .jail,.courthouse,.prison:result=[.courtDuty]
        case .police,.policeHQ:result=[.patrolDuty,.airPatrol]
        case .fire:result=[.fireDuty]
        case .fireBase:result=[.rescueAirDuty]
        case .disasterResponse:result=[.fireDuty,.worksDuty]
        case .taxiStand:result=[.taxiDuty]
        case .post:result=[.postDuty,.parcelDuty]
        case .postHub:result=[.logisticsDuty,.parcelDuty,.postDuty]
        case .servicePoint,.warehouse:result=[.parcelDuty,.logisticsDuty,.freightDuty]
        case .works,.port,.airport:result=[.freightDuty,.logisticsDuty]
        case .retail,.organic,.mixed,.leisure,.hotel:result=[.mealDuty,.parcelDuty]
        case .department:result=[.parcelDuty,.logisticsDuty]
        case .station:result=[.coachDuty,.railDuty,.taxiDuty]
        default:
            if !operatingRoles.isEmpty {result=[.worksDuty]}
            else if jobs>0 && kind.category != 3 {result=[.freightDuty]}
        }
        for role in operatingRoles where !result.contains(role.duty) {result.append(role.duty)}
        if civic.count(.helipad)>0 {
            if result.contains(.medicalDuty) && !result.contains(.airAmbulance) {result.append(.airAmbulance)}
            if result.contains(.fireDuty) && !result.contains(.rescueAirDuty) {result.append(.rescueAirDuty)}
        }
        return result
    }
    func models(_ duty:FleetDuty)->[VehicleModel] {fleet?.enabled[duty] ?? duty.choices}
}
extension Town {
    var pool:FleetSelection {vehicles ?? FleetSelection()}
    func models(_ duty:FleetDuty,at lot:Lot?=nil)->[VehicleModel] {
        var result=pool.enabled[duty] ?? duty.choices
        if let local=lot?.fleet?.enabled[duty] {result=result.filter{local.contains($0)}}
        if duty == .airPatrol,let line=lot?.flightLine {result=result.filter{line.supports($0)}}
        return result
    }
    func choose(_ duty:FleetDuty,at site:Lot?=nil,seed:Int,allowFuel:Bool=true)->VehicleModel?{
        pool.select(duty,seed:seed,eligible:site?.fleet?.enabled[duty],allowFuel:allowFuel)
    }
}
extension CallKind {
    var duty:FleetDuty {
        switch self {
        case .paramedic:.medicalDuty
        case .airMedic:.airAmbulance
        case .fireEngine,.searchUnit:.fireDuty
        case .rescueAir,.airSuppression:.rescueAirDuty
        case .beatCar:.patrolDuty
        case .detaineeVan,.reentry:.courtDuty
        case .patrolFlight:.airPatrol
        case .postalPickup:.logisticsDuty
        case .mailRoute:.postDuty
        case .evacuate:.coachDuty
        case .plazaVan:.worksDuty
        default:.worksDuty
        }
    }
}
extension Move {
    func bodyModel(line:Line?,town:Town)->VehicleModel? {
        if let model {return model}
        let key=driver?.passengerID ?? driver?.id ?? 0
        if let a=driver?.assignment {
            return town.choose(a.duty,seed:key) ?? a.duty.choices.first
        }
        if line?.mode == .taxi {return town.choose(.taxiDuty,seed:key) ?? .estuary}
        if let body=line?.body.rollingStock {return body}
        switch kind {
        case 0:return .owner(key)
        case 1:return .boxTruck
        case 2:return .city12
        case 3:return .regionalEMU
        case 6:return .rescueRotor
        default:return nil
        }
    }
}
extension VehicleModel {
    var flyingRange:Float {
        switch self {
        case .patrolQuad:3760
        case .cargoQuad:2900
        case .airLift:12500
        case .attackRotor:21600
        case .suppressionLift:10600
        case .waterDrone:3180
        case .rescueRotor:24000
        default:.infinity
        }
    }
    func canDepart(_ weather:Environment,span:Float)->Bool {
        if !aerial {return true}
        if weather.state == .thunderstorm || weather.state == .blizzard {return false}
        let windLimit:Float=isRotor ? 23:isLift ? 18.5:self == .patrolQuad ? 13:self == .waterDrone ? 14:10.8
        return weather.velocity<=windLimit && span<=flyingRange*max(0.44,1-0.26*weather.wet-0.014*weather.velocity)
    }
    var airCruise:Float {
        switch self {
        case .patrolQuad:16.6
        case .cargoQuad:13.9
        case .airLift:44
        case .attackRotor:47
        case .suppressionLift:39
        case .waterDrone:18
        case .rescueRotor:49
        default:0
        }
    }
    var flightOverhead:Float {
        switch self {case .patrolQuad,.cargoQuad,.waterDrone:38;case .airLift,.suppressionLift:90;default:130}
    }
    func serviceCost(_ job:ServiceRun)->Int {
        let fixed:Float,rate:Float
        switch self {
        case .waterDrone:fixed=462;rate=4.8
        case .patrolQuad,.cargoQuad:fixed=319;rate=2.1
        case .airLift,.suppressionLift:fixed=4860;rate=23.5
        default:fixed=9700;rate=45
        }
        return Int(fixed+rate*job.seconds)
    }
}
