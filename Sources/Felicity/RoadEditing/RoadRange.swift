import simd
import Foundation
import FelicityContracts

enum EditExtent:String,CaseIterable,Sendable {
    case nodeSection,customSection,hubSection,wholeRoad
}
enum PickLevel:String,CaseIterable,Sendable {
    case visibleRoad,surfaceRoad,raisedRoad,buriedRoad
}

/// Horizontal metres on the exact survey retained in the drawing. A work
/// limit can be a real junction, a terminal, or an arbitrary point between.
struct RoadMark:Sendable,Equatable {
    let road:Int
    let station:Float
    let point:V3
    let snapped:Bool
}
struct RoadRange:Sendable,Equatable {
    let road:Int
    let from,to:Float
    var length:Float {to-from}
    init(_ road:Int,_ a:Float,_ b:Float){self.road=road;from=min(a,b);to=max(a,b)}
    func covers(_ s:Float)->Bool {s>=from-0.01 && s<=to+0.01}
    func whole(_ axis:Chainage)->Bool {from<0.01 && to>=axis.length-0.01}
    func line(_ axis:Chainage)->[V3] {
        let start=axis.index(from),end=axis.index(to)
        var result=[axis.point(from)]
        if start<end {
            for i in start+1...end where axis.stations[i]>from+0.01 && axis.stations[i]<to-0.01 {
                result.append(axis.path[i])
            }
        }
        result.append(axis.point(to))
        return result
    }
}

