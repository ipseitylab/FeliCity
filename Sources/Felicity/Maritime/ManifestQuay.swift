import Foundation
import simd

/// Each unit belongs to one Shipment throughout. Loading a ship changes
/// custody, never the city's stock balance or the buyer's invoice.
enum SeaCustody:String,Codable,Sendable,CaseIterable {
    case toPort,quayside,yardLift,outboundHull,foreignQuay,inboundHull,landed,sailed
    var pending:Bool{
        switch self {case .quayside,.yardLift,.outboundHull,.foreignQuay,.inboundHull:true;default:false}
    }
}
struct SeaNote:Codable,Equatable,Sendable {
    let line:Int
    var stage:SeaCustody
    var offshore:Bool {stage.pending}
    func valid(source:Int,destination:Int)->Bool{
        guard (1..<1_000_000_000).contains(line) else{return false}
        switch stage {
        case .toPort,.quayside,.yardLift,.outboundHull,.sailed:return source>0 && destination==0
        case .foreignQuay,.inboundHull,.landed:return source==0 && destination>0
        }
    }
}
struct SeaCapacity:Sendable {
    let line:Int
    let hull:SeaHull
    var inbound,outbound:Int
}

extension TradeConditions {
    mutating func marineQuota(_ town:Town) {
        guard let harbor=town.harbor,!harbor.parts.isEmpty else{return}
        var backlog=[Int:SIMD2<Int>]()
        for cargo in town.exchange.incoming {
            guard let note=cargo.sea,note.stage != .landed,note.stage != .sailed else{continue}
            backlog[note.line,default:.zero][cargo.source==0 ? 0:1]+=cargo.amount
        }
        for gate in links where gate.mode == .seaLane {
            guard let site=gate.terminal,
                  harbor.parts.contains(where:{$0.port==site && $0.kind.hull?.freight==true}) else{continue}
            marine[gate.id]=[]
            for s in harbor.services where s.enabled && s.course.blocked==nil && s.hull.freight && harbor.owner(s.berth)==site {
                let mask=backlog[s.id,default:.zero],count=s.hull.load
                let reserve=SeaCapacity(line:s.id,hull:s.hull,inbound:s.backhaul ? max(0,2*count-mask.x):0,
                                        outbound:max(0,2*count-mask.y))
                marine[gate.id,default:[]].append(reserve)
            }
        }
    }
}
extension FreightQuota {
    func handles(_ item:Product,outward:Bool)->Bool {
        if let air {return item.flyable && air.contains{(outward ? $0.outbound:$0.inbound)>0}}
        return routes?.contains(where:{$0.hull.accepts(item) && (outward ? $0.outbound:$0.inbound)>0}) ?? true
    }
    mutating func book(_ item:Product,count:inout Int,outward:Bool)->SeaNote?{
        guard var available=routes else{return nil}
        let best=available.indices.filter{available[$0].hull.accepts(item)}.max{a,b in
            outward ? available[a].outbound<available[b].outbound:available[a].inbound<available[b].inbound
        }
        guard let i=best else{count=0;return nil}
        // The quota reserves two trips, but a single bill is indivisible.
        count=min(count,available[i].hull.load)
        if outward {count=min(count,available[i].outbound);available[i].outbound-=count}
        else{count=min(count,available[i].inbound);available[i].inbound-=count}
        routes=available
        return SeaNote(line:available[i].line,stage:outward ? .toPort:.foreignQuay)
    }
}

extension Commerce {
    mutating func seaManifest(_ id:Int,from:SeaCustody,to:SeaCustody,capacity:Int)->Int{
        var sum=0
        for i in incoming.indices {
            guard let note=incoming[i].sea,note.line==id,note.stage==from,
                  incoming[i].amount<=capacity-sum,incoming[i].status != .returning else{continue}
            incoming[i].sea?.stage=to;sum+=incoming[i].amount
            switch to{
            case .landed:
                incoming[i].state = .loading;incoming[i].progress=0
            case .sailed:
                incoming[i].state = .received;incoming[i].progress=1
            default:break
            }
            if sum==capacity {break}
        }
        return sum
    }
    /// Match the manifest's first-fit order without moving any stock.
    func readyCargo(_ ship:Sailing)->(outbound:Int,inbound:Int) {
        var out=ship.payload,back=0
        for f in incoming {
            guard let note=f.sea,note.line==ship.id,f.status != .returning else{continue}
            switch note.stage {
            case .quayside where out+f.amount<=ship.hull.load:out+=f.amount
            case .foreignQuay where back+f.amount<=ship.hull.load:back+=f.amount
            default:break
            }
        }
        return (out,back)
    }
}
