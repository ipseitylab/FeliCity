import Foundation
import simd
import FelicityContracts

enum RegionalEnd:String,CaseIterable,Sendable {
    case localRail,exitStart,exitEnd,exitBoth
    var ends:[Bool] {
        switch self {
        case .localRail:[]
        case .exitStart:[true]
        case .exitEnd:[false]
        case .exitBoth:[false,true]
        }
    }
}
/// Network terminals, not walkable platforms. The station ID keeps track ownership,
/// timetabling and stopping patterns identical on both sides of the city boundary.
enum RailNeighbour:String,CaseIterable,Codable,Sendable {
    case westRange,eastDelta,northPort,southPlain
    init(_ end:V2) {
        if abs(end.x)>abs(end.y) {self=end.x<0 ? .westRange:.eastDelta}
        else {self=end.y<0 ? .northPort:.southPlain}
    }
}
private struct TrackObstacles {
    var grid=[Int:[V3]]()
    let parcels:ParcelIndex
    init(_ builder:TrackEngineer,_ plan:TrackPlan) {
        parcels=builder.parcels ?? ParcelIndex(builder.lots)
        for rail in Array(builder.lines.tracks.values)+plan.tracks {
            for point in rail.path {grid[Network.key(point.plane),default:[]].append(point)}
        }
    }
    func tracks(_ at:V2,minimum:Float,ceiling:inout Float)->Float {
        if grid.isEmpty{return minimum}
        let key=Network.key(at)
        var lower=minimum
        for k in [key-2048,key,key+2048] {
            for i in k-1...k+1 {
                if let list=grid[i] {
                    for p in list where distance_squared(p.plane,at)<196 {
                        if p.y>minimum+10 {ceiling=min(ceiling,p.y-9.6)}
                        else {lower=max(lower,p.y+9.6)}
                    }
                }
            }
        }
        return lower
    }
}
extension TrackEngineer {
    func regionalDesign(_ anchors:[RailAnchor],ends:RegionalEnd)throws->TrackPlan {
        var plan=try design(anchors)
        if ends == .localRail {return plan}
        guard hsr,!plan.route.circular,plan.route.stops.count+ends.ends.count<=32 else{throw Violation("railBoundaryCount")}
        for first in ends.ends {
            let stop=first ? plan.route.stops[0]:plan.route.stops.last!
            let other=first ? plan.route.stops[1]:plan.route.stops[plan.route.stops.count-2]
            func station(_ id:Int)->RailStation? {lines.stations[id] ?? plan.stations.first{$0.id==id}}
            guard let origin=station(stop),let neighbour=station(other),origin.border==nil else{throw Violation("badMetro")}
            let heading=dot(origin.tangent,(origin.center-neighbour.center).plane)>0 ? origin.tangent:-origin.tangent
            let existing=lines.tracks.values.filter{$0.a==stop || $0.b==stop}.sorted{$0.id<$1.id}.first{track in
                let end=track.a==stop ? track.b:track.a
                guard let s=lines.stations[end],s.border != nil,track.available else{return false}
                return dot(heading,(s.center-origin.center).plane)>0
            }
            let id:Int,signed:Int
            if let existing {
                id=existing.a==stop ? existing.b:existing.a
                signed=existing.a==stop ? existing.id:-existing.id
            } else {
                let obstacles=TrackObstacles(self,plan)
                id=lines.nextStation+plan.stations.count
                signed=lines.nextTrack+plan.tracks.count
                var connection:(RailStation,Track)?
                // Keep a tangent through the station throat, then ease into a broad bend.
                for degrees:Float in [0,16,-16,34,-34,58,-58,78,-78] {
                    if let path=departure(origin.center.plane,heading,angle:degrees*Float.pi/180),
                       let pair=regionalLink(path,origin:origin,station:id,track:signed,obstacles:obstacles) {
                        connection=pair;break
                    }
                }
                guard let (end,span)=connection else{throw Violation("railBoundaryConflict")}
                plan.stations.append(end);plan.tracks.append(span)
                // The regional operator finances the outer trunk. The city builds its
                // approach and pays for the junction plus a share per through metre.
                plan.cost+=Int64(min(640,span.distance))*origin.tier.cost+Int64(span.distance*1240)
            }
            if first {plan.route.stops.insert(id,at:0);plan.route.links.insert(-signed,at:0)}
            else {plan.route.stops.append(id);plan.route.links.append(signed)}
        }
        return plan
    }
    private func departure(_ origin:V2,_ axis:V2,angle:Float)->[V2]? {
        var p=origin,path=[p]
        let side=perp(axis)
        var s:Float=0
        while s<28_900 {
            let a=angle*smooth((s-155)/3200),tangent=axis*cos(a)+side*sin(a)
            let q=p+tangent*9
            if RegionalApproach.toEdge(q) {
                let end=RegionalApproach.limit(p,tangent)
                if distance(p,end)<2 && path.count>1 {path.removeLast()}
                path.append(end)
                return s>390 ? path:nil
            }
            path.append(q);p=q;s+=9
        }
        return nil
    }
    private func regionalLink(_ path:[V2],origin:RailStation,station:Int,track:Int,obstacles:TrackObstacles)->(RailStation,Track)? {
        var elevations=[Float](),terrainHeights=[Float](),radius:Float=1e6
        let n=path.count-1,ground=origin.tier == .atGrade
        var pinned=0,ceilings=[Float](repeating:399,count:n+1)
        let slopeLimit:Float=maxSpeed>=250 ? 0.031:0.038
        // Construct the lowest continuous grade satisfying the clearance envelope.
        // A ground terminal can transition to a viaduct after the platform.
        for (j,p) in path.enumerated() {
            let s=Float(j)*9
            let throat=s<=117
            let terrain=land.h(p)
            let above=ground ? smooth((s-117)/515):1
            let z=terrain+max(0,land.depth(p))
            var floor=throat ? origin.center.y:max(terrain+0.62,z+7.6*above)
            if ground && !throat && land.depth(p)>0.3 {floor=max(floor,z+7.6)}
            terrainHeights.append(terrain)
            if !throat {
                // Outside the editable core a map can climb a hundred metres in
                // one kilometre. Punch a bore rather than raising the entire station
                // to the peak. Water crossings and infrastructure remain hard bounds.
                let bore=origin.center.y+min(48,max(0,s-117)*0.009)
                if terrain>bore-7.6 && land.depth(p)<0.3 && (!ground || terrain>origin.center.y+5) {
                    floor=min(floor,bore)
                }
                if !lots.isEmpty && obstacles.parcels.overlaps(Plot(center:p,axis:unit(p-path[j-1]),half:[5.5,6.35]),lots){return nil}
                floor=obstacles.tracks(p,minimum:floor,ceiling:&ceilings[j])
                if let network {
                    network.around(p){road in
                        let axis=road.b-road.a
                        let f=clamp(dot((p-road.a.plane),axis.plane)/max(0.01,length_squared(axis.plane)),0,1)
                        let point=road.a+axis*f
                        if distance(point.plane,p)<road.half+6.5 {
                            if point.y>floor+9.3 {ceilings[j]=min(ceilings[j],point.y-9.2)}
                            else {floor=max(floor,point.y+8.1)}
                        }
                    }
                }
            } else {pinned=j}
            if j>1 {
                let u=unit(path[j-1]-path[j-2]),v=unit(p-path[j-1])
                let bend=abs(cross2(u,v))
                if bend>0.0001 {radius=min(radius,9/bend)}
            }
            elevations.append(floor)
        }
        for j in stride(from:n-1,through:pinned,by:-1) {
            elevations[j]=max(elevations[j],elevations[j+1]-slopeLimit*distance(path[j],path[j+1]))
        }
        guard elevations[pinned]<=origin.center.y+0.001 else{return nil}
        var points=[origin.center],at:[Float]=[0],grade:Float=0
        for j in 1...n {
            let d=distance(path[j],path[j-1])
            elevations[j]=max(elevations[j],elevations[j-1]-slopeLimit*d)
            if elevations[j]>ceilings[j] {return nil}
            let p=xyz(path[j],elevations[j])
            grade=max(grade,abs(p.y-elevations[j-1])*100/max(d,0.01))
            at.append(at[j-1]+distance(points[j-1],p));points.append(p)
        }
        let surface=terrainHeights[n]
        let end=RailStation(id:station,center:points[n],tangent:unit(path[n]-path[n-1]),surface:surface,
                            tier:surface-points[n].y>4 ? .subsurface:.viaduct,design:.highSpeedHall,concourse:station,access:[],opening:0,border:RailNeighbour(path[n]))
        let speed=min(maxSpeed,Int(3.6*sqrt(radius*1.15)))
        let link=Track(id:track,a:origin.id,b:station,path:points,stations:at,designSpeed:speed,
                       distance:at[n],grade:grade,radius:radius,cover:1e6,power:powered)
        guard end.valid,link.valid,grade<slopeLimit*100+0.02 else{return nil}
        return (end,link)
    }
}

