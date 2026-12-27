import Foundation
import FelicityContracts
import simd

extension Town {
    /// A parcel reservation consumes its quota at ground-breaking. The bureau
    /// requires a completed hall, even when the hall is already under construction.
    var cityHallEstablished:Bool {
        lots.contains{$0.kind == .cityHall && !$0.damaged && $0.born+3<=hour}
    }

    func institutionIssue(_ use:Use,parcels:ParcelIndex?=nil,relocating:Int?=nil)->String? {
        guard use.uniqueInstitution else{return nil}
        func existing(_ kind:Use)->Int? {
            if let parcels,parcels.count==lots.count {
                guard let i=parcels.institutions[kind] else{return nil}
                if lots.indices.contains(i),lots[i].kind==kind {return i}
            }
            return lots.firstIndex{$0.kind==kind}
        }
        if let found=existing(use),lots[found].id != relocating {return "institutionLimit"}
        if use == .financeBureau,relocating==nil {
            guard let hall=existing(.cityHall),lots[hall].born+3<=hour,!lots[hall].damaged else{return "cityHallRequired"}
        }
        return nil
    }

    /// Only called when starting a new map or a fresh built-in scenario.
    /// Place both lots atomically, without charging the opening treasury or
    /// inventing workers on an unpopulated map.
    mutating func establishGovernment(near start:V2,network:Network,streets:StreetGraph,land:Land)throws {
        let needed=[Use.cityHall,.financeBureau].filter{kind in !lots.contains{$0.kind==kind}}
        guard !needed.isEmpty else{return}
        let initialCount=lots.count,initialID=nextID
        var parcels=ParcelIndex(lots)
        var anchor=parcels.institutions[.cityHall].map{lots[$0].center} ?? start
        let candidates=streets.nodes.indices.filter{i in
            let n=streets.nodes[i]
            guard !streets.structures.contains(i),let style=streets.styles[n.road] else{return false}
            return style.kind != .freeway && style.kind != .slip && style.kind != .rail &&
                   style.profile != .bridge && style.profile != .tunnel && style.zoning != 0
        }
        for kind in needed {
            var ranked:[(Float,Int)]=candidates.map { index in
                let p=streets.nodes[index].xyz.plane
                // Leave the first buildable block in front of the camera free.
                let central=initialCount==0 && distance_squared(p,start)<145*145
                let score=distance_squared(p,anchor)+(central ? 60_000:0)
                return (score,index)
            }
            ranked.sort{a,b in a.0==b.0 ? a.1<b.1:a.0<b.0}
            let before=lots.count
            var lot=BuildingAsset(kind,.district).makeLot(id:nextID,born:hour-24)
            search:for (_,i) in ranked {
                let n=streets.nodes[i]
                guard land.h(n.xyz.plane)>0.2 else{continue}
                let side:Float=dot(anchor-n.xyz.plane,n.normal)<0 ? -1:1
                for sign in [side,-side] {
                    let p=n.xyz.plane+n.normal*(sign*5)
                    if siteIssue(p,lot:&lot,district:0,net:network,streets:streets,land:land,parcels:parcels)==nil {
                        anchor=lot.center
                        lots.append(lot)
                        parcels.add(lot)
                        nextID+=1
                        break search
                    }
                }
            }
            if lots.count==before {
                lots.removeLast(lots.count-initialCount)
                nextID=initialID
                throw Violation("governmentSiteNeeded")
            }
        }
    }
}

extension City {
    @discardableResult
    mutating func prepareNewCity()throws->(network:Network,graph:StreetGraph) {
        try prepareHighways(founding:true)
    }
}
