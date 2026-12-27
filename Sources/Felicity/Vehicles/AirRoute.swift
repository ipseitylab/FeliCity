import Foundation
import simd

/// City-local altitude envelope for flights. Empty terrain is sampled along
/// the route. Roof cells bound the occupied area of each building.
struct UrbanSky:Sendable {
    private var roofs=[Int:Float]()
    private static let stride:Float=32
    static func key(_ p:V2)->Int{Int(floor(p.x/stride))+Int(floor(p.y/stride))*4096}
    init(_ lots:[Lot],_ land:Land) {
        let d=Self.stride
        for l in lots where !l.damaged {
            let p=Plot(l),extent=abs(p.x)*p.half.x+abs(p.z)*p.half.y+V2(repeating:6)
            let lo=(l.center-extent)/d,hi=(l.center+extent)/d
            let height=l.roof(on:land)
            for z in Int(floor(lo.y))...Int(floor(hi.y)){
                for x in Int(floor(lo.x))...Int(floor(hi.x)){
                    let k=x+4096*z
                    if roofs[k,default:0]<height {roofs[k]=height}
                }
            }
        }
    }
    func ceiling(_ point:V2,_ land:Land)->Float {
        max(land.h(point)+8,roofs[Self.key(point)] ?? 0)
    }
    func roundTrip(_ launch:V3,_ target:V3,model:VehicleModel,terrain:Land,patrol:Bool=false)->Journey {
        let begin=launch.plane,end=target.plane
        let direction=unit(end-begin),right=perp(direction)
        let span=distance(begin,end)
        let drone=model.isDrone
        let rise:Float=drone ? 21:39
        let n=clamp(Int(ceil(span/12)),8,1650)
        let curve:Float=min(drone ? 24:66,span*0.12)
        func sample(_ t:Float,_ sign:Float)->V2 {
            let pitch=sin(t*Float.pi)
            return lerp(begin,end,t)+right*(sign*curve*pitch*pitch)
        }
        var height=max(launch.y,target.y)+rise
        for j in 0...n {
            for s:Float in [-1,1] {
                let p=sample(Float(j)/Float(n),s)
                height=max(height,ceiling(p,terrain)+rise)
            }
        }
        let r:Float=min(max(8,span*0.209),drone ? 30:72)
        if patrol {
            for j in 0..<42 {
                let angle=Float(j)*Float.pi/21
                let p=end+(cos(angle)*right+sin(angle)*direction-right)*r
                height=max(height,ceiling(p,terrain)+rise)
            }
        }
        func risePath(_ from:V3,_ axis:V2)->[V3] {
            (0...11).map {i -> V3 in
                let f=Float(i)/11
                return xyz(from.plane+axis*(0.518*f*f),mixF(from.y,height,f))
            }
        }
        var path=risePath(launch,direction)
        for i in 1..<n {path.append(xyz(sample(Float(i)/Float(n),1),height))}
        if patrol {
            for j in 0...63 {
                let angle=Float(j)*Float.pi/21
                let p=end+(cos(angle)*right+sin(angle)*direction-right)*r
                path.append(xyz(p,height))
            }
        }else{
            path+=risePath(target,-direction).reversed()
        }
        let stop=path.count-1
        if !patrol {path+=risePath(target,-direction).dropFirst()}
        for i in 1..<n {
            let t=1-Float(i)/Float(n)
            let transition:V2=patrol ? right*(2*r*smooth(t)):.zero
            path.append(xyz(sample(t,-1)-transition,height))
        }
        path+=risePath(launch,direction).reversed()
        let metres=zip(path,path.dropFirst()).reduce(Float.zero){$0+simd_distance($1.0,$1.1)}
        return Journey(points:path,roads:[],seconds:metres/max(1,model.airCruise)+model.flightOverhead,stops:patrol ? []:[stop])
    }
}
extension Lot {
    func roof(on land:Land)->Float {
        if edition != nil && wing==nil && customization?.shell==nil {
            switch kind {
            case .stadium,.artMuseum,.waterworks,.treatment,.station,.transformer,.quakeStation,.taxiStand,.airport,.port,.weatherRadar,.forestWatch,.observatory:
                return land.h(center)+BuildingForm(self,born+3).modelHeight+2
            default:
                if leisureSite != nil || industry == .spaceport {
                    return land.h(center)+BuildingForm(self,born+3).modelHeight+2
                }
            }
        }
        let count=customization?.floors ?? appearance?.floors ?? kind.floors
        let rise=Float(count)*(asset != nil ? 3.96:5.32)
        let extra:Float=kind == .wind ? 80:kind == .power ? 54:kind == .tech ? 14:industry?.primary == .industrial ? 28:8
        return land.h(center)+rise+extra
    }
}
