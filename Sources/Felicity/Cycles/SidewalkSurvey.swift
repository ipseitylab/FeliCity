import Foundation
import simd
import FelicityContracts

/// The strip widens the outside of the pavement. It never consumes the
/// existing sidewalk, cycle lane, vehicle lane or shoulder.
struct SidewalkSurvey {
    let net:Network,graph:StreetGraph,estates:EstateIndex
    let town:Town,land:Land
    var stops=[V2]()
    init(_ city:City,_ built:BuiltWorld) {
        self.init(city.town,land:city.land,network:built.net,streets:built.streets,estates:built.geometry.cache.estates)
    }
    init(_ town:Town,land:Land,network:Network,streets:StreetGraph,estates provided:EstateIndex?=nil) {
        self.town=town;net=network;graph=streets;self.land=land
        if let provided {estates=provided}
        else {
            var index=EstateIndex()
            for l in town.lots {
                let drive=PropertyDrive.valid(l) ? l.drivePlan:nil
                index.add(BuiltPlot(outline:Plot(l),lot:l.id,front:l.road,base:0,drive:drive))
                if let drive {index.connect(l,drive)}
            }
            estates=index
        }
        for line in town.lines where !line.mode.passengerRail {stops+=line.stops}
    }
    private struct Projection {
        let road,side:Int
        let at:Float,dist:Float
    }
    private func project(_ p:V2,previous:HireBay?)->Projection? {
        var selected:Projection?
        net.around(p){s in
            if let previous,s.road != previous.road {return}
            guard !s.rail,!s.covered,let first=graph.first[s.road],let count=graph.size[s.road],s.i+1<count else{return}
            let lo=first+s.i,hi=lo+1
            let a=graph.nodes[lo],b=graph.nodes[hi],axis=b.xyz.plane-a.xyz.plane
            let t=clamp(dot(p-a.xyz.plane,axis)/max(0.001,length_squared(axis)),0,1)
            let q=lerp(a.xyz,b.xyz,t).plane
            let sign=dot(p-q,a.normal)<0 ? -1:1
            let d=distance(q,p)
            guard d<(selected?.dist ?? (previous==nil ? s.half+15:2.75)) else{return}
            selected=Projection(road:s.road,side:previous?.side ?? sign,
                at:mixF(graph.lanes.station[lo],graph.lanes.station[hi],t),dist:d)
        }
        return selected
    }
    private struct Edge {
        let center,edge:V3
        let outward:V2
        let node:Int
    }
    private func sample(_ input:Projection,_ distance:Float)->Edge? {
        let road=input.road
        guard let first=graph.first[road],let count=graph.size[road],count>=2,
              let style=graph.styles[road],distance>=1.85,distance<graph.lanes.station[first+count-1]-1.85 else{return nil}
        let stations=graph.lanes.station
        var i=first,j=first+count-1
        while i+1<j {
            let mid=(i+j)/2
            if stations[mid]<distance {i=mid}else{j=mid}
        }
        if graph.structures.contains(i) || graph.structures.contains(j){return nil}
        let a=graph.nodes[i],b=graph.nodes[j]
        let t=clamp((distance-stations[i])/max(0.001,stations[j]-stations[i]),0,1)
        let local=lerp(a.normal,b.normal,t)
        if length_squared(local)<0.81 {return nil}
        let out=unit(local)*Float(input.side)
        let middle=lerp(a.xyz,b.xyz,t)
        let x=Float(input.side)*style.half
        let reach=max(style.half,abs(graph.blends[road]?.sample(distance)?.offset(x) ?? x),
                      style.half+net.extraWidth(road,i-first,sign:Float(input.side)))
        return Edge(center:middle,edge:middle+xyz(out*reach,0.184),outward:out,node:t<0.5 ? i:j)
    }
    private func permitted(_ q:V3,road:Int,margin:Float)->Bool {
        let p=q.plane
        guard land.territory.owns(p,margin:1.5),land.depth(p)<0.068,land.h(p)>0.08,
              abs(land.h(p)-q.y)<1.32,!estates.close(p,within:margin),
              !estates.entrance(p,road:road,margin:max(0.62,margin)) else{return false}
        if net.occupied(p,extra:margin,surface:false){return false}
        return true
    }
    func proposal(_ cursor:V2,size:BaySize,existing:HireBay?=nil,against others:[HireBay]?=nil)throws->HireBay {
        guard let pin=project(cursor,previous:existing),let road=graph.styles[pin.road],
              road.pedestrian,road.sidewalk(pin.side)>=1,road.kind != .freeway,road.kind != .slip,road.kind != .rail,
              road.profile != .bridge,road.profile != .tunnel,!road.barrier else{throw Violation("bikeNeedsWalk")}
        guard let base=sample(pin,pin.at) else{throw Violation("bikeNoRoom")}
        let centre=base.edge.plane
        let zone=town.jurisdiction(centre,fallback:existing?.zone ?? nearestZone(centre))
        if existing==nil && town.cyclePolicy(zone).sharing == .suspended {throw Violation("bikeBannedHere")}
        let nearby=others ?? town.cycling?.bays ?? []
        var junctions=[(V2,Float)]()
        for i in net.byRoad[pin.road] ?? [] {
            let j=net.junctions[i]
            if j.continuous {continue}
            let exclusion=max(j.filletDistance,j.span)
            let meters=distance(j.center.plane,centre)
            if meters<exclusion+6.2 {throw Violation("bikeCrossing")}
            if meters<exclusion+26 {junctions.append((j.center.plane,exclusion+1.6))}
        }
        let id=existing?.id ?? town.cycling?.next ?? 1
        let desired=existing?.capacity ?? size.rawValue
        let minimum=existing?.capacity ?? 4
        // Try full capacity, then shorten symmetrically in pairs. On a
        // narrow verge turn the bikes along the road and space them farther apart.
        for capacity in stride(from:desired,through:minimum,by:-2) {
            for lengthwise in [false,true] {
                let pitch:Float=lengthwise ? 2.12:0.871
                let half:Float=lengthwise ? 0.639:1.107
                let reach=pitch*Float(capacity+2)*0.5
                let vertical=base.edge.y
                if nearby.contains(where:{bay in
                    guard bay.id != id,let surface=bay.strip else{return false}
                    let other=surface.edges
                    return distance(bay.center,centre)<reach+distance(other[0],other[other.count-1])*0.5+1.82
                }) {continue}
                if stops.contains(where:{distance($0,centre)<reach+7.61}) {continue}
                if net.piers.contains(where:{distance($0.top.plane,centre)<reach+$0.radius+2.5}) {continue}
                var edges=[V3](),normal=[V2](),fits=true
                for i in 0...capacity+2 {
                    let d=pin.at-reach+Float(i)*pitch
                    guard let foot=sample(pin,d),dot(foot.outward,base.outward)>0.896 else{fits=false;break}
                    let q=foot.edge+xyz(foot.outward*(half+0.055),0.012)
                    let inner=q-xyz(foot.outward*(half-0.183),0)
                    let outer=q+xyz(foot.outward*(half-0.12),0)
                    guard abs(q.y-vertical)<1.31,
                          !junctions.contains(where:{distance(inner.plane,$0.0)<$0.1}),
                          permitted(inner,road:pin.road,margin:0.081),
                          permitted(outer,road:pin.road,margin:0.121) else{fits=false;break}
                    if let last=edges.last {
                        let span=distance(q.plane,last.plane)
                        if span<pitch*0.876 || span>pitch*1.192 || abs(q.y-last.y)>span*0.108 {fits=false;break}
                    }
                    edges.append(q);normal.append(foot.outward)
                }
                if !fits {continue}
                var marked=[ParkPose](),strays=[ParkPose]()
                for i in 0..<edges.count-1 {
                    let local=unit(normal[i]+normal[i+1])
                    let u=unit((edges[i+1]-edges[i]).plane)
                    let outside=i==0 || i==edges.count-2
                    var axis=lengthwise ? u: -local
                    if outside {
                        let amount:Float=lengthwise ? 0.145:0.208
                        axis=unit(axis+perp(axis)*(i==0 ? amount:-amount))
                    }
                    let p=(edges[i]+edges[i+1])*0.5
                    // Check the whole silhouette, including both tyre ends,
                    // handlebar and basket. Strays use exactly this same test.
                    for t:Float in [-0.894,-0.473,0,0.414,0.914] {
                        let pt=p+xyz(axis*t,0)
                        let r:Float=abs(t)>0.78 ? 0.099:0.348
                        if !permitted(pt,road:pin.road,margin:r) {fits=false;break}
                    }
                    if !fits {break}
                    let grade=(edges[i+1].y-edges[i].y)/distance(edges[i].plane,edges[i+1].plane)
                    let spot=ParkPose(point:p+V3(0,0.016,0),forward:axis,slope:dot(axis,u)*grade)
                    if outside {strays.append(spot)}else{marked.append(spot)}
                }
                guard fits,strays.count==2 else{continue}
                let layout=PaintedBay(node:base.node,stalls:marked+strays,edges:edges,half:half)
                return HireBay(id:id,road:pin.road,side:pin.side,zone:zone,anchor:base.center.plane,size:size,strip:layout)
            }
        }
        throw Violation("bikeNoRoom")
    }
    func nearestZone(_ p:V2)->Int {
        let cell=ParcelIndex.key(p)
        var keys=[Int]()
        for y in -1...1 {for x in -1...1 {
            for i in estates.byCell[cell+x+y*4096] ?? [] where estates.buildings[i].lot>0 {
                keys.append(i)
            }
        }}
        let closest=keys.min{
            distance_squared(estates.buildings[$0].outline.center,p)<distance_squared(estates.buildings[$1].outline.center,p)
        }
        if let closest {
            let id=estates.buildings[closest].lot
            if let lot=town.lots.first(where:{$0.id==id}) {return lot.district}
        }
        return 0
    }
}

extension CycleService {
    /// Automatic development must respect existing public easements. Check
    /// the boundary as well as the curb opening of the proposed property.
    func obstructs(_ lot:Lot)->Bool {
        let outline=Plot(lot)
        let distanceLimit=length(outline.half)+34
        var frontage:EstateIndex?
        for bay in bays {
            guard let strip=bay.strip,distance_squared(bay.center,lot.center)<distanceLimit*distanceLimit else{continue}
            if frontage==nil {
                var opening=EstateIndex()
                if PropertyDrive.valid(lot) {opening.connect(lot,lot.drivePlan)}
                frontage=opening
            }
            for i in 1..<strip.edges.count {
                let p=strip.edges[i-1].plane,q=strip.edges[i].plane
                if outline.touches(p,q,margin:strip.half+0.12) ||
                    frontage?.entrance((p+q)/2,road:bay.road,margin:1.21)==true {return true}
            }
        }
        return false
    }
}
