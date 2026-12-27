import Foundation
import simd

extension Array where Element==V3 {
    func campusDirection(_ i:Int)->V2 {
        unit((self[Swift.min(i+1,count-1)]-self[Swift.max(0,i-1)]).plane)
    }
    func campusLane(_ i:Int,_ amount:Float)->V3 {
        let tangent=campusDirection(i)
        let taper=smooth(simd_distance(self[i],last!)/6.5)
        return self[i]+xyz(perp(tangent)*amount*taper,0.024)
    }
}
extension DriveTrail {
    /// Approach coordinates are shared with road geometry. Leave an offset
    /// between opposing flows, then taper to the single gate or loading bay.
    mutating func enterGrounds(_ from:V2)->V2 {
        guard let route=drive.approach,route.count>2 else{return from}
        let head=route.campusDirection(1)
        curve(route.campusLane(1,1.25),from,head,reach:5.45)
        for i in 2..<(route.count-1) {put(route.campusLane(i,1.25))}
        return route.campusDirection(route.count-2)
    }
    mutating func leaveGrounds(_ p:V3,from direction:V2,to end:V2,reach:Float=6.47) {
        guard let route=drive.approach,route.count>2 else{curve(p,direction,end,reach:reach);return}
        let last=route.count-2
        curve(route.campusLane(last,-1.25),direction,-route.campusDirection(last),reach:5.45)
        if last>1 {
            for i in stride(from:last-1,through:1,by:-1){put(route.campusLane(i,-1.25))}
        }
        curve(p,-route.campusDirection(1),end,reach:5.45)
    }
}
extension Journey {
    mutating func walkCampus(from start:Lot,to destination:Lot,pace:Float) {
        for atStart in [true,false] {
            let lot=atStart ? start:destination
            guard let path=lot.wing?.approach,path.count>1,let origin=atStart ? points.first:points.last else{continue}
            let grade=path.last!.y
            var legs=path.indices.map{path.campusLane($0,-3.14)+V3(0,0.113,0)}
            let portal=lot.center+perp(lot.tangent)*lot.footprint.y*0.374
            legs.append(xyz(portal,grade+0.031))
            legs.insert(origin,at:0)
            if atStart {legs.reverse()}
            let time=legs.metres/max(0.6,pace)
            var walk=Journey(points:legs,roads:[lot.road],seconds:time,segments:Array(repeating:lot.road,count:legs.count))
            if atStart {walk.join(self);self=walk}
            else {join(walk)}
        }
    }
}
extension Geometry {
    mutating func innerStreet(_ lot:Lot,_ land:Land,_ footprint:inout Set<Int>) {
        guard let path=lot.wing?.approach,path.count>=2 else{return}
        var accumulated:Float=0,previous:Float=0
        for i in 1..<path.count {
            let a=path[i-1],b=path[i]
            let n=perp(path.campusDirection(i-1)),m=perp(path.campusDirection(i))
            let span=distance(a,b)
            accumulated+=span
            func p(_ side:Float,_ y:Float)->V3 {a+xyz(n*side,y)}
            func q(_ side:Float,_ y:Float)->V3 {b+xyz(m*side,y)}
            func surface(_ u:Float,_ v:Float,_ h:Float,_ k:Float,_ tone:Int) {
                quad(p(u,h),q(u,h),q(v,k),p(v,k),tone)
            }
            if span<0.003 {continue}
            let plot=Plot(center:(a.plane+b.plane)*0.5,axis:unit((b-a).plane),half:[span*0.5,3.62])
            cache.estates.clearPath(plot)
            func grade(_ point:V2,_ y:Float)->Float {
                let t=clamp(dot(point-a.plane,plot.x)/span,0,1)
                let level=mixF(a.y,b.y,t)
                let k=distance(point,lerp(a.plane,b.plane,t))
                if k>=6.5{return y}
                return min(y,mixF(level-0.164,y,smooth((k-3.7)/2.8)))
            }
            floor.region.edit(a.plane,b.plane,7,core:land.bed){u,y in grade(u,y)}
            Land.box(a.plane,b.plane,7){j,point in
                if plot.contains(point,extra:2.85){footprint.insert(j)}
                floor[j]=grade(point,floor[j])
            }
            surface(-2.65,2.65,0.006,0.006,0x525456)
            if path.count>=7 {
                let start=accumulated-span
                var phase=floorf(start/4.5)*4.5
                while phase<accumulated {
                    let lo=max(phase,start),hi=min(phase+1.92,accumulated)
                    if hi>lo+0.01 && lo>4.7 && i<path.count-1 {
                        func stripe(_ distance:Float,_ u:Float)->V3 {
                            lerp(p(u,0.026),q(u,0.026),(distance-start)/span)
                        }
                        quad(stripe(lo,-0.046),stripe(hi,-0.046),stripe(hi,0.046),stripe(lo,0.046),0xe0d7bb)
                    }
                    phase+=4.5
                }
            }
            for sign:Float in [-1,1] {
                surface(sign*2.46,sign*2.55,0.024,0.024,0xd6d3bd)
                surface(sign*2.65,sign*2.65,0.003,0.138,0x878683)
                surface(sign*2.65,sign*2.79,0.139,0.139,0xcdcbc4)
                surface(sign*2.79,sign*3.66,0.136,0.136,0xb1aea5)
                surface(sign*3.66,sign*3.66,0.136,-1.12,0x858584)
            }
            if accumulated-previous>22 && i<path.count-2 {
                let pole=p(3.52,0.11),tip=p(3.04,4.52)
                post(pole.plane,pole.y,tip.y,0.066,0x4e5051)
                quad(p(2.8,4.59),p(3.58,4.59),p(3.58,4.45),p(2.8,4.45),0x343538)
                lamps.append(tip)
                previous=accumulated
            }
        }
    }
}
