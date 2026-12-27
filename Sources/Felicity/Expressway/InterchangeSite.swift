import Foundation
import simd
import FelicityContracts

/// A site is a collection of outward half-edges. A through road contributes
/// two, a road ending at the crossing only one. Do not infer direction from
/// the order in which the player drew the roads.
struct InterchangeSite:Equatable,Sendable {
    struct Leg:Equatable,Sendable {
        let id:ArmID
        let axis:V2
        let level,station,space:Float
        let kind:RoadClass
        let lanes:Int
        let enters,leaves:Bool
        var angle:Float {
            let a=atan2(axis.x,-axis.y)
            return a < -0.001 ? a+2*Float.pi:a
        }
    }
    struct Main:Equatable,Sendable {
        let first,second:ArmID
        func contains(_ arm:ArmID)->Bool {arm==first || arm==second}
        func hosts(_ id:Int)->Bool {id==first.road || id==second.road}
    }
    let center:V3
    var legs:[Leg]
    var fixed:Bool {
        guard let highest=legs.map(\.level).max() else{return false}
        return highest>center.y+1.5
    }
    var limits:[ArmID:Float] {
        Dictionary(uniqueKeysWithValues:legs.map{($0.id,$0.space)})
    }
    var mains:[Main] {
        var possible=[(Main,Float)]()
        for (i,a) in legs.enumerated() {
            for b in legs.dropFirst(i+1) {
                // Never sever one side of a through road. Both halves must
                // change level together or there would be a dangling edge.
                if a.id.road != b.id.road && legs.contains(where:{
                    ($0.id.road==a.id.road && $0.id != a.id) || ($0.id.road==b.id.road && $0.id != b.id)
                }) {continue}
                let straight = -dot(a.axis,b.axis)
                guard straight>0.47,abs(a.level-b.level)<1.5,
                      (a.enters && b.leaves) || (b.enters && a.leaves) else{continue}
                if fixed && min(a.level,b.level)<center.y+6.2 {continue}
                let length=min(a.space,b.space)
                var score=Float(min(a.lanes,b.lanes))*2+straight*5+min(length,720)/180
                if a.kind == .freeway && b.kind == .freeway {score+=3}
                if a.id.road==b.id.road {score+=2}
                if length<177 && !fixed {score-=30}
                if fixed {score+=(a.level-center.y)*2}
                possible.append((Main(first:a.id,second:b.id),score))
            }
        }
        return possible.sorted{$0.1>$1.1}.map(\.0)
    }
    func recommended(_ main:Main?)->Float {
        let long=legs.filter{main?.contains($0.id) == true}.map(\.space).min() ?? 560
        let other=legs.filter{main?.contains($0.id) != true}.map(\.space).sorted(by:>)
        let side=other.prefix(2).min() ?? 560
        return clamp((min(long,side)/20).rounded(.down)*20,120,620)
    }
    func armNumbers(_ main:Main)->[Int] {
        legs.indices.filter{main.contains(legs[$0].id)}.map{$0+1}
    }
    func belongs(_ link:StackRamp)->Bool {
        guard let bend=link.bend else{return false}
        return legs.contains{$0.id.road==link.lower && abs($0.station-bend.ground)<35}
            && legs.contains{$0.id.road==link.upper && abs($0.station-bend.deck)<35}
    }

