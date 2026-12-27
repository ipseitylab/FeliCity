import Foundation
import simd
import FelicityContracts

/// Length overall, beam, loaded draft, mast above water and cruise speed in SI.
enum SeaHull:String,Sendable,Codable,CaseIterable {
    case seineBoat,coastalFeeder,aggregateCarrier,vehicleShip,passengerCat,oceanCarrier
    var length:Float {
        switch self {case .seineBoat:17.8;case .coastalFeeder:75.6;case .aggregateCarrier:63;case .vehicleShip:70;case .passengerCat:24.5;case .oceanCarrier:294.7}
    }
    var beam:Float {
        switch self {case .seineBoat:5.6;case .coastalFeeder:14.8;case .aggregateCarrier:12.8;case .vehicleShip:16.6;case .passengerCat:8.42;case .oceanCarrier:42.8}
    }
    var draft:Float {
        switch self {case .seineBoat:1.12;case .coastalFeeder:3.45;case .aggregateCarrier:3.22;case .vehicleShip:3.14;case .passengerCat:1.31;case .oceanCarrier:12.5}
    }
    var mast:Float {
        switch self {case .seineBoat:8.5;case .coastalFeeder:19.2;case .aggregateCarrier:15.3;case .vehicleShip:19.8;case .passengerCat:8.1;case .oceanCarrier:52.4}
    }
    var speed:Float {
        switch self {case .seineBoat:6.9;case .coastalFeeder:9.4;case .aggregateCarrier:7.9;case .vehicleShip:10.4;case .passengerCat:12.8;case .oceanCarrier:12.3}
    }
    var load:Int {
        switch self {case .seineBoat:34;case .coastalFeeder:780;case .aggregateCarrier:1120;case .vehicleShip:560;case .passengerCat:124;case .oceanCarrier:7200}
    }
    var minimumDepth:Float {draft+max(0.26,draft*0.14)}
    var turn:Float {max(10,length*0.76)}
    var freight:Bool {self != .seineBoat && self != .passengerCat}
    var color:Int {
        switch self {case .seineBoat:0x216386;case .coastalFeeder:0x234566;case .aggregateCarrier:0x4b5f58;case .vehicleShip:0x1e577e;case .passengerCat:0x0e7189;case .oceanCarrier:0x1a4358}
    }
    func accepts(_ item:Product)->Bool{
        guard !item.service else{return false}
        switch self {
        case .aggregateCarrier:return item.index<10 && item != .fish && item != .livestock && item != .vegetables || [.steel,.concrete,.minerals,.lumber].contains(item)
        case .vehicleShip:return [.vehicle,.electricCar,.autoParts,.furniture,.electronics,.smartphone,.textiles,.livestock,.medicine,.food].contains(item)
        case .coastalFeeder,.oceanCarrier:return item != .oil && item != .vehicle && item != .electricCar
        default:return false
        }
    }
}

