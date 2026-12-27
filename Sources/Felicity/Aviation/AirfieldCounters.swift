import Foundation
import simd

/// Only staffed, accessible buildings contribute. A pier adds capacity to
/// exactly one headhouse, and all airlines at that desk draw from one pool.
struct AirfieldCounters:Codable,Equatable,Sendable {
    var terminals=[Int:Int]()
    var checked=[Int:Int]()
    var freight:Set<Int>?
    var warehouses:[Int:Int]?
    var gates=[Int:Int]()
    var transfers=Set<Int>()
    var blocked=0
    var remote=0
    var runwayUse=[Int:Int]()
    var seats:Int {terminals.values.reduce(0,+)}
    var boarded:Int {checked.values.reduce(0,+)}
    var valid:Bool {
        terminals.count<=256 && gates.count<=Airfield.maxStands && runwayUse.count<=Airfield.maxPaving &&
        (freight?.count ?? 0)<=256 && freight?.allSatisfy{(1..<1_000_000_000).contains($0)} != false &&
        (warehouses?.count ?? 0)<=Airfield.maxStands &&
        warehouses?.allSatisfy{(1...1_000_000).contains($0.key) && freight?.contains($0.value)==true} != false &&
        (0...Airfield.maxAirlines).contains(blocked) && (0...100_000).contains(remote) &&
        terminals.allSatisfy{(1..<1_000_000_000).contains($0.key) && (0...250000).contains($0.value)} &&
        gates.allSatisfy{(1...1_000_000).contains($0.key) && terminals[$0.value] != nil} &&
        checked.allSatisfy{terminals[$0.key] != nil && $0.value>=0 && $0.value<=terminals[$0.key,default:0]} &&
        runwayUse.allSatisfy{(1...1_000_000).contains($0.key) && (0...Airfield.maxAirlines).contains($0.value)} &&
        transfers.isSubset(of:Set(terminals.keys))
    }
    func remaining(_ terminal:Int?)->Int {
        guard let t=terminal else{return 0}
        return max(0,terminals[t,default:0]-checked[t,default:0])
    }
    init(halls:[Lot],piers:[Lot],stops:[V2],stations:[Lot],stands:[Airside],cargo:[Lot]=[]) {
        if !cargo.isEmpty {
            freight=Set(cargo.map(\.id))
            var bays=[Int:Int]()
            for p in stands where p.kind.freight {
                let closest=cargo.min{distance_squared($0.center,p.b.plane)<distance_squared($1.center,p.b.plane)}
                bays[p.id]=closest?.id
            }
            warehouses=bays
        }
        guard !halls.isEmpty else{return}
        for hall in halls {
            let side=hall.wing?.unit == .hubTerminal
            let transfer=stops.contains{p in
                if Plot(hall).contains(p,extra:86) {return true}
                return stations.contains{distance($0.center,p)<106 && distance($0.center,hall.center)<360}
            }
            if transfer {transfers.insert(hall.id)}
            let service=clamp(hall.reliability,0.18,1)
            let counters:Float=side ? 1160:216
            terminals[hall.id]=max(1,Int(counters*service))
        }
        func closest(_ p:V2)->Lot {
            halls.min{
                let x=distance_squared($0.center,p),y=distance_squared($1.center,p)
                return x==y ? $0.id<$1.id:x<y
            }!
        }
        for pier in piers {
            let near=closest(pier.center)
            guard distance(pier.center,near.center)<720 else{continue}
            let n:Float=pier.wing?.unit == .hubGallery ? 354:76
            terminals[near.id,default:0]+=Int(n*clamp(pier.reliability,0.18,1))
        }
        for stand in stands where !stand.kind.freight {
            let p=stand.b.plane
            let hall=closest(p)
            if distance(hall.center,p)<900 {gates[stand.id]=hall.id}
        }
    }
}

extension Airfield {
    var cargoSites:Set<Int> {
        counters?.freight ?? Set([cargo].compactMap{$0})
    }
    func assignedTerminal(_ flight:AirService)->Int? {
        if flight.type.cargo {
            if let t=flight.terminalID {return cargoSites.contains(t) ? t:nil}
            return cargo
        }
        guard let dashboard=counters,!dashboard.terminals.isEmpty else {
            return (flight.terminalID ?? passenger)==passenger ? passenger:nil
        }
        if let t=flight.terminalID {return dashboard.terminals[t]==nil ? nil:t}
        let ids=dashboard.terminals.keys.sorted()
        return ids[max(0,flight.id-1)%ids.count]
    }

    mutating func prepare(_ active:[Lot],town:Town){
        let terminals=active.filter{$0.wing?.unit.headhouse==true}
        let galleries=active.filter{$0.wing?.unit.concourse==true}
        let stations=active.filter{$0.wing?.unit == .railLink}
        let stops=town.lines.filter{$0.mode != .airline && $0.dispatches != nil}.flatMap(\.stops)
        tower=active.contains{$0.wing?.unit == .airControl}
        hangar=active.contains{$0.wing?.unit == .hangarBay}
        hotel=active.contains{$0.wing?.unit == .layoverHotel}
        station=stations.first?.id;passenger=terminals.first?.id
        let depots=active.filter{$0.wing?.unit == .cargoTerminal}
        cargo=depots.first?.id
        let metrics=AirfieldCounters(halls:terminals,piers:galleries,stops:stops,stations:stations,stands:stands,cargo:depots)
        counters=metrics
        integrated = !metrics.transfers.isEmpty
        let traffic=movements
        level=ready ? 1+(hangar && traffic>=3 ? 1:0)+(integrated && traffic>=10 ? 1:0)+(!galleries.isEmpty && traffic>=24 ? 1:0)+(hotel && traffic>=48 ? 1:0):1
    }
}