extension Network {
    func editStations(_ road:Road,_ axis:Chainage)->[Float] {
        var stations:[Float]=[0,axis.length]
        for i in byRoad[road.id] ?? [] {
            guard let a=junctions[i].arms.first(where:{$0.road==road.id}) else{continue}
            let index=clamp(Int(a.pos),0,axis.path.count-2)
            stations.append(axis.station(index,clamp(a.pos-Float(index),0,1)))
        }
        for opening in road.openings ?? [] {stations.append(opening.station)}
        if let border=road.border {
            if border.head>0 {stations.append(min(axis.length,border.head))}
            if border.tail>0 {stations.append(max(0,axis.length-border.tail))}
        }
        var unique=[Float]()
        for s in stations.sorted() where unique.last.map({s-$0>0.1}) ?? true {unique.append(s)}
        // A kilometre-long uninterrupted trunk still has manageable pieces.
        var cuts=[Float]()
        for (a,b) in zip(unique,unique.dropFirst()) {
            let count=b-a>380 ? Int(ceil((b-a)/240)):1
            for k in 0..<count {cuts.append(mixF(a,b,Float(k)/Float(count)))}
        }
        cuts.append(axis.length)
        for fraction in road.policyBounds {
            let at=fraction*axis.length
            if !cuts.contains(where:{abs($0-at)<0.16}) {cuts.append(at)}
        }
        return cuts.sorted()
    }
    func editMark(_ p:V2,plan:Plan,land:Land,level:PickLevel,magnet:Float,
                  preferred:Int?=nil,view:Projection?=nil,cursor:V2?=nil)->RoadMark? {
        var closest=[Int:(Float,Int,Float)]()
        around(p){s in
            let u=(s.b-s.a).plane
            var t=clamp(dot(p-s.a.plane,u)/max(0.0001,length_squared(u)),0,1)
            let d=distance(lerp(s.a,s.b,t).plane,p)
            let score:Float
            if let view,let cursor,let a=view.point(s.a),let b=view.point(s.b) {
                let v=b-a
                let f=clamp(dot(cursor-a,v)/max(0.0001,length_squared(v)),0,1)
                t=view.mixParameter(s.a,s.b,f)
                let q=lerp(s.a,s.b,t)
                score=distance(cursor,a+v*f)
                let verge=view.point(q+xyz(perp(unit(u))*s.half,0))
                guard score<max(12,verge.map{distance($0,a+v*f)+7} ?? 16) else{return}
            }else{
                guard d<s.half+max(magnet,6) else{return}
                score=d
            }
            if let prior=closest[s.road],prior.0<=score {return}
            closest[s.road]=(score,s.i,t)
        }
        var best=Float.infinity,pick:RoadMark?
        for r in plan.roads {
            guard let (score,i,t)=closest[r.id] else{continue}
            let axis=Chainage(design.alignment(r)),station=axis.station(i,t)
            let q=axis.point(station),below=r.span(at:i) == .tunnel
            let above=r.span(at:i) == .bridge || q.y-land.h(q.plane)>4
            switch level {
            case .surfaceRoad:if above || below {continue}
            case .raisedRoad:if !above {continue}
            case .buriedRoad:if !below {continue}
            case .visibleRoad:break
            }
            let ranking=score+(below && level == .visibleRoad ? 6:0)-(preferred==r.id ? 2:0)-q.y*0.002
            guard ranking<best else{continue}
            let node=editStations(r,axis).min{abs($0-station)<abs($1-station)}
            let lock=magnet>0 && (node.map{abs($0-station)<=magnet} ?? false)
            let at=lock ? node ?? station:station
            pick=RoadMark(road:r.id,station:at,point:axis.point(at),snapped:lock)
            best=ranking
        }
        return pick
    }
    /// The shortest continuous host piece that can keep every ramp's
    /// station, merge and crossing reference. This is an explicit choice,
    /// never a silent expansion of a node or two-point selection.
    func hubRange(_ road:Road,_ axis:Chainage)->RoadRange? {
        var lo=axis.length,hi:Float=0
        func protect(_ at:Float,_ d:Float) {lo=min(lo,at-d);hi=max(hi,at+d)}
        for k in byRoad[road.id] ?? [] {
            let node=junctions[k]
            for tie in node.rampTies ?? [] where tie.host==road.id {
                guard let turn=tie.link.bend else{continue}
                protect(tie.station,tie.link.taper+22)
                protect(tie.lower ? turn.ground:turn.deck,43)
            }
            if let center=node.terminalAnchor {
                protect(axis.closest(node.center.plane),83)
                protect(center,43)
            }
        }
        guard hi>lo else{return nil}
        for order in road.crossOrders ?? [] {protect(axis.closest(order.anchor),43)}
        return RoadRange(road.id,lo<25 ? 0:lo,hi>axis.length-25 ? axis.length:hi)
    }
    func workRange(_ mark:RoadMark,road:Road,extent:EditExtent)->RoadRange {
        let axis=Chainage(design.alignment(road))
        if extent == .wholeRoad || road.ring || road.connector != nil {return RoadRange(road.id,0,axis.length)}
        if extent == .hubSection,let envelope=hubRange(road,axis) {return envelope}
        let bounds=editStations(road,axis)
        let i=bounds.firstIndex(where:{$0>mark.station+0.02}) ?? bounds.count-1
        return RoadRange(road.id,bounds[max(0,i-1)],bounds[i])
    }
    /// Follow a uniquely continuing centreline across drawing boundaries.
    /// Never choose a turn at a fork, switch to a crossing deck or jump to a
    /// nearby parallel road. A last click on a different side road is invalid.
    func between(_ a:RoadMark,_ b:RoadMark,plan:Plan)throws->[RoadRange] {
        if a.road==b.road {
            guard abs(a.station-b.station)>=5 else{throw Violation("short")}
            return [RoadRange(a.road,a.station,b.station)]
        }
        let index=Dictionary(uniqueKeysWithValues:plan.roads.map{($0.id,$0)})
        guard let start=index[a.road],let end=index[b.road] else{throw Violation("pickRoad")}
        let first=Chainage(design.alignment(start)),last=Chainage(design.alignment(end))
        var matches=[[RoadRange]]()
        for sign in [-1,1] {
            var current=start,axis=first,from=a.station,dir=sign,seen=Set<Int>(),parts=[RoadRange]()
            while parts.count<128 && seen.insert(current.id).inserted {
                if current.id==b.road {
                    if abs(b.station-from)>0.01 {parts.append(RoadRange(current.id,from,b.station))}
                    matches.append(parts);break
                }
                let station:Float=dir>0 ? axis.length:0
                let point=axis.point(station)
                if abs(from-station)>0.01 {parts.append(RoadRange(current.id,from,station))}
                guard let j=(byRoad[current.id] ?? []).first(where:{distance_squared(junctions[$0].center,point)<0.25}) else{break}
                let node=junctions[j]
                let forward=axis.tangent(station)*Float(dir)
                let options=node.arms.filter{$0.road != current.id && $0.style.kind != .slip && dot($0.outward,forward)>0.82}
                guard options.count==1,let next=options.first,let road=index[next.road],!road.ring else{break}
                dir=next.along;current=road
                axis=road.id==end.id ? last:Chainage(design.alignment(road))
                let k=clamp(Int(next.pos),0,road.path.count-2)
                from=axis.station(k,clamp(next.pos-Float(k),0,1))
                if current.id==b.road && (b.station-from)*Float(dir) < -0.1 {break}
            }
        }
        guard matches.count==1,let result=matches.first,!result.isEmpty,
              result.allSatisfy({$0.length>=5}) else{throw Violation("rangeSameRoad")}
        return result
    }
}
