import Foundation
import simd
import FelicityContracts

extension Plan {
    /// The upgrade tool works on a road, while the layout solver works on a
    /// whole junction. Preserve the chosen movements when only a section has
    /// changed, including movements served by separately drawn approaches.
    func hubCenters(touching id:Int)->[V2] {
        var centers=[V2]()
        func add(_ point:V2) {
            if !centers.contains(where:{distance_squared(point,$0)<1}) {centers.append(point)}
        }
        for road in roads {
            for order in road.crossOrders ?? [] where order.footprint != nil && (road.id==id || order.under==id) {
                add(order.anchor)
            }
            if let r=road.connector,r.diamond,r.touches(id),let bend=r.bend,
               let lower=roads.first(where:{$0.id==r.lower}) {
                add(Chainage(lower.path).point(bend.ground).plane)
            }
        }
        return centers
    }

    func hubBranches(at centers:[V2])->[Road] {
        guard !centers.isEmpty else{return []}
        let hosts=Dictionary(uniqueKeysWithValues:roads.map{($0.id,$0)})
        var axes=[Int:Chainage]()
        return roads.filter { road in
            guard let link=road.connector,let turn=link.bend,let low=hosts[link.lower] else{return false}
            if axes[link.lower]==nil {axes[link.lower]=Chainage(low.path)}
            let q=axes[link.lower]!.point(turn.ground).plane
            return centers.contains(where:{distance_squared($0,q)<4})
        }
    }

    /// The enclosing edit is a transaction. Incompatible carriageway
    /// directions, frontage or insufficient headroom cancel the entire change.
    mutating func refitBranches(_ saved:[Road],land:Land)throws {
        guard !saved.isEmpty else{return}
        let net=try Network(self)
        let hosts=Dictionary(uniqueKeysWithValues:roads.map{($0.id,$0)})
        var planned=roads.compactMap(\.connector),mask=BranchClearance()
        for old in saved {
            try Task.checkCancellation()
            guard var link=old.connector,let turn=link.bend,let l=hosts[link.lower],let h=hosts[link.upper],
                  let pair=CrossSurvey(l,h,near:Chainage(l.path).point(turn.ground).plane),
                  !l.section.driveSide(link.sign).isEmpty,!h.section.driveSide(link.upperSign).isEmpty else{
                throw Violation("rangeRampHost")
            }
            if link.singlePoint {link.lowAt=pair.bottom}
            link.bend?.ground=pair.bottom;link.bend?.deck=pair.top
            link.upperEdge=nil;link.upperShelter=nil
            guard pair.fits(link,net,planned) else{throw Violation("rampConflict")}
            var road=try link.build(l,h,land:land,id:old.id,axes:pair.axes,network:net)
            guard mask.clear(road) else{throw Violation("rampConflict")}
            road.section.laneControl=old.section.laneControl
            road.orders=old.orders
            mask.add(road);planned.append(link);roads.append(road)
        }
    }
}
