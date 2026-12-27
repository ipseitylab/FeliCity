import simd
import Foundation

/// Siting pass for populated new-game layouts. All candidates go through the
/// same frontage, boundary, grade, flood and parcel checks as player tools.
/// It never runs when reading a save, importing empty terrain or resuming play.
extension Town {
    mutating func serviceSites(on net:Network,streets g:StreetGraph,land:Land) {
        guard !lots.isEmpty else{return}
        var counts=[Use:Int](),districtsByRoad=[Int:Int](),served=Set<Int>()
        var residents=[V2](),center=V2.zero
        for site in lots {
            counts[site.kind,default:0]+=1
            districtsByRoad[site.road]=site.district
            if site.housing>0 {
                residents.append(site.center);center+=site.center
                if let block=g.component[site.road] {served.insert(block)}
            }
        }
        guard !residents.isEmpty else{return}
        center/=Float(residents.count)
        let ranks=clamp(1+residents.count/135,1,38)
        let primary:[Use]=[.taxiStand,.post,.postHub,.traumaBase,.policeHQ,.hospital,.maintenance,.servicePoint,.warehouse]
        var need=primary.filter{counts[$0]==nil}
        let more=max(0,ranks-max(counts[.taxiStand] ?? 0,1))
        if more>0 {need+=Array(repeating:.taxiStand,count:more)}
        if need.isEmpty {return}

        var parcels=ParcelIndex(lots)
        var streets=[Int]()
        for (i,node) in g.nodes.enumerated() where node.index%2==0 && !g.structures.contains(i) {
            guard let region=g.component[node.road],served.contains(region),let style=g.styles[node.road],
                  style.kind != .rail,style.kind != .freeway,style.kind != .slip,style.profile != .bridge,
                  style.zoning != 0 else{continue}
            streets.append(i)
        }
        guard !streets.isEmpty else{return}
        // Probe a bounded, deterministic sample for each facility. Rotate the
        // search around populated neighbourhoods rather than the map origin.
        for (i,kind) in need.enumerated() {
            let anchor=i==0 ? center:residents[(i*811+residents.count/3)%residents.count]
            let a=BuildingAsset(kind,.district),b=BuildingAsset(kind,.local)
            let big=kind == .traumaBase || kind == .taxiStand || kind == .postHub
            let candidates=big ? [a,b]:[b]
            let batch=min(2048,streets.count)
            var list=[(Float,Int)]()
            list.reserveCapacity(batch)
            for j in 0..<batch {
                let k=streets[(i*523+j*streets.count/batch)%streets.count]
                let node=g.nodes[k]
                let grade=distance_squared(node.xyz.plane,anchor)
                list.append((grade,k))
            }
            list.sort{$0.0==$1.0 ? $0.1<$1.1:$0.0<$1.0}
            site:for model in candidates {
                for (_,k) in list.prefix(model.edition == .district ? 116:336) {
                    let node=g.nodes[k]
                    let district=districtsByRoad[node.road] ?? 0
                    for direction:Float in [-1,1] {
                        let p=node.xyz.plane+node.normal*(direction*6.4)
                        let offer=proposal(p,asset:model,district:district,net:net,streets:g,land:land,
                                           parcels:parcels,free:true)
                        if !offer.valid {continue}
                        var lot=offer.lot
                        lot.born=hour-24;lot.workers=lot.jobs;lot.level=2
                        lot.cash=Int64(max(2_000_000,lot.jobs*26000))
                        lots.append(lot);parcels.add(lot);nextID+=1
                        break site
                    }
                }
            }
        }
    }
}
