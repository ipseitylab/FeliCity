import Foundation
import simd

extension Journey {
    /// The last few metres of a service stop are a pull-in at the kerb, with a
    /// continuous tangent on both approaches. Joining also shifts signal and
    /// lane chainages by the full excursion length.
    mutating func unload(_ next:Journey,at lot:Lot,small:Bool) {
        guard points.count>1,next.points.count>1,let a=points.last,let b=next.points.first else{return}
        let toward=unit((a-points[points.count-2]).plane)
        let away=unit((next.points[1]-b).plane)
        let lateral=unit(lot.center-a.plane-toward*dot(lot.center-a.plane,toward))
        let d=distance(a,b)
        if d>26 || returnLink(to:next) != nil {stops.insert(points.count-1);join(next);return}
        let scale:Float=small ? 2.06:3.1
        var path=[V3]()
        if dot(toward,away)<0.37 && d>0.65 {
            let arm=max(scale,min(7,d*0.694))
            let c=a+xyz(toward*arm,0),e=b-xyz(away*arm,0)
            for j in 0...14 {
                let f=Float(j)/14,v=1-f
                let h=v*v*v*a+3*v*v*f*c
                let k=3*f*f*v*e+f*f*f*b
                path.append(h+k)
            }
        }else if d>0.51 {
            for j in 0...6 {path.append(lerp(a,b,Float(j)/6))}
        }else {
            // For through trips, use a slight offset on each side of the
            // stopping point and preserve the original lane's stationing.
            if small && dot(toward,away)>0.96 && points.count>4 && next.points.count>4 {
                var after=next
                for i in 0...2 {
                    let t=Float(3-i)/3
                    let q=points.count-1-i
                    points[q]+=xyz(lateral*(0.591*smooth(t)),0)
                    after.points[i]+=xyz(lateral*(0.591*smooth(t)),0)
                }
                stops.insert(points.count-1);join(after)
            }else{stops.insert(points.count-1);join(next)}
            return
        }
        let road=lot.road
        let metres=zip(path,path.dropFirst()).reduce(Float.zero){$0+simd_distance($1.0,$1.1)}
        let turn=Journey(points:path,roads:[road],seconds:metres/3.7,segments:Array(repeating:road,count:path.count),
                         stops:[path.count/2],guide:Itinerary(user:guide?.user ?? .serviceVan,distance:metres))
        join(turn);join(next)
    }
}

struct CurbRoute {
    let g:StreetGraph
    let t:Town
    let closed:Set<Int>
    let profile:TravelProfile
    func drive(_ from:Int,_ to:Int,leaving a:Lot,entering b:Lot,after leg:Journey?=nil,returning:Bool=false)->Journey? {
        var p=profile
        if let prior=leg?.guide?.segments.last?.exit,g.lanes.lanes.indices.contains(prior) {
            p.originLane=g.lanes.lanes[prior].number
        }
        let origin=g.curb(a,at:from,leaving:true,parking:leg==nil)
        let stop=g.curb(b,at:to,leaving:false,parking:returning)
        return g.curbTrip(from,to,from:origin,to:stop,profile:p,town:t,usage:t.fieldTraffic ?? [:],closed:closed)
    }
}
