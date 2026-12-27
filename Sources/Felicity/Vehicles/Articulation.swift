import simd
import Foundation

struct RunningGear {
    var point:V3,dir:V2,slope:Float
    init(_ front:V3,_ back:V3) {
        let delta=front-back
        point=(front+back)*0.5;dir=unit(delta.plane)
        slope=delta.y/max(0.08,length(delta.plane))
    }
}
extension Move {
    /// Both axles belong to the displayed instant. Sampling them at the
    /// latest physics tick would lift the interpolated body a full step
    /// ahead on an uphill grade, then drop it back at the next tick.
    func roadContact(_ frame:ContactFrame,position:V3,axis:V2,blend:Float)->(height:Float,slope:Float) {
        let sign:Float=reversing ? -1:1
        let roll=driver?.previousPosition == nil ? 0:(blend-1)*rate*0.1
        let front=sampleVehicle(roll+frame.front*sign)
        let back=sampleVehicle(roll+frame.back*sign)
        let span=frame.front-frame.back
        let along=dot((front-back).plane,axis)
        // As the wheels straddle a reversing cusp the chord can collapse.
        // Fade to the centre sample instead of dividing by a short chord.
        let weight=smooth((along/span-0.45)/0.37)
        let slope=(front.y-back.y)/max(span*0.45,along)
        let level=mixF(back.y,front.y,-frame.back/span)
        return (position.y+weight*clamp(level-position.y,-0.14,0.14),weight*slope)
    }

    /// Sample the path behind or ahead of the moving reference, following
    /// adjacent segments. Only the terminal track is extended beyond a stop.
    func sampleVehicle(_ offset:Float)->V3 {
        var i=cursor
        var span=simd_distance(route[i],route[i-1])
        var delta=span*progress+offset
        while delta<0 && i>1 {
            i-=1
            span=simd_distance(route[i],route[i-1]);delta+=span
        }
        while (delta>span || span<0.0001) && i<route.count-1 {
            delta-=span;i+=1
            span=simd_distance(route[i],route[i-1])
        }
        let q=lerp(route[i-1],route[i],delta/max(0.0001,span))
        if let run=driver?.borrowed {return q+xyz(run.offset(distance+offset),0)}
        return q
    }
    func bend(_ model:VehicleModel,blend:Float=1)->Float {
        if model == .courierMoto || model == .courierScooter {
            guard rate>1.2 else{return 0}
            // Sample a short arc around the tyres, using v²/R and a 1 g
            // vertical component. Straighten progressively near a stop.
            let span=clamp(rate*0.408,2.17,6.5)
            let q=sampleVehicle(0).plane
            let a=unit(q-sampleVehicle(-span).plane),b=unit(sampleVehicle(span).plane-q)
            let curvature=cross2(a,b)/span
            return clamp(atan(curvature*rate*rate/9.81),-0.458,0.458)
        }
        guard let joint=RoadCoupling(model) else{return 0}
        if let saved=driver?.joint {return saved.sample(blend)}
        return joint.initial(self,joint.rig(self))
    }
}
extension TrainPosition {
    /// Resolve a bogie's chainage on the whole line so the rear carriages
    /// are still on the inbound track when a cab has crossed a station.
    func location(_ metres:Float,on route:MetroRoute,in railway:Railway)->(V3,Bool)? {
        if !route.links.indices.contains(section) {return nil}
        var k=section
        let forward=(route.links[k]>0) == (direction>0)
        guard var edge=railway.tracks[link] else{return nil}
        var s=(route.links[k]>0 ? progress:edge.distance-progress)+(forward ? metres:-metres)
        for _ in 0..<route.links.count {
            if s<0 && (k>0 || route.circular) {
                k=k>0 ? k-1:route.links.count-1
                guard let prev=railway.tracks[abs(route.links[k])] else{return nil}
                edge=prev;s+=edge.distance
            }else if s>edge.distance && (k+1<route.links.count || route.circular) {
                k=(k+1)%route.links.count;s-=edge.distance
                guard let next=railway.tracks[abs(route.links[k])] else{return nil}
                edge=next
            }else{break}
        }
        let sign:Float=(route.links[k]>0) == forward ? 1:-1
        let (q,d,_)=edge.sample(at:route.links[k]>0 ? s:edge.distance-s)
        let a=railway.stations[edge.a],b=railway.stations[edge.b]
        let hidden=a?.tier.underground==true && b?.tier.underground==true
        let shift=edge.spacing(at:route.links[k]>0 ? s:edge.distance-s,from:a,to:b)
        return (q+xyz(perp(d)*sign*shift,0.17),hidden)
    }
}
extension VehicleModel {
    func consist(_ cars:Int,emit:(VehicleModel,Float,Float,Bool)->Void) {
        let n=clamp(cars,1,12)
        let paired=n>1 && self != .freightLoco
        let carsWithCab=paired ? 2:1
        let centers=Float(n-carsWithCab)
        let overall=Float(carsWithCab)*long+centers*trailer.long+0.12*Float(n-1)
        var position=overall*0.5
        for i in 0..<n {
            let tail=paired && i==n-1
            let body=i==0 || tail ? self:trailer
            position-=body.long*0.5
            emit(body,position,body.long*0.336,tail)
            position-=body.long*0.5+0.12
        }
    }
}
