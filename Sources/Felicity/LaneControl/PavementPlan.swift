import Foundation
import simd

struct LaneStencil:Sendable {
    enum Kind:Sendable,Equatable {
        case turns(ArrowSet),bus,bicycle,speed(Int),closed
    }
    let lane:Int
    let station:Float
    let kind:Kind
}
extension Section {
    func markingInk(_ lane:Int)->Int {
        guard custom,let rgb=traveling[lane].strip.paint else{return 0xeeeade}
        let value=213*((rgb>>16)&255)+715*((rgb>>8)&255)+72*(rgb&255)
        return value>146000 ? 0x27323c:0xeeeade
    }
}

struct PavementPlan {
    struct Separator {
        let start,end,lateral:Float
        let ink:Int
    }
    var solid=[Separator]()
    let line:RoadCurve
    var signs=[LaneStencil]()
    init(_ road:Road,nodes:[Junction],ribbon:RoadRibbon,physical:[V3],sparse:Bool,blend prepared:SectionBlend?=nil) {
        let s=road.section
        let path=RoadCurve(ribbon.path,normals:ribbon.normals)
        line=path
        guard s.kind != .rail,path.length>14 else{return}
        // The detailed mesh already computed the transitions at these same ribbon stations.
        let blend=prepared ?? SectionBlend(road,nodes,station:path.stations,physical:physical)
        var mouths=[(at:Float,node:Int,arm:Arm)]()
        var intervals=[ClosedRange<Float>]()
        var start:Float=0
        // An actual, contiguous interval of paved ribbon is required. No
        // arrows spanning intersecting plots, channel islands or open ends.
        for i in ribbon.hidden.sorted() where i>0 && i<path.points.count {
            let end=path.stations[i-1]
            if end-start>=13 {intervals.append(start...end)}
            start=path.stations[i]
        }
        if path.length-start>=13 {intervals.append(start...path.length)}
        let boundaries=road.policyBounds.map{$0*path.length}
        if !boundaries.isEmpty {
            var split=[ClosedRange<Float>]()
            for span in intervals {
                var a=span.lowerBound
                for b in boundaries where b>a && b<span.upperBound {
                    if b-a>=13 {split.append(a...b)}
                    a=b
                }
                if span.upperBound-a>=13 {split.append(a...span.upperBound)}
            }
            intervals=split
        }
        for (id,n) in nodes.enumerated() where n.paved && !n.isCircle {
            for a in n.arms where a.road==road.id {
                guard let m=a.mouth else{continue}
                var i=m.index
                if physical.count != path.points.count {
                    while i+1<path.points.count && distance_squared(path.points[i].plane,m.center)>0.0001 {i+=1}
                }
                guard path.stations.indices.contains(i) else{continue}
                mouths.append((path.stations[i],id,a))
            }
        }
        let fast=s.kind == .freeway
        for lane in 0..<s.count where s.role(lane) != .railTrack && !s.reversible(lane) {
            let dir=s.sign(lane),x=s.offset(lane),role=s.role(lane)
            let shift=Float(dir)
            var occupied=[Float]()
            func free(_ d:Float,_ margin:Float)->Bool {
                guard d>5.3,d<path.length-5.3,blend.sample(d-3.27)==nil,blend.sample(d+3.27)==nil,
                      path.room(d,lateral:x),!occupied.contains(where:{abs($0-d)<margin}) else{return false}
                return !nodes.contains(where:{$0.ramp && distance($0.center.plane,path.point(d).plane)<max(64,$0.span*4)})
            }
            for stretch in intervals {
                let a=stretch.lowerBound,b=stretch.upperBound
                let entry=dir>0 ? a:b,exit=dir>0 ? b:a
                let dest=mouths.first{$0.arm.along == -dir && abs($0.at-exit)<0.53}
                let rules=(road.orders ?? []).filter {order in
                    order.sign==dir && (order.lane==nil || order.lane==lane) && order.inside(a,b,path.length)
                }
                let sealed=s.rights(lane,direction:dir,orders:rules).allowed.isEmpty
                let terminating:LaneStencil.Kind?
                if sealed {terminating = .closed}
                else if let join=dest,!role.cycleFacility {
                    let node=nodes[join.node],source=join.arm.id.end(lane)
                    let mask=node.motorArrows(source)
                    terminating=mask.isEmpty ? .closed:.turns(mask)
                }else{terminating=nil}
                if let graphic=terminating {
                    let stop=dest.map{nodes[$0.node].entry($0.arm.id).stopOffset ?? 0} ?? 0
                    let gap=max(fast ? 15:7.83,stop+5.9)
                    if dest != nil && role == .drive {
                        let other=lane-dir
                        let edge=x-shift*s.widthOfLane(lane)*0.5
                        if (0..<s.count).contains(other),s.sign(other)==dir,!s.reversible(other),
                           s.role(other) == .drive,abs(s.offset(other)+shift*s.widthOfLane(other)*0.5-edge)<0.06 {
                            let start=exit-shift*max(0.42,stop+0.36)
                            var end=start
                            let extent=fast ? Float(49):min(32,0.46*(b-a))
                            while abs(end-start)+1<=extent && blend.sample(end-shift)==nil {end-=shift}
                            if abs(end-start)>4 {solid.append(Separator(start:start,end:end,lateral:edge,ink:s.markingInk(lane)))}
                        }
                    }
                    for delta:Float in [0,3.2,7.6,12.8] {
                        let at=exit-shift*(gap+delta)
                        if at<a+5.82 || at>b-5.82 {break}
                        if !free(at,6.4) {continue}
                        signs.append(.init(lane:lane,station:at,kind:graphic));occupied.append(at)
                        let second=at-shift*(fast ? 39:24)
                        if !sparse,role == .drive,dest != nil,!sealed,b-a>64,second>a+7,second<b-7,free(second,13) {
                            signs.append(.init(lane:lane,station:second,kind:graphic));occupied.append(second)
                        }
                        break
                    }
                }
                if sealed {continue}
                let posted=PostedLimit.configured(s,rules,lane:lane,sign:dir)
                if posted>0 && posted != PostedLimit.unlimited && !role.cycleFacility && b-a>26 {
                    for distance:Float in [11.9,16.8,25.7] {
                        let at=entry+shift*distance
                        if at<a+7.4 || at>b-7.4 || !free(at,11.4) {continue}
                        signs.append(.init(lane:lane,station:at,kind:.speed(posted)));occupied.append(at)
                        break
                    }
                }
                let arrows=s.way != .both || (s.custom && s.traveling.allSatisfy{$0.strip.direction==dir})
                if role == .drive && (!arrows || sparse) {continue}
                // Stagger neighbouring dedicated lanes. Leave a clear sight
                // distance at both ends and suppress text on tight radii.
                let base:Float=role == .drive ? 32:12.7
                let cadence:Float=role == .drive ? 106:role.cycleFacility ? 56:76
                var d=base+Float(lane%3)*4.89
                while d<b-a-9.31 {
                    let station=entry+shift*d
                    if dest != nil && role == .drive && abs(station-exit)<53 {break}
                    if free(station,14.2) {
                        let mark:LaneStencil.Kind=role.busway ? .bus:role.cycleFacility ? .bicycle:.turns(ArrowSet(rawValue:Maneuver.through.bit))
                        signs.append(.init(lane:lane,station:station,kind:mark))
                        occupied.append(station)
                        d+=cadence
                    }else{d+=4.77}
                }
            }
        }
    }
}