enum WharfKind:String,Codable,CaseIterable,Sendable {
    case fishingDock,netFarm,coldStore,boxBerth,bulkBerth,autoRamp,repairDock,railGantry,seaWall,armourMole,publicPier,harborLight,oceanTerminal
    var hull:SeaHull?{
        switch self {
        case .fishingDock:.seineBoat
        case .boxBerth:.coastalFeeder
        case .oceanTerminal:.oceanCarrier
        case .bulkBerth:.aggregateCarrier
        case .autoRamp:.vehicleShip
        default:nil
        }
    }
    var icon:String{
        switch self {
        case .fishingDock:"fish.fill"
        case .netFarm:"water.waves"
        case .coldStore:"snowflake"
        case .boxBerth:"shippingbox.fill"
        case .oceanTerminal:"shippingbox.and.arrow.backward.fill"
        case .bulkBerth:"mountain.2.fill"
        case .autoRamp:"car.ferry.fill"
        case .repairDock:"wrench.and.screwdriver.fill"
        case .railGantry:"tram.fill"
        case .seaWall:"rectangle.split.3x1.fill"
        case .armourMole:"shield.lefthalf.filled"
        case .publicPier:"figure.walk"
        case .harborLight:"light.beacon.max.fill"
        }
    }
    /// Local x points down the platform from its landward root, z across it.
    var size:V2{
        switch self{
        case .fishingDock:V2(36,12)
        case .netFarm:V2(45,28)
        case .coldStore:V2(39,21)
        case .boxBerth:V2(92,38)
        case .oceanTerminal:V2(949,2350)
        case .bulkBerth:V2(72,29)
        case .autoRamp:V2(77,32)
        case .repairDock:V2(89,32)
        case .railGantry:V2(61,23)
        case .seaWall:V2(40,5.6)
        case .armourMole:V2(52,12)
        case .publicPier:V2(38,7.2)
        case .harborLight:V2(11,11)
        }
    }
    var offshore:Bool {self == .armourMole || self == .harborLight || self == .netFarm}
    var onLand:Bool {self == .railGantry || self == .coldStore}
    var cost:Int64 {
        if self == .oceanTerminal {return 11_760_000_000}
        return Int64(size.x*size.y*(hull != nil ? 4680:onLand ? 3290:1950))
    }
    var maintenance:Int64 {max(110,cost/1750)}
}

struct Wharf:Codable,Equatable,Sendable,Identifiable {
    let id,port:Int
    let kind:WharfKind
    let origin:V3
    let axis:V2
    var stock:Float=0
    var center:V2 {origin.plane+axis*(0.5*kind.size.x)}
    var edge:V2 {origin.plane+axis*kind.size.x}
    var slots:Int {kind == .oceanTerminal ? 7:1}
    var start:V2 {start(0)}
    func offset(_ slot:Int)->Float {kind.size.y*((Float(slot)+0.5)/Float(slots)-0.5)}
    func start(_ slot:Int)->V2 {edge+axis*((kind.hull?.length ?? 10)*0.53+2.4)+perp(axis)*offset(slot)}
    func apron(_ slot:Int)->V2 {edge+perp(axis)*offset(slot)}
    var plot:Plot {Plot(center:center,axis:axis,half:kind.size*0.5)}
    var valid:Bool {
        (1..<1_000_000_000).contains(id) && (1..<1_000_000_000).contains(port)
        && abs(origin.y)<1000 && WorldScale.contains(origin.plane)
        && WorldScale.contains(edge) && abs(length_squared(axis)-1)<0.001
        && (0...1000).contains(stock)
    }
}

enum MarineIssue:String,Sendable,Codable {
    case gatheringCargo,shallowChannel,channelBlocked,channelBridge,shipWeather,spanHold,portIdle,berthFull,portCongested,fishRest,shipRepair,terminalWorking,terminalPower
}

struct FishGround:Codable,Equatable,Sendable {
    let center:V2
    var biomass:Float=194
    var valid:Bool {WorldScale.contains(center) && (0...300).contains(biomass)}
}

enum SeaStage:String,Codable,Sendable {
    case alongside,sailingOut,seaWork,sailingIn
}

