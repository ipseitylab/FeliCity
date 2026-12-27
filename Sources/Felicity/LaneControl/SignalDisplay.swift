import simd
import Foundation

struct DirectionLight:Sendable,Equatable {
    var movement:Maneuver?
    var aspect:SignalAspect
    var lane:Int?
    var code:Float {
        switch movement {
        case .leftTurn:1
        case .through:2
        case .rightTurn:3
        case .turnAround:4
        case nil:0
        }
    }
}
extension Junction {
    func lamps(_ arm:Arm,program:SignalProgram,clock:Double,rules:[Int:Control],sensed:DetectorClock?=nil)->[DirectionLight] {
        let mask=(arm.lampLayout ?? LampLayout(self,arm,rules:rules)).movements
        var result=[DirectionLight]()
        program.lamps(arm.id,mask:mask,style:entry(arm.id).heads ?? .adaptiveHeads,
                      shown:Indications(program,at:clock,clock:sensed),into:&result)
        program.laneLamps(self,arm,rules:rules,shown:Indications(program,at:clock,clock:sensed),into:&result)
        return result
    }
}

extension SignalProgram {
    func laneLamps(_ node:Junction,_ arm:Arm,rules:[Int:Control],shown:Indications,into result:inout [DirectionLight]) {
        guard node.active?.signal != nil else{return}
        var separate=Set<Int>()
        for phase in phases {
            if let lanes=phase.heads.first(where:{$0.arm==arm.id})?.laneGreens {separate.formUnion(lanes.keys)}
        }
        for lane in separate.sorted() where lane<arm.style.count && arm.style.flow(lane,rule:rules[arm.road]) == -arm.along {
            let source=arm.id.end(lane)
            for turn in Maneuver.allCases where node.links.contains(where:{$0.from==source && node.turn($0)==turn}) {
                result.append(.init(movement:turn,aspect:shown.aspect(arm.id,turn,lane:lane),lane:lane))
            }
        }
    }
    /// Give the right arrow its own lens. Other movements may still share
    /// a round head when their indications agree throughout the cycle.
    func lamps(_ arm:ArmID,mask:ArrowSet,style:HeadStyle,shown:Indications,into result:inout [DirectionLight]) {
        result.removeAll(keepingCapacity:true)
        if mask.permits(.rightTurn) {
            result.append(.init(movement:.rightTurn,aspect:shown.aspect(arm,.rightTurn)))
        }
        var rest=mask
        rest.permit(.rightTurn,false)
        guard !rest.isEmpty else{return}
        let different=phases.contains{phase in
            let bits=phase.heads.first(where:{$0.arm==arm})?.green.intersection(rest) ?? []
            return !bits.isEmpty && bits != rest
        }
        let split=different || style == .arrowHeads ||
            (style == .adaptiveHeads && rest.rawValue.nonzeroBitCount==1 && !rest.permits(.through))
        for turn in [Maneuver.through,.leftTurn,.turnAround] where rest.permits(turn) {
            result.append(.init(movement:split ? turn:nil,aspect:shown.aspect(arm,turn)))
            if !split {break}
        }
    }
}

struct LaneGantry:Sendable {
    var road:Int
    var origin:V3,normal:V2
    var span:Float
    struct Slot:Sendable {
        var lane:Int,offset:Float,base:Int
        var positive,negative:Int
        var closed=Set<Int>()
        var category:RoadClass = .avenue
        var template:Int?
        func flow(_ rule:Control?)->Int {
            let value=rule?.directed?[lane] ?? base
            return closed.contains(value) ? 0:value
        }
        func limit(_ flow:Int,_ rule:Control?)->Int {
            PostedLimit.value(flow>0 ? positive:negative,category:category,control:rule,template:template)
        }
    }
    var slots=[Slot]()
}
extension Geometry {
    mutating func overhead(_ net:Network,_ roads:[Road]) {
        for r in roads {
            let section=r.section
            guard section.laneControl?.values.contains(where:{$0.tidal != nil})==true else{continue}
            let p=net.fitted(r)
            let path=RoadCurve(p,normals:net.normals(r,p.map(\.plane)))
            let junctions=(net.byRoad[r.id] ?? []).map{net.junctions[$0]}
            var slots=[(Int,Float,Int)]()
            for i in 0..<section.count where section.reversible(i) {
                slots.append((i,section.offset(i),section.sign(i)))
            }
            guard !slots.isEmpty else{continue}
            let half=section.half
            let alignment=Chainage(p)
            let equipment=roadside.limits.filter{$0.road==r.id}.map{$0.origin}+roadside.guides.filter{$0.road==r.id}.map{$0.pole}
            let bulbs=cache.roads[r.id].map{lamps[$0.first.lamp..<$0.last.lamp]} ?? []
            let previous=junctions.compactMap{$0.arms.first(where:{$0.road==r.id})?.pos}.map{pos in
                let j=clamp(Int(pos),0,p.count-2)
                return mixF(path.stations[j],path.stations[j+1],clamp(pos-Float(j),0,1))
            }
            let split=Array(Set(previous+r.policyBounds.map{$0*path.length}+[0,path.length])).sorted()
            let blend=SectionBlend(r,junctions,station:path.stations,physical:p)
            var last:Float = -100
            for (start,end) in zip(split,split.dropFirst()) where end-start>10 {
            var d=start+min(14,(end-start)*0.5)
            while d<end-3 {
                let q=path.point(d)
                let normal=unit(path.point(d,lateral:1).plane-q.plane)
                let axis=perp(normal)
                if d-last<11 || blend.sample(d) != nil || (r.openings != nil && r.medianClear(alignment.closest(q.plane),margin:5)) ||
                   bulbs.contains(where:{distance_squared(q.plane,$0.plane)<(half+3)*(half+3) &&
                                        abs(dot(($0-q).plane,axis))<2.8}) ||
                   equipment.contains(where:{distance_squared(q,$0)<16}) ||
                   junctions.contains(where:{distance_squared(q.plane,$0.center.plane)<pow($0.span+16,2)}) {
                    d+=4.7;continue
                }
                let a=previous.filter{$0<d}.max() ?? 0
                let b=previous.filter{$0>d}.min() ?? path.length
                let orders=(r.orders ?? []).filter{$0.span?.contains(d/path.length) ?? $0.inside(a,b,path.length)}
                let panels=slots.map{k,x,f in
                    LaneGantry.Slot(lane:k,offset:x,base:f,
                        positive:PostedLimit.configured(section,orders,lane:k,sign:1),
                        negative:PostedLimit.configured(section,orders,lane:k,sign:-1),
                        closed: Set([-1,1].filter{section.rights(k,direction:$0,orders:orders).allowed.isEmpty}),category:section.kind,template:net.speedDefaults?[section.kind])
                }
                roadside.gantries.append(.init(road:r.id,origin:q,normal:normal,span:half+0.26,slots:panels))
                last=d;d+=103
                if d>end-8 && end-last>69 {d=end-9}
            }
            }
        }
    }
}
extension Junction {
    func live(_ rules:[Int:Control])->Self {
        guard arms.contains(where:{$0.style.laneControl?.values.contains(where:{$0.tidal != nil})==true}) else{return self}
        var copy=self
        for k in arms.indices {
            let arm=arms[k]
            copy.arms[k].displayed=rules[arm.road]?.directed?.filter{arm.style.reversible($0.key)}
        }
        copy.links=links.filter{permits($0,rules:rules)}
        return copy
    }
}