extension Geometry {
    mutating func lanePaint(_ road:Road,nodes:[Junction],ribbon:RoadRibbon,physical:[V3],blend:SectionBlend?=nil) {
        let s=road.section
        let paint=PavementPlan(road,nodes:nodes,ribbon:ribbon,physical:physical,sparse:reduced,blend:blend)
        for edge in paint.solid {
            let tape=paint.line
            let steps=max(1,Int(ceil(abs(edge.end-edge.start)/1.75)))
            var p=tape.point(edge.start,lateral:edge.lateral,lift:0.094)
            for i in 1...steps {
                let q=tape.point(mixF(edge.start,edge.end,Float(i)/Float(steps)),lateral:edge.lateral,lift:0.094)
                stripe(p,q,0.162,edge.ink);p=q
            }
        }
        for mark in paint.signs {
            let i=mark.lane,station=mark.station
            let sign=s.sign(i),x=s.offset(i),width=s.widthOfLane(i)
            let scale=clamp(width/3.32,0.67,1.04)
            let tape=paint.line
            func p(_ u:Float,_ v:Float)->V3 {
                tape.point(station+v*Float(sign),lateral:x+u*Float(sign),lift:0.099)
            }
            let ink=s.markingInk(i)
            switch mark.kind {
            case .turns(let arrows):turnArrow(in:tape,at:station,lateral:x,sign:sign,actions:arrows,size:scale,lift:0.099,color:ink)
            case .speed(let limit):speedNumerals(limit,scale:scale,ink:ink,project:p)
            case .bus,.bicycle:
                let span=min(1.07,width*(mark.kind == .bus ? 0.35:0.435))
                let right=(p(span,0)-p(-span,0))*0.5
                let f=normalize(p(0,0.61)-p(0,-0.61))
                stencil(s.role(i),origin:p(0,0),forward:f*(mark.kind == .bus ? 1.32:1.86),right:right,color:ink)
            case .closed:
                for side:Float in [-1,1] {stripe(p(side*scale,-1.9),p(-side*scale,1.9),0.234,ink)}
            }
        }
    }
    /// Condensed road lettering with mitred corners. A seven-stroke skeleton
    /// is expanded in road coordinates so it never floats over the grade.
    private mutating func speedNumerals(_ value:Int,scale:Float,ink:Int,project:(Float,Float)->V3) {
        let figures=[0x3f,6,0x5b,0x4f,0x66,0x6d,0x7d,7,0x7f,0x6f]
        let bars:[(V2,V2)]=[([-1,1],[1,1]),([1,1],[1,0]),([1,0],[1,-1]),([1,-1],[-1,-1]),
                            ([-1,-1],[-1,0]),([-1,0],[-1,1]),([-1,0],[1,0])]
        let digits=String(value).compactMap(\.wholeNumberValue)
        let pitch:Float=(digits.count>2 ? 0.749:0.934)*scale
        for (j,glyph) in digits.enumerated() {
            let x=(Float(j)-Float(digits.count-1)*0.5)*pitch
            for (k,pair) in bars.enumerated() where (figures[glyph]>>k)&1==1 {
                let unitSize=V2(pitch*0.329,1.358*scale)
                let a=pair.0*unitSize,b=pair.1*unitSize
                stripe(project(x+a.x,a.y),project(x+b.x,b.y),k==0 || k>4 || k==3 ? 0.188:0.133,ink)
            }
        }
    }
}
