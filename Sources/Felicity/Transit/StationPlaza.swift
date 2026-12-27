import Foundation
import simd

extension Geometry {
    mutating func railAccess(_ city:City,_ net:Network,_ mask:inout Set<Int>) {
        guard let rail=city.town.metro else{return}
        for s in rail.stations.values.sorted(by:{$0.id<$1.id}) {stationWalks(s,city:city,network:net,mask:&mask)}
    }
    mutating func stationWalks(_ s:RailStation,city:City,network:Network,mask:inout Set<Int>) {
        guard s.servesHouse,s.design.modern else{return}
        let intercity=s.design == .highSpeedHall
        let gate:Float=intercity ? 30.91:s.plot.half.y
        let floorY=intercity ? s.center.y-s.tier.altitude+0.12:city.land.h(s.home)+0.14
        for sign:Float in intercity ? [-1,1]:[1] {
            let axis=s.mainAxis,n=perp(axis)*sign
            let p=s.home+n*gate
            guard let h=network.nearest(p,limit:52),
                  let road=city.plan.roads.first(where:{$0.id==h.road}),road.span(at:h.i)==nil,
                  road.section.kind != .rail,road.section.profile != .bridge,
                  dot(unit(h.point.plane-p),n)>0.69 else{continue}
            let section=road.section
            let dist=h.dist-section.half
            if dist<0.02 || abs(h.point.y-floorY)>dist*0.32+0.93 {continue}
            let u=unit(h.point.plane-p)
            let a=xyz(p,floorY),b=xyz(h.point.plane-u*(section.half-0.062),h.point.y+0.216)
            let width:Float=intercity ? 21:s.design == .tripleDeck ? 7.26:3.64
            let rect=Plot(center:(a.plane+b.plane)*0.5,axis:axis,half:[width,dist*0.5+0.3])
            cache.estates.clearPath(rect)
            Land.box(a.plane,b.plane,width+3){i,p in if rect.contains(p,extra:2){mask.insert(i)}}
            let end=dot(axis,h.tangent)>0 ? h.tangent:-h.tangent
            func path(_ t:Float,_ w:Float)->V3 {
                let q=lerp(a,b,t)+xyz(lerp(axis,end,t)*w,0)
                return xyz(q.plane,max(q.y,min(q.y+0.48,floor.height(q.plane)+0.064)))
            }
            let steps=max(1,Int(ceil(dist/2.5)))
            for i in 0..<steps {
                let j=Float(i)/Float(steps),k=Float(i+1)/Float(steps)
                let q=path(j,-width),r=path(j,width),v=path(k,width),t=path(k,-width)
                quad(q,r,v,t,0xb9b4a9)
                for side:Float in [-1,1] {
                    let x=side*width
                    let f=path(j,x),g=path(k,x),height=V3(0,0.85,0)
                    quad(f-height,g-height,g,f,0x928c85)
                    let offset=V3(0,0.016,0)
                    quad(f+offset,g+offset,path(k,x-side*0.24)+offset,path(j,x-side*0.24)+offset,0x6e7474)
                }
                let spacing:Float=intercity ? 7.38:s.design == .tripleDeck ? 3.41:3.26
                for slot in 0..<(intercity ? 6:s.design == .tripleDeck ? 4:2) {
                    let x=(Float(slot)+0.5)*spacing-Float(intercity ? 3:s.design == .tripleDeck ? 2:1)*spacing
                    let off=V3(0,0.019,0)
                    quad(path(j,x-0.15)+off,path(j,x+0.15)+off,path(k,x+0.15)+off,path(k,x-0.15)+off,0xd4b273)
                }
            }
        }
    }
}

extension Geometry {
    /// Recompute the pedestrian landings from the actual swept deck, including
    /// after the player widens, splits or removes a piece of the bridge.
    mutating func terminalWalks(_ path:Chainage,section:Section,town:Town,land:Land,stops:inout StopStreet) {
        let metro=town.rapid.metroHalls
        func landing(_ door:V2,_ front:V2)->(Float,Float,V3)? {
            let at=path.closest(door),p=path.point(at),n=path.normal(at)
            let delta=p.plane-door,side:Float=dot(n,delta)>0 ? -1:1
            let span=dot(front,delta)-section.half
            guard at>2,at<path.length-2,abs(dot(n,front))>0.995,(4...39).contains(span),
                  abs(p.y-land.h(door)-TerminalAccess.rise)<1.7 else{return nil}
            return (at,side,p+xyz(n*(side*(section.half-0.3)),0.23))
        }
        var doors=[(V2,V2)]()
        for station in town.rapid.stations.values.sorted(by:{$0.id<$1.id}) where station.servesHouse &&
            station.design == .highSpeedHall && metro.contains(station.concourse) {
            let t=station.mainAxis
            for sign:Float in [-1,1] {
                let n=perp(t)*sign
                for x:Float in [-25.83,25.83] {doors.append((station.home+t*x+n*24.52,n))}
            }
        }
        for lot in town.lots where lot.wing?.unit == .hubTerminal {
            let n=perp(lot.tangent)
            for x:Float in [-13,13] {doors.append((lot.center+lot.tangent*x+n*35.55,n))}
        }
        for (door,n) in doors {
            guard let (at,side,end)=landing(door,n) else{continue}
            stops.zones.append(.init(side:side,center:at,gate:at,raised:true,shelter:6,island:nil,rapidOffset:nil))
            let start=xyz(door,end.y),normal=xyz(perp(n),0)
            func p(_ x:Float,_ t:Float,_ h:Float)->V3 {lerp(start,end,t)+normal*x+V3(0,h,0)}
            let bays=Int(ceil(distance(start,end)/3.2))
            quad(p(-1.84,0,0),p(1.84,0,0),p(1.84,1,0),p(-1.84,1,0),0xb1b8b9)
            quad(p(-1.84,0,-0.56),p(-1.84,1,-0.56),p(1.84,1,-0.56),p(1.84,0,-0.56),0x718391)
            for side:Float in [-1,1] {
                let x=1.82*side
                for (y,h,c) in [(-0.56,0.08,0xd9dfe0),(0.08,1.08,0x487980),(1.08,1.18,0xcedadb),(2.84,3.09,0xe3e8e9)] as [(Float,Float,Int)] {
                    quad(p(x,0,y),p(x,1,y),p(x,1,h),p(x,0,h),c)
                }
                for j in 1...bays {post(p(x,Float(j)/Float(bays),0).plane,end.y,end.y+3,0.089,0xc6d1d3)}
            }
            quad(p(-1.82,0,3.09),p(1.82,0,3.09),p(1.82,1,3.09),p(-1.82,1,3.09),0x6c979e)
            quad(p(-1.82,0,2.84),p(-1.82,1,2.84),p(1.82,1,2.84),p(1.82,0,2.84),0xbfa182)
            for j in 1...bays {
                let t=Float(j)/Float(bays),a=t-0.16/Float(bays)
                quad(p(-1.84,a,3.12),p(1.84,a,3.12),p(1.84,t,3.12),p(-1.84,t,3.12),0xe4eded)
                if j%3==1 {lamps.append(p(0,t,2.69))}
            }
        }
    }
}
