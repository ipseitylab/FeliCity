import Foundation
import simd
import FelicityContracts

enum Product:String,Codable,CaseIterable,Sendable {
  case grain,livestock,vegetables,cotton,timber,coal,ore,oil,stone,fish
  case petrochemical,plastic,metal,steel,paper,concrete,lumber,minerals,textiles,chemicals
  case food,snacks,beverage,furniture,electronics,vehicle,medicine,software,media,rooms,connectivity,banking,recreation
  // Append to keep the legacy production mix and freight indices stable.
  case flour,bread,preparedMeals,autoParts,batteryPack,microchip,electricCar,smartphone,autoService
  case silicaWafer,logicDie,dramChip,nandChip,computeModule,displayPanel,opticalSensor,vehicleControl,airframe,flightElectronics,orbitalSatellite,launchVehicle,launchService,novelDrug,biologicDrug,medicalDevice,hullBlock,marineDrive,marineSystems,merchantShip,chipIP
  case researchService,dataService,aiService,consulting,marketData,creativeIP,researchReport,policyAdvice,soundtrack,interactiveArt
  case gpuDesign,gpuBoard,cloudCompute,foundationModel,mobileSettlement
  var professional:Bool {index>=Product.chipIP.index}
  var industrialOnly:Bool {index>=Product.silicaWafer.index || self == .microchip || self == .batteryPack || self == .autoParts}
  var fixedSite:Bool {self == .merchantShip || self == .launchService}
  var ingredient:[Product] {
    switch self {
    case .petrochemical:return [.oil]
    case .plastic,.chemicals:return [.petrochemical]
    case .metal:return [.ore]
    case .steel:return [.metal,.coal]
    case .paper,.lumber:return [.timber]
    case .concrete:return [.stone,.minerals]
    case .minerals:return [.stone]
    case .textiles:return [.cotton]
    case .food:return [.grain,.livestock]
    case .snacks:return [.vegetables,.fish]
    case .beverage:return [.grain]
    case .furniture:return [.lumber,.textiles]
    case .electronics:return [.metal,.plastic]
    case .vehicle:return [.steel,.electronics]
    case .flour:return [.grain]
    case .bread:return [.flour]
    case .preparedMeals:return [.vegetables,.livestock,.flour]
    case .autoParts:return [.steel,.plastic]
    case .batteryPack:return [.metal,.chemicals]
    case .microchip:return [.logicDie,.metal]
    case .silicaWafer:return [.minerals,.chemicals]
    case .logicDie:return [.silicaWafer,.chipIP]
    case .researchService:return []
    case .gpuDesign:return [.researchService]
    case .gpuBoard:return [.gpuDesign,.computeModule]
    case .cloudCompute:return [.gpuBoard,.connectivity]
    case .foundationModel:return [.cloudCompute,.dataService]
    case .mobileSettlement:return [.banking,.connectivity]
    case .dataService:return [.software,.cloudCompute]
    case .aiService:return [.foundationModel,.software]
    case .consulting:return [.researchService]
    case .marketData:return [.dataService]
    case .creativeIP:return [.software]
    case .researchReport:return [.consulting,.marketData]
    case .policyAdvice:return [.researchReport]
    case .soundtrack:return [.creativeIP]
    case .interactiveArt:return [.creativeIP,.soundtrack,.aiService]
    case .chipIP:return []
    case .dramChip:return [.silicaWafer,.chemicals]
    case .nandChip:return [.silicaWafer,.chemicals]
    case .computeModule:return [.microchip,.dramChip]
    case .displayPanel:return [.minerals,.chemicals,.electronics]
    case .opticalSensor:return [.silicaWafer,.electronics]
    case .vehicleControl:return [.microchip,.electronics,.opticalSensor]
    case .airframe:return [.metal,.steel]
    case .flightElectronics:return [.computeModule,.electronics]
    case .orbitalSatellite:return [.flightElectronics,.opticalSensor,.nandChip]
    case .launchVehicle:return [.airframe,.flightElectronics]
    case .launchService:return [.launchVehicle,.orbitalSatellite]
    case .novelDrug:return [.medicine,.chemicals]
    case .biologicDrug:return [.medicine,.plastic]
    case .medicalDevice:return [.electronics,.opticalSensor,.plastic]
    case .hullBlock:return [.steel]
    case .marineDrive:return [.steel,.metal]
    case .marineSystems:return [.electronics,.plastic]
    case .merchantShip:return [.hullBlock,.marineDrive,.marineSystems]
    case .electricCar:return [.autoParts,.batteryPack,.vehicleControl]
    case .smartphone:return [.computeModule,.nandChip,.displayPanel,.opticalSensor,.batteryPack]
    case .autoService:return [.autoParts]
    case .medicine:return [.chemicals,.plastic]
    case .media:return [.paper,.software]
    case .rooms:return [.food,.textiles]
    case .recreation:return [.food]
    default:return []
    }
  }
  private static let indices=Dictionary(uniqueKeysWithValues:allCases.enumerated().map{($1,$0)})
  var index:Int {Self.indices[self]!}
  var digital:Bool {(professional && self != .gpuBoard) || self == .banking || self == .connectivity || self == .software || self == .media}
  var service:Bool {digital || self == .rooms || self == .recreation || self == .autoService || fixedSite}
  var value:Int64 {
    switch self {
    case .grain,.vegetables,.cotton,.stone,.timber:return 7900
    case .ore,.oil,.coal,.livestock,.fish:return 9200
    case .metal,.lumber,.paper,.minerals,.petrochemical,.textiles:return 15700
    case .plastic,.chemicals,.steel,.concrete:return 22600
    case .food,.snacks,.beverage:return 16800
    case .furniture:return 22800
    case .electronics,.medicine:return 27900
    case .vehicle:return 35600
    case .flour:return 12400
    case .bread:return 17800
    case .preparedMeals:return 19600
    case .autoParts:return 26800
    case .batteryPack:return 28900
    case .microchip:return 36200
    case .silicaWafer:return 27300
    case .logicDie:return 33400
    case .dramChip:return 35400
    case .nandChip:return 36200
    case .computeModule:return 45600
    case .displayPanel:return 32900
    case .opticalSensor:return 38100
    case .vehicleControl:return 43900
    case .airframe:return 37200
    case .flightElectronics:return 51300
    case .orbitalSatellite:return 68500
    case .launchVehicle:return 76200
    case .launchService:return 360000
    case .novelDrug:return 41600
    case .biologicDrug:return 45900
    case .medicalDevice:return 51400
    case .hullBlock:return 32300
    case .marineDrive:return 38300
    case .marineSystems:return 36700
    case .merchantShip:return 850000
    case .researchService:return 26300
    case .dataService:return 56400
    case .aiService:return 93700
    case .consulting:return 31600
    case .marketData:return 79600
    case .creativeIP:return 31700
    case .researchReport:return 76900
    case .policyAdvice:return 109000
    case .soundtrack:return 35300
    case .interactiveArt:return 81500
    case .gpuDesign:return 31800
    case .gpuBoard:return 57400
    case .cloudCompute:return 42700
    case .foundationModel:return 81500
    case .mobileSettlement:return 33700
    case .chipIP:return 28500
    case .smartphone:return 49200
    case .electricCar:return 42700
    case .autoService:return 30700
    // The service bundle includes both software licences and physical
    // publication. Its reference value must cover both inputs plus labour.
    case .media:return 31600
    case .software,.rooms,.banking,.connectivity,.recreation:return 15300
    }
  }
}
enum FreightState:String,Sendable,Codable {
    case loading,inMotion,hauling,held,received,returning
}
struct Shipment:Codable,Equatable,Sendable {
  let source:Int,destination:Int,amount:Int
  let item:Product
  let due:Int
  var serial:Int?
  var journey:HaulPath?
  var vehicle:Int?
  var state:FreightState?
  var created:Int?
  var waiting:Int?
  var secondsLeft:Float?
  var progress:Float?
  var invoice:Int64?
  var port:Int?
  var sea:SeaNote?
  var air:AirWaybill?
  // Old shipments already expensed their stock when dispatched.
  var sellerOwned:Bool?
  var prepaid:Bool {serial==nil}
  var status:FreightState {state ?? .inMotion}
  var valid:Bool {
    (0..<1_000_000_000).contains(source) && (0..<1_000_000_000).contains(destination)
        && (sellerOwned != true || (source>0 && !prepaid))
        && source != destination && (1...10000).contains(amount) && (0...51_000_000).contains(due)
        && (sea.map{port != nil && $0.valid(source:source,destination:destination)} ?? true)
        && (air.map{sea==nil && port != nil && item.flyable && $0.valid(source:source,destination:destination)} ?? true)
        && (serial ?? 1)>0 && (journey?.valid ?? true) && (0...1).contains(progress ?? 0)
        && (0...1e8).contains(secondsLeft ?? 0) && (0...1_000_000_000_000).contains(invoice ?? 0)
        && (0...1000).contains(waiting ?? 0)
  }
}
struct Commerce:Codable,Sendable,Equatable {
  var incoming=[Shipment]()
  var mined=0,imported=0,exported=0,consumed=0,loss=0
  var shipped=0
  var imports=true
  var produced=0
  var serial:Int?
  var changes:Int?
  var inDelivery:Int?
  var recovered:Int?
  // Unpaid owner distributions, in cents. Old saves had external owners.
  var dividendFund:Int64?
  var posted:BusinessAudit?
  var demand:DemandCurve?
  var quotes:[Product:Quotation]?
  var ramp:FreightPolicy?
  var customs:FreightPolicy {ramp ?? FreightPolicy()}
  var balance:Int {mined+imported-exported-consumed-loss+(changes ?? 0)+(recovered ?? 0)}
  var capacity:Int {16384}
  func stock(_ lots:[Lot])->Int {lots.reduce(0){$0+$1.stock.values.reduce(0,+)}+incoming.reduce(0){$0+$1.amount}+(inDelivery ?? 0)}
  mutating func accountEdit(prior:[Lot],now:[Lot]) {
    let delta=now.reduce(0){$0+$1.stock.values.reduce(0,+)}-prior.reduce(0){$0+$1.stock.values.reduce(0,+)}
    if delta != 0 {changes=(changes ?? 0)+delta}
  }
  func price(_ item:Product)->Int64 {quotes?[item]?.price ?? item.value}
  mutating func process(_ lots:inout [Lot],graph:StreetGraph,hour:Int) {
    let current=TradeConditions(hour:hour,graph:graph,lots:lots)
    _=clear(&lots,graph:graph,conditions:current)
  }
}
extension Town {
  mutating func loan(_ amount:Int64)throws{
    let (next,overflow)=debt.addingReportingOverflow(amount)
    guard !unlimited,!overflow,amount != .min,next>=0,(amount<0 || next<=creditLimit),
      amount>=0 || balance >= -amount else{throw Violation("funds")}
    var t=try treasury
    _=try t.close(population:population,revenue:max(0,amount),expenses:max(0,-amount),dailyEMA:ema,dailyCommitments:expenses)
    guard Self.cashRange.contains(t.cash) else{throw Violation("funds")}
    funds=t.encode();debt=next
  }
  // Shorter early steps give a small town a meaningful first decision.
  // The regular cadence resumes at point five, preserving earned points.
  static func pointThreshold(_ point:Int)->Int {
    if point<=0 {return 0}
    if point<=4 {return [100,400,1200,3000][point-1]}
    return min(point,Int.max/900)*900
  }
  var earnedPoints:Int {
    if xp>=4500 {return xp/900}
    return (1...4).last{xp>=Self.pointThreshold($0)} ?? 0
  }
  var nextPointXP:Int {Self.pointThreshold(earnedPoints+1)}
  var points:Int {max(0,earnedPoints-development.reduce(0){$0+(Research(rawValue:$1)?.points ?? 1)})}
}
extension Road {
  var construction:Int64 {
    let meters=zip(path,path.dropFirst()).reduce(Float(0)){$0+distance($1.0,$1.1)}
    let unit:Float=section.profile == .bridge ? 9.8:section.kind == .rail ? 7.4:section.profile == .quay ? 5.2:2.1
    var expense=meters*unit
    if let works,section.profile != .bridge {
      for span in works {
        let rate:Float=span.form == .bridge ? 9.8:15.4
        expense+=span.meters(path)*max(0,rate-unit)
      }
    }
    if let banks {
      for i in banks.indices where banks[i] != .natural {
        expense+=distance(path[i],path[i+1])*(banks[i] == .wall ? 2.7:1.55)
      }
    }
    for main in navigation ?? [] {
      expense+=main.width*main.form.premium*(1+main.designGap/140)
    }
    return Int64(expense*section.half*2*100)
  }
}
extension Plan {
  var upkeep:Int64 {roads.reduce(0){$0+($1.regionMaintained ? 0:$1.construction/600)}}
  func cost(from previous:Plan)->Int64{
    let old=Dictionary(uniqueKeysWithValues:previous.roads.map{($0.id,$0)})
    return roads.reduce(0){sum,r in
      guard let prior=old[r.id] else{return sum+r.construction}
      if prior==r{return sum}
      return sum+max(r.construction/5,r.construction-prior.construction)
    }
  }
}
