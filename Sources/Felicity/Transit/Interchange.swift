import Foundation
import simd
import FelicityContracts

extension Railway {
    func commissioned(_ key:Int)->Bool {tracks.values.contains{$0.a==key || $0.b==key}}
    func platforms(in station:RailStation)->[RailStation] {
        guard let house=station.stationHouse else{return [station]}
        return stations.values.filter{$0.stationHouse==house}.sorted{($0.levelIndex ?? 0)<($1.levelIndex ?? 0)}
    }
    /// Track pairs share a paid concourse, not a block or a signal. A new
    /// alignment can rotate an unconnected pair before its first commission.
    func connection(at p:V2,level:RailLevel,hsr:Bool,pair:Int?=nil)->RailStation? {
        let candidates=stations.values.filter {s in
            s.border==nil && s.design.metro != hsr && (s.tier==level || s.design == .tripleDeck && level.underground)
            && (distance_squared(s.center.plane,p)<1681 || s.design.modern && s.plot.contains(p,extra:3))
        }
        guard let target=candidates.min(by:{a,b in
            let da=distance_squared(a.center.plane,p),db=distance_squared(b.center.plane,p)
            return da==db ? a.id<b.id:da<db
        }) else{return nil}
        if target.design != .tripleDeck {return target}
        let pairs=platforms(in:target)
        if let pair {return pairs.first{$0.levelIndex==pair}}
        return pairs.first{!commissioned($0.id)} ?? pairs.first
    }
    func validateHalls()throws {
        let all=Dictionary(grouping:stations.values.filter{$0.design == .tripleDeck},by:{$0.stationHouse ?? -1})
        for (id,group) in all {
            guard let main=stations[id],main.levelIndex==0,main.stationHouse==id,group.count==3,
                  Set(group.compactMap(\.levelIndex))==Set(0...2) else{throw Violation("badMetro")}
            for p in group {
                guard p.access==main.access,p.concourse==main.concourse,p.portalAxis==main.portalAxis,
                      p.center.plane==main.center.plane,p.surface==main.surface,p.tier==main.tier,
                      abs(main.center.y-p.center.y-12*Float(p.levelIndex ?? -1))<0.01 else{throw Violation("badMetro")}
            }
        }
        for edge in tracks.values {
            guard let a=stations[edge.a],let b=stations[edge.b],
                  a.design.metro==b.design.metro,a.design.metro ? edge.designSpeed<=150:true else{throw Violation("badMetro")}
        }
    }
}
extension RailStation {
    var levels:[RailStation] {
        guard design == .tripleDeck else{return [self]}
        return (0..<3).map{index in
            var other=self
            other.id=id+index;other.stationHouse=id;other.levelIndex=index
            other.center.y-=Float(index*12)
            if index==1 {other.tangent=perp(tangent)}
            if index==2 {other.tangent=unit(tangent+perp(tangent))}
            return other
        }
    }
}
extension Track {
    /// Keep the running rails parallel throughout both platform throats.
    /// Rail geometry, car bogies, line markers and the camera sample the
    /// same function, including the station's extension beyond a terminus.
    func spacing(at s:Float,from a:RailStation?,to b:RailStation?)->Float {
        let l=a?.trackSide ?? 2.35,r=b?.trackSide ?? 2.35
        if l==r{return l}
        let lead=min(67,distance*0.285)
        return mixF(l,r,smooth((s-lead)/max(1,distance-2*lead)))
    }
}
extension TrackEngineer {
    private func houseClear(_ plot:Plot,except:Int?=nil)->Bool {
        guard land.territory.owns(plot.center,margin:1),plot.corners.allSatisfy({
            land.territory.owns($0,margin:1) && land.depth($0)<0.18
        }) else{return false}
        if override{return true}
        if network.map({plot.obstructed(by:$0)})==true {return false}
        if parcels?.overlaps(plot,lots)==true {return false}
        if plot.half.x>60 && lots.contains(where:{plot.overlaps(Plot($0))}) {return false}
        if lines.stations.values.contains(where:{$0.id != except && $0.servesHouse && plot.overlaps($0.plot)}){return false}
        return true
    }
    /// Find an entire dry, buildable rectangle. Prefer a wide entrance on
    /// the sidewalk with its long glass façade facing the public street.
    func hallSite(_ p:V2,along t:V2,design:PlatformType,level:RailLevel)throws->(V2,[V2]) {
        let half=design.footprint*0.5
        if design == .highSpeedHall {
            guard !level.underground else{throw Violation("rapidAbove")}
            let envelope=Plot(center:p,axis:t,half:half)
            guard houseClear(envelope) else{throw Violation("hallSpace")}
            let n=perp(t)
            return (t,[p+n*30,p-n*30,p+n*29+t*36,p-n*29-t*36])
        }
        if design == .tripleDeck && !level.underground {throw Violation("hubBelow")}
        func candidate(_ q:V2,_ dir:V2)->Bool {
            let form=Plot(center:q,axis:dir,half:half)
            if !level.underground && form.touches(p-t*82,p+t*82,margin:9) {return false}
            if !houseClear(form) {return false}
            let y=land.h(q)
            return override || form.corners.allSatisfy{abs(land.h($0)-y)<1.9}
        }
        if let net=network,let hit=net.nearest(p,limit:74) {
            let radius=net.cells[Network.key(hit.point.plane)]?.first(where:{$0.road==hit.road})?.half ?? 9
            let n=perp(hit.tangent),pref:Float=dot(n,p-hit.point.plane)<0 ? -1:1
            for shift:Float in [0,13,-13,26,-26,45,-45,62,-62] {for side:Float in [pref,-pref] {
                let axis=hit.tangent*(-side)
                let q=hit.point.plane+n*side*(radius+half.y+2.1)+hit.tangent*shift
                if candidate(q,axis) {return (axis,[q])}
            }}
        }
        for off:Float in [0,24,-24,42,-42,65,-65] {
            for delta:Float in [0,24,-24,48,-48] {
                let q=p+perp(t)*off+t*delta
                if candidate(q,t){return (t,[q])}
            }
        }
        throw Violation("hallSpace")
    }
}
