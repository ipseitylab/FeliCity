import Foundation
import simd

/// Try the original frontage first, then a short slide along it. Never move
/// a building across the street or swap parcels with a neighbour. Preserve
/// the facility ID so households, crews, stock and active jobs stay attached.
extension RoadSetbacks {
    mutating func fit(_ city:City,_ net:Network,_ graph:StreetGraph) {
        guard !after.isEmpty else{return}
        let parcels=ParcelIndex(city.town.lots)
        var surveyed=city.town
        var accepted=[Plot]()
        let work=surveyed.lots.indices.filter{after.contains(surveyed.lots[$0].id)}.sorted{
            let a=surveyed.lots[$0],b=surveyed.lots[$1]
            return a.footprint.x==b.footprint.x ? a.id<b.id:a.footprint.x>b.footprint.x
        }
        for k in work {
            let old=surveyed.lots[k]
            guard let new=surveyed.refitFrontage(old,city.land,net,graph,parcels,accepted) else{continue}
            let move=SiteTransfer(id:old.id,old:Frontage(old),new:Frontage(new))
            moves.append(move)
            after.remove(old.id)
            accepted.append(Plot(new))
            surveyed.lots[k]=new
        }
    }
}

extension Town {
    fileprivate func refitFrontage(_ old:Lot,_ land:Land,_ net:Network,_ graph:StreetGraph,
                                   _ index:ParcelIndex,_ accepted:[Plot])->Lot? {
        let origin=Plot(old),rear = -origin.z
        let level=land.h(old.center)
        let sideLimit=clamp(origin.half.x*0.92,6,20)
        let limit:Float=39
        let height=old.roof(on:land)-level
        let size=origin.half
        let fronts=lots.lazy.filter{$0.id != old.id && $0.wing?.approach != nil}
        func valid(_ site:Lot)->Bool {
            let plot=Plot(site)
            let relief=land.h(site.center)
            guard distance(site.center,old.center)<=limit,abs(relief-level)<4.8,
                  abs(dot(site.center-old.center,origin.x))<=sideLimit,
                  dot(site.center-old.center,rear) >= -0.02,
                  dot(site.tangent,old.tangent)>0.86,
                  !plot.overlapsRoad(net,base:relief,top:relief+height),
                  !index.overlaps(plot,lots,excluding:old.id),
                  !accepted.contains(where:{plot.overlaps($0)}),
                  !estates.contains(where:{$0.flights?.pavements.contains(where:{plot.overlaps($0.plot)})==true}),
                  harbor?.parts.contains(where:{plot.overlaps($0.plot)}) != true,
                  metro?.stations.values.contains(where:{$0.servesHouse && $0.plot.overlaps(plot)}) != true else{return false}
            for p in plot.corners+[site.center,site.center+plot.x*size.x,site.center-plot.x*size.x,
                                     site.center+plot.z*size.y,site.center-plot.z*size.y] {
                if !land.territory.owns(p,margin:1.2) || land.depth(p)>0.12 || land.h(p)<0.18 || abs(land.h(p)-relief)>5.4 {return false}
            }
            return campuses==nil || !fronts.contains(where:{$0.wing?.approach?.intersects(plot)==true})
        }
        // Survey just the nearby ribbons once. This also works when a
        // replacement retained the old ID on another piece of the road.
        var advance:Float=0
        let edge=old.center+origin.z*size.y
        net.around(edge){s in
            if s.covered || s.rail {return}
            let v=(s.b-s.a).plane
            guard abs(dot(unit(v),origin.x))>0.87 else{return}
            let t=clamp(dot(v,edge-s.a.plane)/max(0.001,length_squared(v)),0,1)
            let p=lerp(s.a,s.b,t)
            let gap=dot(edge-p.plane,rear)
            if abs(dot(edge-p.plane,origin.x))>size.x+2 || p.y<level-3 || p.y>level+height+1 ||
                gap < -2 || gap>s.half+0.083 {return}
            let extra=net.extraWidth(s.road,s.i,sign:cross2(v,edge-s.a.plane))
            advance=max(advance,s.half+extra-gap)
        }
        var offsets:[Float]=[0]
        for v:Float in [1,2.5,4,6,8,10,12,15,18,20] where v<=sideLimit {offsets += [-v,v]}
        for shift in offsets {
            for setback:Float in [2.6,1.35,0.48,4,6.5,9,12,16,21,26,32] {
                let retreat=advance+setback
                if retreat>limit {continue}
                var next=old
                next.center+=rear*retreat+origin.x*shift
                guard valid(next) else{continue}
                if old.wing != nil {
                    if let target=relocation(old.id,at:next.center,land:land,net:net,graph:graph,index:index),
                       target.valid,valid(target.lot){return target.lot}
                    continue
                }
                guard let at=graph.streetAccess(next),let style=graph.styles[graph.nodes[at].road] else{continue}
                let node=graph.nodes[at]
                let side=dot(next.center-node.xyz.plane,node.normal)
                if let zone=style.zoning,zone==0 || zone==1 && side>0 || zone==2 && side<0 {continue}
                let gap=abs(side)-style.half-size.y
                if gap<0.2 || gap>20 || abs(node.xyz.y-land.h(next.center))>5.5 {continue}
                next.road=node.road;next.index=node.index
                next.district=jurisdiction(next.center,fallback:old.district)
                if old.engineer.automaticWater {next.attachWater(land)}
                return next
            }
        }
        return nil
    }
}

