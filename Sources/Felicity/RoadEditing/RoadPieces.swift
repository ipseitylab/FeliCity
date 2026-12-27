import simd
import Foundation
import FelicityContracts

/// Length of the public right of way at each map boundary, independent of
/// the number of samples. The rest of the approach belongs to the player.
struct BorderReserve:Codable,Equatable,Sendable {
    var head:Float=0
    var tail:Float=0
    func valid(_ r:Road)->Bool {
        head>=0 && tail>=0 && head+tail>0 && head+tail<=Chainage(r.path).length+0.03 && r.section.canServeBorder
    }
    func overlaps(_ range:RoadRange,length:Float)->Bool {
        range.from<head-0.01 || range.to>length-tail+0.01
    }
    func slice(_ range:RoadRange,length:Float)->Self? {
        let a=clamp(head-range.from,0,range.length)
        let b=clamp(tail-length+range.to,0,range.length)
        if a+b<0.01 {return nil}
        return Self(head:a,tail:b)
    }
}
extension Section {
    var canServeBorder:Bool {
        kind != .rail && (0..<count).contains{role($0) == .drive}
    }
    mutating func keepStructure(of s:Section) {
        profile=s.profile;elevation=s.elevation;water=s.water
        stacking=s.stacking;crossDesign=s.crossDesign
    }
}
extension Chainage {
    func spatialDistance(at station:Float)->Float {
        let k=index(station)
        var sum=distance(path[k],point(station))
        for i in 0..<k {sum+=distance(path[i],path[i+1])}
        return sum
    }
}
extension Road {
    /// A whole-road demolition removes the regional pavement up to the
    /// boundary reserve. Keep the actual point of entry and its trade ID.
    func removableApproach(_ axis:Chainage)->RoadRange? {
        guard regionMaintained,let border,axis.length-border.head-border.tail>=5 else{return nil}
        return RoadRange(id,border.head,axis.length-border.tail)
    }

    func part(_ range:RoadRange,_ axis:Chainage,id:Int)throws->Road {
        guard !ring,connector==nil else{throw Violation("rangeWholeStructure")}
        var result=self
        result.id=id;result.path=range.line(axis)
        let line=Chainage(result.path)
        result.border=border?.slice(range,length:axis.length)
        if banks != nil {
            result.banks=(0..<line.path.count-1).map{i in
                let mid=range.from+(line.stations[i]+line.stations[i+1])*0.5
                return bank(axis.index(mid))
            }
        }
        let orders=(orders ?? []).compactMap{value -> SectionOrder? in
            if let bounds=value.span {
                guard let part=bounds.slice(range,length:axis.length) else{return nil}
                var order=value;order.span=part;order.station=part.center
                return order
            }
            let pos=value.station*axis.length
            guard range.covers(pos),pos<range.to || range.to==axis.length else{return nil}
            var order=value;order.station=clamp((pos-range.from)/range.length,0,1)
            return order
        }
        result.orders=orders.isEmpty ? nil:orders
        var breaks=[MedianOpening]()
        for var opening in openings ?? [] {
            guard range.covers(opening.station) else{continue}
            opening.station-=range.from
            guard min(opening.station,range.length-opening.station)>=opening.width*0.5+8 else{throw Violation("rangeMedian")}
            breaks.append(opening)
        }
        result.openings=breaks.isEmpty ? nil:breaks
        if works != nil {
            var spans=[CivilSpan]()
            for i in 0..<line.path.count-1 {
                let mid=range.from+(line.stations[i]+line.stations[i+1])/2
                guard let form=span(at:axis.index(mid)) else{continue}
                if let last=spans.last,last.form==form,last.end==i {spans[spans.count-1].end+=1}
                else{spans.append(CivilSpan(form:form,start:i,end:i+1))}
            }
            result.works=spans
        }
        var fairways=[FairwaySpan]()
        for n in navigation ?? [] {
            let a=axis.stations[n.from],b=axis.stations[n.to]
            guard a<range.to-0.01,b>range.from+0.01 else{continue}
            guard range.covers(a),range.covers(b) else{throw Violation("rangeWholeStructure")}
            let from=Int(line.position(a-range.from).rounded()),to=Int(line.position(b-range.from).rounded())
            fairways.append(FairwaySpan(form:n.form,from:from,to:to,stage:n.stage,width:n.width,designGap:n.designGap,served:n.served))
        }
        result.navigation=fairways.isEmpty ? nil:fairways
        return result
    }
}

