import Foundation
import simd

/// Counts physical endpoints, not gateway registrations or people. All
/// categories are disjoint, so the same meter can sum a whole city.
struct EquipmentMeter:Codable,Sendable,Equatable {
    var home=0,building=0,wired=0,wireless=0
    var installed:Int {home+building}
    var online:Int {wired+wireless}
    var valid:Bool {
        [home,building,wired,wireless].allSatisfy{(0...1_000_000_000).contains($0)} && online<=installed
    }
    mutating func add(_ other:Self) {
        home+=other.home;building+=other.building
        wired+=other.wired;wireless+=other.wireless
    }
    static func inventory(_ l:Lot)->Self {
        // Housing capacity is measured in people. Budget one lock and
        // one meter per dwelling, plus controls in occupied homes.
        let dwellings=(l.housing+2)/3,occupied=(l.residents+2)/3
        let controls=dwellings*2+occupied*3
        let interval=l.kind == .works || l.industry == .cloudDistrict ? 4:12
        let plant=2+(l.jobs+interval-1)/interval+(dwellings+19)/20
        return Self(home:controls,building:plant)
    }
}

struct RadioAccess:Codable,Sendable,Equatable {
    var serving=0
    var handsets:Int?
    var equipment:EquipmentMeter?
    var gatewaySite:Int?
    var speech:Float=0,connections:Float=0,throughput:Float=0
    var valid:Bool {
        equipment?.valid != false && (0...1_000_000_000).contains(handsets ?? 0)
          && (0..<1_000_000_000).contains(gatewaySite ?? 0) && (0..<1_000_000_000).contains(serving) && (0...1).contains(speech) && (0...1).contains(connections)
          && (0...2000).contains(throughput)
    }
}
/// City counts are handset demand. A station counts only granted slots,
/// including a separate voice registration when the data carrier has none.
struct MobileCounts:Codable,Sendable,Equatable {
    var street=0,platform=0,onboard=0,audience=0
    var total:Int {street+platform+onboard+audience}
    var valid:Bool {[street,platform,onboard,audience].allSatisfy{(0...1_000_000_000).contains($0)}}
    mutating func add(_ n:Int,_ group:PhoneGroup) {
        switch group {
        case .stationary:break
        case .street:street+=n
        case .platform:platform+=n
        case .passengers:onboard+=n
        case .audience:audience+=n
        }
    }
}

struct StationMeter:Codable,Sendable,Equatable {
    enum Failure:String,Codable,Sendable {
        case cellNoPower,cellNoFibre,cellFlood,cellStopped
    }
    var failure:Failure?
    var mobile:MobileCounts?
    var demandKbps:Int?,budgetKbps:Int?
    var busyData:Bool {(demandKbps ?? 0)>(budgetKbps ?? 0)}
    var congested:Bool {limit>0 && (registered>=limit || busyData || backhaul<0.86)}
    var clients=0,limit=0,requests=0
    var gateways:Int?
    var registered:Int {clients+(gateways ?? 0)}
    var diagnosis:String? {
        if let failure {return failure.rawValue}
        guard limit>0 else{return nil}
        if backhaul==0 {return "cellUpstream"}
        if registered==limit {return "cellSaturation"}
        if busyData {return "cellBusyData"}
        if registered==0 {return "cellIdle"}
        if backhaul<0.86 {return "cellBottleneck"}
        return nil
    }
    var backhaul:Float=0,coverage:Float=0,rate:Float=0
    var valid:Bool {
        mobile?.valid != false && (mobile?.total ?? 0)<=clients
          && (0...100_000_000_000).contains(demandKbps ?? 0) && (0...100_000_000_000).contains(budgetKbps ?? 0)
          && (0...1_000_000).contains(limit) && (0...limit).contains(clients) && (0...limit).contains(gateways ?? 0)
          && registered<=limit && (registered...1_000_000_000).contains(requests)
          && (0...1).contains(backhaul) && (0...1).contains(coverage) && (0...2000).contains(rate)
    }
}
struct Connectivity:Codable,Sendable,Equatable {
    // Keep the cellular call and speed denominators handset-only.
    var equipment:EquipmentMeter?
    var mobile:MobileCounts?
    var sampledSecond:Int?
    var devices=0,speech=0,online=0
    var onlineTotal:Int {online+(equipment?.online ?? 0)}
    var capacity=0,stations=0,saturated=0
    var megabits:Float=0
    var callFraction:Float {Float(speech)/Float(max(1,devices))}
    var dataFraction:Float {Float(online)/Float(max(1,devices))}
    var valid:Bool {
        mobile?.valid != false && (mobile?.total ?? 0)<=devices && (0...3599).contains(sampledSecond ?? 0)
        && equipment?.valid != false && (0...1_000_000_000).contains(devices) && (0...devices).contains(speech) && (0...devices).contains(online)
        && (0...65536).contains(stations) && (0...stations).contains(saturated) &&
        (0...100_000_000_000).contains(capacity) && (0...2000).contains(megabits)
    }
}
