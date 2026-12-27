import Foundation
import simd

/// Area policies store upper bounds. A built parcel stores its measured size,
/// so removing the zone or changing its neighbours cannot move its frontage.
struct IndustrialYard:Codable,Hashable,Sendable {
    var width=50,depth=72
    // A launch range reserves its perimeter as part of the real parcel.
    // It must never become an allowable infill size for ordinary factories.
    static func launchRange(_ size:BuildingEdition)->Self {
        size.choose(Self(width:300,depth:225),Self(width:408,depth:306),Self(width:560,depth:420))
    }
    var ordinary:Bool {(19...120).contains(width) && (21...120).contains(depth)}
    var valid:Bool {ordinary || BuildingEdition.allCases.contains{self==Self.launchRange($0)}}
    var size:V2 {V2(Float(width),Float(depth))}
    var area:Int {width*depth}
    func fits(_ asset:BuildingAsset)->Bool {
        if !ordinary {return asset.use == .works && asset.specialization == .spaceport && self==Self.launchRange(asset.edition)}
        return asset.use.primary == .industrial && size.x>=asset.footprint.x && size.y>=asset.footprint.y
    }
    func scale(_ asset:BuildingAsset)->Float {
        // Open buffer land does not staff or maintain a building per square metre.
        if !ordinary {return asset.edition.choose(2.3,3.1,4.2)}
        return sqrt(max(1,Float(area)/(asset.footprint.x*asset.footprint.y)))
    }
    func extraCost(_ asset:BuildingAsset)->Int64 {
        if !ordinary {return Int64(area)*54}
        return Int64(max(0,area-Int(asset.footprint.x*asset.footprint.y)))*280
    }
}

extension BuildingAsset {
    /// Used only for new purchases. A change of licence on a built street
    /// must retain the existing parcel, including in older saves.
    var standardYard:IndustrialYard? {
        switch specialization {
        case .spaceport:return .launchRange(edition)
        case .dryDock:return edition.choose(.init(width:46,depth:66),.init(width:68,depth:92),.init(width:88,depth:120))
        case .displayWorks,.opticsWorks:return edition.choose(.init(width:40,depth:37),.init(width:58,depth:54),.init(width:78,depth:71))
        case .evFactory:return edition.choose(.init(width:48,depth:44),.init(width:80,depth:72),.init(width:112,depth:104))
        case .phoneFactory:return edition.choose(.init(width:40,depth:36),.init(width:58,depth:52),.init(width:84,depth:74))
        default:return nil
        }
    }
}

extension Boundary {
    func intersects(_ plot:Plot)->Bool {
        let extent=abs(plot.x)*plot.half.x+abs(plot.z)*plot.half.y
        guard simd_reduce_min(high-plot.center+extent)>=0,simd_reduce_min(plot.center+extent-low)>=0 else{return false}
        let points=plot.corners
        if points.contains(where:contains) || ring.contains(where:{plot.contains($0)}) {return true}
        for i in ring.indices {
            for j in points.indices where Self.intersects(ring[i],ring[(i+1)%ring.count],points[j],points[(j+1)%4]) {return true}
        }
        return false
    }
}

extension Town {
    /// Only expand a legal frontage. Search rearward, then along the street
    /// keeping one edge close to its neighbour. Recheck the actual snapped
    /// result, including new roads, water, easements and newer zone boundaries.
    func fitYard(_ seed:Lot,at point:V2,area:PlanningArea,later:ArraySlice<PlanningArea>,allocation:Float?,
                 net:Network,streets:StreetGraph,land:Land,parcels:ParcelIndex?)->Lot {
        guard var limit=area.yardLimit,let asset=seed.asset,limit.fits(asset) else{return seed}
        var best=seed
        let initial=seed.footprint
        var size=IndustrialYard(width:Int(initial.x),depth:Int(initial.y))
        func extend(_ key:WritableKeyPath<IndustrialYard,Int>,sign:Float) {
            var low=size[keyPath:key],high=limit[keyPath:key]
            while low<high {
                let mid=(low+high+1)/2
                var yard=size;yard[keyPath:key]=mid
                let offset=(yard.size.x-initial.x)*sign*0.5
                let p=point+seed.tangent*offset
                let plan=proposal(p,asset:asset,district:area.district,net:net,streets:streets,land:land,
                                  parcels:parcels,boundary:area.outline,free:true,yard:yard)
                let lot=plan.lot
                if plan.valid,lot.road==seed.road,dot(seed.tangent,lot.tangent)>0.98,
                   cycling?.obstructs(lot) != true,!later.contains(where:{$0.outline.intersects(Plot(lot))}) {
                    best=lot;size=yard;low=mid
                }else{high=mid-1}
            }
        }
        extend(\.depth,sign:0)
        if let allocation {
            let reserved=Int(allocation/Float(size.depth+2))-4
            limit.width=min(limit.width,max(size.width,reserved))
        }
        extend(\.width,sign:1)
        if size.width<Int(initial.x)+4 {extend(\.width,sign:-1)}
        return best
    }
}