struct Sailing:Sendable,Codable,Equatable,Identifiable {
    let id:Int
    let berth:Int
    let hull:SeaHull
    var course:ShippingLane
    var enabled=true
    var backhaul=true
    var interval=32
    /// Optional for existing cities. Stop accepting bookings with enabled,
    /// but honour every load already assigned to this hull.
    var loadTarget:Int?
    var targetPercent:Int {loadTarget ?? 0}
    static let consolidationWindow:Float=60
    func departureDelay(_ efficiency:Float)->Float {Float(interval)/max(0.19,efficiency)}
    var stage:SeaStage = .alongside
    var hold:MarineIssue?
    var distance:Float=0
    var speed:Float=0
    var elapsed:Float=0
    var level:Float=0
    var payload=0
    var condition:Float=1
    var voyages=0,discharged=0,loaded=0
    var previous:V3?
    var deliveredHere=false
    var socket:Int?
    var apron,handling:Float?
    var lifts:[ContainerLift]?
    var bay:Int {socket ?? 0}
    var routeID:Int {id}
    var atSea:Bool {stage != .alongside}
    var position:V2 {course.at(distance)}
    var direction:V2 {
        let line=course.heading(distance)
        switch stage {
        case .sailingOut:return line
        case .sailingIn:return -line
        case .alongside,.seaWork:
            let dock=stage == .alongside
            let span=dock ? min(Float(interval)*0.8,11):(hull == .seineBoat ? 9:14)
            let angle=Float.pi*smooth(clamp(elapsed/span,0,1))
            let base=dock ? -line:line
            return base*cos(angle)+perp(base)*sin(angle)
        }
    }
    var valid:Bool {
        (1..<1_000_000_000).contains(id) && berth>0 && (0..<7).contains(bay) && (lifts?.count ?? 0)<=6 && lifts?.allSatisfy(\.valid) != false && (0...100).contains(targetPercent) && (10...600).contains(interval) && course.valid && hull != .passengerCat
        && (0...course.length+0.02).contains(distance) && (0...22).contains(speed) && (0...100000).contains(elapsed)
        && abs(level)<1000 && (0...hull.load).contains(payload) && (0...1).contains(condition)
        && [voyages,discharged,loaded].allSatisfy{(0...1_000_000_000_000).contains($0)}
        && (previous.map{abs($0.x)<17000 && abs($0.y)<17000 && abs($0.z)<17000} ?? true)
    }
}

struct HarborBooks:Codable,Equatable,Sendable {
    var landings=0,farmHarvest=0,imported=0,exported=0,railFreight=0,repairs=0,spoilage=0,autoBoxes=0
    var fees:Int64=0,upkeep:Int64=0
    var lastFees:Int64=0,lastUpkeep:Int64=0
    var valid:Bool {
        [landings,farmHarvest,imported,exported,railFreight,repairs,spoilage,autoBoxes].allSatisfy{(0...1_000_000_000_000).contains($0)}
        && [fees,upkeep,lastFees,lastUpkeep].allSatisfy{(0...300_000_000_000_000_000).contains($0)}
    }
}
struct Harbor:Codable,Sendable,Equatable {
    static let maxWharves=256,maxSailings=64,maxSpans=48
    var serial=1
    var parts=[Wharf]()
    var services=[Sailing]()
    var bridges=[OpeningBridge]()
    var grounds=[FishGround]()
    var records=HarborBooks()
    var unpostedFees:Int64=0
    var unpostedCosts:Int64=0
    var maintenanceRemainder:Int64=0
    var valid:Bool{
        guard (1..<1_000_000_000).contains(serial),parts.count<=Self.maxWharves,services.count<=Self.maxSailings,
              bridges.count<=Self.maxSpans,grounds.count<=Self.maxWharves,records.valid,
              (0..<24).contains(maintenanceRemainder),(0...1_000_000_000_000).contains(unpostedCosts),(0...1_000_000_000_000).contains(unpostedFees),
              grounds.allSatisfy(\.valid),parts.allSatisfy(\.valid),services.allSatisfy(\.valid),bridges.allSatisfy(\.valid),
              Set(parts.map(\.id)+services.map(\.id)).count==parts.count+services.count,
              Set(services.map{($0.berth &* 8) &+ $0.bay}).count==services.count,Set(bridges.map(\.id)).count==bridges.count,
              parts.allSatisfy({$0.id<serial}) else{return false}
        return services.allSatisfy{s in s.id<serial && parts.contains{$0.id==s.berth && $0.kind.hull==s.hull &&
            s.bay<$0.slots && distance_squared($0.start(s.bay),s.course.points[0])<0.1}}
    }
    var empty:Bool {parts.isEmpty && services.isEmpty && bridges.isEmpty}
    func owner(_ berth:Int)->Int? {parts.first{$0.id==berth}?.port}
    func has(_ type:WharfKind,at port:Int)->Bool{parts.contains{$0.port==port && $0.kind==type}}
    func span(_ road:Int)->OpeningBridge? {bridges.first{$0.id==road}}
}
extension Town {
    var waterfront:Harbor {harbor ?? Harbor()}
}
