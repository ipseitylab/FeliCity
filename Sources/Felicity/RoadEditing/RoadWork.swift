import simd
import Foundation
import FelicityContracts

extension Plan {
    /// Transactional on purpose. A selection may cross several drawings and
    /// find a protected boundary or span only at the far end.
    @discardableResult mutating func edit(_ ranges:[RoadRange],mode:DrawMode,style:Section,land:Land,
                        net:Network,town:Town,preserveProfile:Bool=true)throws->RoadAmendment {
        guard (mode == .erase || mode == .replace),!ranges.isEmpty,ranges.count<=128,
              Set(ranges.map(\.road)).count==ranges.count else{throw Violation("pickRoad")}
        var next=self,change=RoadAmendment()
        for var range in ranges {
            try Task.checkCancellation()
            guard let i=next.roads.firstIndex(where:{$0.id==range.road}) else{throw Violation("pickRoad")}
            var original=next.roads[i]
            original.path=net.design.alignment(original)
            let axis=Chainage(original.path)
            guard range.from>=0,range.to<=axis.length+0.01,range.length>0.01 else{throw Violation("pickRoad")}
            if mode == .erase,range.whole(axis),let interior=original.removableApproach(axis) {
                range=interior
            }
            if let border=original.border,border.overlaps(range,length:axis.length),
               mode == .erase || !style.canServeBorder {throw Violation("borderProtected")}
            let erase=mode == .erase
            if erase {change.removed.append(range.line(axis))}
            if range.whole(axis) {
                let prior=next
                try next.editMember(i,mode,style,land,net,town.waterTraffic,preserveProfile:preserveProfile)
                if !erase {
                    let mapping=LaneRemap(original.section,style,range.road)
                    if let slot=next.roads.firstIndex(where:{$0.id==range.road}) {
                        next.roads[slot].orders=mapping.orders(original.orders)
                    }
                    next.remapApproach(mapping)
                    change.remaps[range.road]=mapping
                    change.installed.insert(range.road)
                    change.cost+=next.cost(from:prior,network:net)
                }else{
                    change.divisions.append(RoadDivision(source:range.road))
                }
                continue
            }
            guard !original.ring,original.connector==nil,range.length>=5,
                  range.from<0.01 || range.from>=4.99,axis.length-range.to<0.01 || axis.length-range.to>=4.99
            else{throw Violation("rangeTooClose")}
            let part=try next.divide(original,range,axis,erase:erase,style:style,preserveProfile:preserveProfile,
                                     land:land,town:town,change:&change)
            next.roads.replaceSubrange(i...i,with:part)
            if !erase,change.installed.contains(original.id),
               next.roads.contains(where:{$0.connector?.touches(original.id)==true}) {
                // Keep the new host ID on the entire merge envelope. Refit
                // the ramps to its actual outside lane after both cuts.
                try next.rebuildStack(original.id,land,nil)
            }
        }
        try next.validate()
        change.record(town)
        self=next
        return change
    }