    /// Return just the selectable, co-located road axes. A crossing in the
    /// screen projection or a slip road passing overhead is not an approach.
    static func snap(_ p:V2,in net:Network,range:Float)->V2? {
        var near=Set<Int>()
        net.around(p){if !$0.covered && !$0.rail {near.insert($0.road)}}
        var best=range*range,result:V2?
        func consider(_ q:V2) {
            let d=distance_squared(p,q)
            if d<best {best=d;result=q}
        }
        for i in Set(near.flatMap{net.byRoad[$0] ?? []}).sorted() {
            let j=net.junctions[i]
            if !j.ramp && !j.surfaceTerminal && j.returnPoint==nil && !j.isCircle && j.arms.count>=2 {consider(j.center.plane)}
        }
        for x in net.crossings where near.contains(x.top) || near.contains(x.bottom) {
            consider(x.center.plane)
        }
        return result
    }
    init(at point:V2,plan:Plan,net:Network,land:Land) {
        var ids=Set<Int>()
        net.around(point) {s in
            if s.covered || s.rail {return}
            let d=(s.b-s.a).plane
            let u=clamp(dot(point-s.a.plane,d)/max(0.00001,length_squared(d)),0,1)
            if distance_squared(point,s.a.plane+u*d)<0.64 {ids.insert(s.road)}
        }
        let owned=Set(plan.roads.compactMap{$0.collector?.owned(by:point)==true ? $0.id:nil})
        var found=[Leg]()
        for road in plan.roads where ids.contains(road.id) && road.deckCandidate {
            let ruler=Chainage(road.path),s=ruler.closest(point),q=ruler.point(s)
            guard distance_squared(q.plane,point)<0.64,road.span(at:ruler.index(s)) != .tunnel else{continue}
            for sign in [-1,1] {
                let length=sign<0 ? s:ruler.length-s
                guard length>1 else{continue}
                let out=Float(sign)
                let direction=unit((ruler.point(s+out*min(42,length)).plane-q.plane))
                var space=length-32
                // Leave enough level pavement before the next signal, ramp
                // taper, shipping span or median crossover.
                func protect(_ m:Float,_ buffer:Float) {
                    let delta=(m-s)*out
                    if delta>1 {space=min(space,delta-buffer)}
                }
                for k in net.byRoad[road.id] ?? [] {
                    let node=net.junctions[k]
                    if let ties=node.rampTies {
                        for tie in ties where tie.host==road.id {
                            if let curve=tie.link.bend,abs((tie.lower ? curve.ground:curve.deck)-s)<35 {continue}
                            protect(tie.station,tie.link.taper+18)
                        }
                    }else if !node.continuous {
                        let adjacent=node.arms.filter{$0.road != road.id}
                        if !adjacent.isEmpty && adjacent.allSatisfy({owned.contains($0.road)}) {continue}
                        if node.surfaceTerminal && adjacent.allSatisfy({arm in
                            guard let link=plan.roads.first(where:{$0.id==arm.road})?.connector,
                                  link.diamond,link.lower==road.id,let bend=link.bend else{return false}
                            return abs(bend.ground-s)<35
                        }) {continue}
                        protect(ruler.closest(node.center.plane),node.span+36)
                    }
                }
                for hole in road.openings ?? [] {protect(hole.station,hole.width*0.5+34)}
                for span in road.navigation ?? [] {
                    protect(ruler.stations[span.from],70);protect(ruler.stations[span.to],70)
                }
                let incoming=road.section.driveSide(-sign),outgoing=road.section.driveSide(sign)
                found.append(Leg(id:ArmID(road:road.id,along:sign),axis:direction,level:q.y,station:s,
                                 space:max(0,space),kind:road.section.kind,lanes:incoming.count+outgoing.count,
                                 enters:!incoming.isEmpty,leaves:!outgoing.isEmpty))
            }
        }
        center=xyz(point,found.map(\.level).min() ?? land.h(point)+0.32)
        legs=found.sorted{a,b in a.angle==b.angle ? a.id<b.id:a.angle<b.angle}
    }
}

/// An immutable preview request. New arms remain outside the live Plan until
/// the entire job, including its ramp graph, has been reviewed and accepted.
struct InterchangeDraft:Equatable,Sendable {
    var site:InterchangeSite
    var main:InterchangeSite.Main?
    var radius:Float
    var height:Float=9
    var design:CrossDesign = .crossSurvey
    var additions=[Road]()
    init(_ site:InterchangeSite) {
        self.site=site;main=site.mains.first;radius=site.recommended(main)
    }
    mutating func append(to point:V2,section:Section,plan:Plan,net:Network,land:Land)throws {
        guard site.legs.count<8 else{throw Violation("hubEight")}
        let c=site.center
        var end=point,y:Float?
        if let hit=net.pickRoad(point,margin:12),let road=plan.roads.first(where:{$0.id==hit.road}),road.deckCandidate {
            for p in [road.path[0],road.path.last!] where distance(p.plane,point)<road.section.half+18 {
                end=p.plane;y=p.y
            }
        }
        let heading=unit(end-c.plane)
        guard distance(c.plane,end)>70,distance(c.plane,end)<2200,
              !site.legs.contains(where:{dot($0.axis,heading)>0.95 && abs($0.level-c.y)<1.5}) else{throw Violation("hubArmAngle")}
        var s=section
        if s.kind == .slip || s.kind == .rail {s = .preset(.avenue)}
        s.elevation=0;s.profile = .automatic;s.stacking=nil;s.crossDesign=nil;s.water=nil
        let path=Alignment.grade(Alignment.line(c.plane,end),s,land,from:c.y,to:y)
        guard path.allSatisfy({land.territory.owns($0.plane,margin:s.half)}) else{throw Violation("tileBoundary")}
        var road=Road(id:plan.nextID+additions.count,path:path,section:s)
        road.surveyWorks(land)
        guard !road.hasTunnel,Survey(path).grade<=10 else{throw Violation("rampGradient")}
        let ruler=Chainage(path)
        let leg=InterchangeSite.Leg(id:ArmID(road:road.id,along:1),axis:heading,level:c.y,station:0,
                                   space:max(0,ruler.length-32),kind:s.kind,lanes:s.count,
                                   enters:!s.driveSide(-1).isEmpty,leaves:!s.driveSide(1).isEmpty)
        site.legs.append(leg);site.legs.sort{$0.angle<$1.angle}
        additions.append(road)
        if main==nil {main=site.mains.first}
        if site.legs.count<=4 {radius=site.recommended(main)}
    }
}