/// A cut keeps the original ID on the segment that carries any existing
/// ramp sockets. A shared taper cannot be divided by a new junction.
struct RoadDivision:Sendable {
    let source:Int
    var pieces=[Piece]()
    struct Piece:Sendable {
        let id:Int,limits:RoadRange,from,to:Float
    }
    func piece(at station:Float,along:Int)->Piece? {
        pieces.first{item in
            let s=station+Float(along)*0.05
            return item.limits.covers(s)
        }
    }
    func update(_ settings:JunctionSettings,_ axis:Chainage)->JunctionSettings? {
        guard settings.roads.contains(source) else{return settings}
        let pos=axis.closest(settings.anchor.plane)
        func arm(_ a:ArmID)->ArmID? {
            if a.road != source {return a}
            return piece(at:pos,along:a.along).map{ArmID(road:$0.id,along:a.along)}
        }
        func end(_ lane:LaneEnd)->LaneEnd? {arm(lane.arm)?.end(lane.lane)}
        var value=settings
        var roads=Set(value.roads.filter{$0 != source})
        for sign in [-1,1] {if let p=piece(at:pos,along:sign){roads.insert(p.id)}}
        if roads.count<2 {return nil}
        value.roads=roads.sorted()
        value.approaches=settings.approaches.compactMap{old in
            guard let id=arm(old.id) else{return nil}
            var item=old;item.id=id;return item
        }
        value.movements=settings.movements.compactMap{old in
            guard let id=end(old.source) else{return nil}
            var item=old;item.source=id;item.explicit=old.explicit?.compactMap(end);return item
        }
        value.signalArms=settings.signalArms?.compactMap(arm)
        if var signal=settings.signal {
            signal.timedRightArms=signal.timedRightArms?.compactMap(arm)
            for i in signal.phases.indices {
                signal.phases[i].heads=signal.phases[i].heads.compactMap{old in
                    guard let id=arm(old.arm) else{return nil}
                    var head=old;head.arm=id;return head
                }
            }
            value.signal=signal
        }
        return value
    }
}

struct RoadAmendment:Sendable {
    var removed=[[V3]]()
    var installed=Set<Int>()
    var cost:Int64=0
    var divisions=[RoadDivision]()
    var remaps=[Int:LaneRemap]()
    // Only rebind references owned by this edit. Dispatched vehicles, line
    // statistics and foreign demand can continue to evolve until undo.
    struct CallPatch:Sendable {
        let id:Int,before:[BusCall],after:[BusCall]?
    }
    var stops=[CallPatch]()
    var gates=[Int:(Int,Int)]()
    var before=[Int:Control](),after=[Int:Control]()
    mutating func record(_ town:Town) {
        let byID=Dictionary(uniqueKeysWithValues:divisions.map{($0.source,$0)})
        for (id,rule) in town.rules {
            if let change=byID[id] {
                before[id]=rule
                for target in change.pieces {after[target.id]=rule}
            }else if remaps[id] != nil || !rule.blockedTurns.isDisjoint(with:byID.keys) {
                before[id]=rule;after[id]=rule
            }
        }
        for (id,var rule) in after {
            if let mapping=remaps[id],let directed=rule.directed {
                var next=[Int:Int]()
                for (key,sign) in directed {
                    if let i=mapping.pairs[key] {next[i]=sign}
                }
                rule.directed=next.isEmpty ? nil:next
            }
            for d in divisions where rule.blockedTurns.remove(d.source) != nil {
                rule.blockedTurns.formUnion(d.pieces.map(\.id))
            }
            after[id]=rule
        }
        for g in town.gateways ?? [] {
            guard let d=byID[g.road],let next=g.far ? d.pieces.last:d.pieces.first else{continue}
            if g.road != next.id {gates[g.id]=(g.road,next.id)}
        }
        for line in town.lines {
            guard let calls=line.callsAt,calls.contains(where:{byID[$0.road] != nil}) else{continue}
            let mapped=calls.map{call -> BusCall in
                guard let d=byID[call.road],call.problem != .postRemoved else{return call}
                guard let target=d.pieces.first(where:{call.station>=$0.from-0.005 && call.station<=$0.to+0.005}) else{
                    var orphan=call
                    orphan.problem = .postRemoved
                    return orphan
                }
                return BusCall(road:target.id,station:max(0,call.station-target.from),forward:call.forward)
            }
            stops.append(CallPatch(id:line.id,before:calls,after:mapped))
        }
    }
    func apply(to town:inout Town,reverse:Bool=false) {
        for id in Set(before.keys).union(after.keys) {town.rules[id]=reverse ? before[id]:after[id]}
        if var links=town.gateways {
            for i in links.indices {
                if let patch=gates[links[i].id] {links[i].road=reverse ? patch.0:patch.1}
            }
            town.gateways=links
        }
        for p in stops {
            if let i=town.lines.firstIndex(where:{$0.id==p.id}) {town.lines[i].callsAt=reverse ? p.before:p.after}
        }
    }
}