    private mutating func divide(_ road:Road,_ cut:RoadRange,_ axis:Chainage,erase:Bool,style:Section,
                                preserveProfile:Bool,land:Land,town:Town,change:inout RoadAmendment)throws->[Road] {
        let id=road.id
        var spans=[RoadRange]()
        if cut.from>0.01 {spans.append(RoadRange(id,0,cut.from))}
        if !erase {spans.append(cut)}
        if cut.to<axis.length-0.01 {spans.append(RoadRange(id,cut.to,axis.length))}
        var holds=[Float]()
        for r in roads {
            if let ramp=r.connector,ramp.touches(id) {
                let lower=ramp.lower==id
                let tie=lower ? ramp.lowAt:ramp.highAt
                holds.append(contentsOf:[max(0,tie-ramp.taper),min(axis.length,tie+ramp.taper)])
                if let bend=ramp.bend {holds.append(lower ? bend.ground:bend.deck)}
            }
            for order in r.crossOrders ?? [] where order.under==id || r.id==id {
                holds.append(axis.closest(order.anchor))
            }
        }
        let owner=spans.first(where:{s in holds.allSatisfy(s.covers)})
        guard holds.isEmpty || owner != nil else{throw Violation("rangeRampHost")}
        let retained=holds.isEmpty ? spans.max(by:{$0.length<$1.length}):owner
        if let retained,!holds.isEmpty {
            // Socket positions are measured from the host's start.
            for j in roads.indices {
                guard var ramp=roads[j].connector,ramp.touches(id) else{continue}
                if ramp.lower==id {
                    ramp.lowAt-=retained.from;ramp.bend?.ground-=retained.from
                }else{
                    ramp.highAt-=retained.from;ramp.bend?.deck-=retained.from
                }
                roads[j].connector=ramp
            }
        }
        var results=[Road](),division=RoadDivision(source:id)
        for span in spans {
            let key=span==retained ? id:nextID
            if key==nextID {nextID+=1}
            var item=try road.part(span,axis,id:key)
            item.collector=nil
            if key != id {item.crossOrders=nil}
            if span==cut {
                let old=item
                item.section=style
                if item.regionMaintained && item.border==nil {item.group=0}
                if preserveProfile {item.section.keepStructure(of:road.section)}
                if !item.section.allowsMedian {item.openings=nil}
                let mapping=LaneRemap(old.section,item.section,key)
                item.orders=mapping.orders(old.orders)
                change.remaps[key]=mapping
                if let decks=item.reservation?.decks {
                    item.reservation=nil
                    for deck in decks {try item.reserve(for:deck)}
                }
                if !preserveProfile {
                    let start=span.from>0.01,end=span.to<axis.length-0.01
                    item.path=Alignment.grade(item.path.map(\.plane),style,land,
                                              from:start ? item.path.first?.y:nil,to:end ? item.path.last?.y:nil)
                    // The grade tool normally offsets both ends. Taper a partial
                    // lift back to each unedited tie instead of leaving a step.
                    let axis=Chainage(item.path)
                    let a=old.path[0].y-item.path[0].y,b=old.path.last!.y-item.path.last!.y
                    let run=axis.length/(start && end ? 2:1)
                    for j in item.path.indices {
                        let s=axis.stations[j]
                        if start {item.path[j].y+=a*smooth(1-s/run)}
                        if end {item.path[j].y+=b*smooth(1-(axis.length-s)/run)}
                    }
                    try item.fitWaterfront(land,traffic:town.waterTraffic,pinned:(start,end))
                    if zip(item.path,item.path.dropFirst()).contains(where:{
                        abs($0.y-$1.y)>distance($0.plane,$1.plane)*style.designSlope+0.02
                    }) {throw Violation("rangeGrade")}
                }
                if !holds.isEmpty,key==id {
                    let attached=roads.filter{$0.connector?.touches(id)==true}
                    if !attached.allSatisfy({$0.connector?.bend != nil && $0.manual==nil}) || road.reservation != nil {
                        guard item.section.half==old.section.half,item.path==old.path,
                              item.section.count==old.section.count else{throw Violation("rangeRampHost")}
                    }else{
                        guard preserveProfile,item.deckCandidate,item.path==old.path else{throw Violation("rangeRampHost")}
                    }
                }
                if item != old {change.cost+=max(item.construction/5,item.construction-old.construction)}
                change.installed.insert(key)
            }
            results.append(item)
            division.pieces.append(.init(id:key,limits:span,from:axis.spatialDistance(at:span.from),to:axis.spatialDistance(at:span.to)))
        }
        junctionSettings=junctionSettings?.compactMap{division.update($0,axis)}
        for item in results {
            if let mapping=change.remaps[item.id] {remapApproach(mapping)}
        }
        change.divisions.append(division)
        return results
    }
}
