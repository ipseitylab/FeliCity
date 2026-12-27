import Foundation
import simd
import FelicityContracts

enum StackMode:String,CaseIterable,Codable,Sendable {
    case interchange,viaduct,independent
}
struct ColumnReservation:Codable,Equatable,Sendable {
    var decks:[Int]
    var before:Section
    var installed:[Strip]
}
struct StackRamp:Codable,Equatable,Sendable {
    let lower,upper:Int
    var lowAt,highAt:Float
    let sign,alignment:Int
    let climbing:Bool
    var edge:Float=0
    var taper:Float=0
    var shelter:Float=0
    var upperEdge:Float?
    var upperShelter:Float?
    var adjusted=false
    var bend:TransferCurve?
    var diamond:Bool {bend?.form == .diamondRamp}
    var singlePoint:Bool {diamond && bend?.ground==lowAt}
    var upperSign:Int {sign*alignment}
    var away:Int {climbing ? sign:-sign}
    var start:Int {climbing ? lower:upper}
    var end:Int {climbing ? upper:lower}
    func touches(_ id:Int)->Bool {lower==id || upper==id}
    func similar(_ other:Self)->Bool {
        lower==other.lower && upper==other.upper && sign==other.sign && climbing==other.climbing && alignment==other.alignment && bend?.form==other.bend?.form
    }
    var valid:Bool {
        (bend?.valid ?? true) && (sign == -1 || sign==1) && (alignment == -1 || alignment==1) && lower != upper
        && (0...100_000).contains(lowAt) && (0...100_000).contains(highAt) && (0...140).contains(edge)
        && (16...240).contains(taper) && (0...2500).contains(shelter)
        && (0...140).contains(upperEdge ?? 0) && (0...2500).contains(upperShelter ?? 0)
    }
}

extension Road {
    var deckCandidate:Bool {
        !ring && connector==nil && section.kind != .rail && section.kind != .slip
        && section.stacking != .independent && section.profile != .tunnel
    }
    mutating func reserve(for deck:Int)throws {
        var record=reservation ?? ColumnReservation(decks:[],before:section,installed:[])
        if !record.decks.contains(deck) {record.decks.append(deck);record.decks.sort()}
        if record.installed != section.parts {record.before=section}
        var s=section
        s.openStrips()
        var p=s.parts!
        if !p.contains(where:{$0.kind == .pierReserve}) {
            let lanes=p.indices.filter{p[$0].kind == .drive}
            guard lanes.count>=2 else{return}
            var right=lanes[lanes.count/2],left=lanes[lanes.count/2-1]
            if let last=lanes.last(where:{p[$0].direction<0}),let first=lanes.first(where:{p[$0].direction>0}),first>last {
                left=last;right=first
            }
            let old=left+1..<right
            let slot=old.filter{p[$0].kind == .green || p[$0].kind == .shoulder}.max{p[$0].width<p[$1].width}
            if let slot {
                p[slot]=Strip(.pierReserve,width:max(p[slot].width,4.6))
            }else{p.insert(Strip(.pierReserve),at:right)}
            s.parts=p
            guard s.valid else{throw Violation("stackReserve")}
        }
        record.installed=p;reservation=record;section=s
    }
    mutating func release(deck:Int) {
        guard var value=reservation,value.decks.contains(deck) else{return}
        value.decks.removeAll{$0==deck}
        if !value.decks.isEmpty {reservation=value;return}
        if section.parts==value.installed {
            // Retain orders, posted limit and any intervening lane policy edits.
            let s=value.before
            section.parts=s.parts;section.median=s.median;section.walk=s.walk;section.way=s.way
        }
        reservation=nil
    }
}

extension Plan {
    func validateStacks()throws {
        let index=Dictionary(uniqueKeysWithValues:roads.map{($0.id,$0)})
        var axes=[Int:Float]()
        func extent(_ r:Road)->Float {
            if let len=axes[r.id] {return len}
            let len=Chainage(r.path).length;axes[r.id]=len;return len
        }
        for road in roads {
            if let orders=road.crossOrders {
                guard orders.count<=256,orders.allSatisfy({$0.valid && $0.under != road.id && index[$0.under] != nil})
                else{throw Violation("rampEnds")}
            }
            if let reserve=road.reservation {
                guard !reserve.decks.isEmpty,reserve.decks.count<=256,reserve.before.valid,
                    (1...8).contains(reserve.before.lanes),abs(reserve.before.elevation)<=60,
                    reserve.installed==road.section.parts,reserve.installed.contains(where:{$0.kind == .pierReserve}),
                    Set(reserve.decks).count==reserve.decks.count,
                    reserve.decks.allSatisfy({$0 != road.id && index[$0]?.deckCandidate==true})
                else{throw Violation("stackReserve")}
            }
            guard let r=road.connector else{continue}
            guard r.valid,road.section.kind == .slip,road.section.count==1,road.section.sign(0)==1,
                let a=index[r.lower],let b=index[r.upper],a.deckCandidate,b.deckCandidate,
                (r.lowAt<extent(a) || (r.singlePoint && r.lowAt==extent(a))),r.highAt<extent(b),!a.section.driveSide(r.sign).isEmpty,
                !b.section.driveSide(r.upperSign).isEmpty else{throw Violation("rampEnds")}
            if let t=r.bend {
                guard t.ground<=extent(a),t.deck<=extent(b) else{throw Violation("rampEnds")}
            }
        }
    }
    func levelHit(_ point:V2,elevation:Float,limit:Float)->Hit? {
        var hit:Hit?,score=Float.infinity
        for r in roads where abs(r.section.elevation-elevation)<1.51 && r.connector==nil {
            let rule=Chainage(r.path),m=rule.closest(point),p=rule.point(m)
            let cost=distance_squared(point,p.plane)
            if cost>=score || cost>limit*limit {continue}
            score=cost
            let k=rule.index(m)
            hit=Hit(road:r.id,i:k+1,t:rule.position(m)-Float(k),point:p,tangent:rule.tangent(m),dist:sqrt(cost))
        }
        return hit
    }
    func pickLevel(_ p:V2,_ s:Section,_ net:Network?)->Hit? {
        let first=net.map{$0.pickRoad(p,margin:7)} ?? nearest(p)
        guard let first,let r=roads.first(where:{$0.id==first.road}),r.connector==nil,
            abs(r.section.elevation-s.elevation)>1.5 else{return first}
        return levelHit(p,elevation:s.elevation,limit:first.dist+1.35) ?? first
    }
    mutating func eraseMember(_ id:Int) {
        roads.removeAll{$0.id==id || $0.connector?.touches(id)==true}
        for i in roads.indices {
            if let link=roads[i].collector,link.a.road==id || link.b.road==id {roads[i].collector=nil}
            if roads[i].reservation != nil {roads[i].release(deck:id)}
            if roads[i].crossOrders != nil {
                roads[i].crossOrders?.removeAll{$0.under==id}
                if roads[i].crossOrders?.isEmpty==true {roads[i].crossOrders=nil}
            }
        }
    }
}
