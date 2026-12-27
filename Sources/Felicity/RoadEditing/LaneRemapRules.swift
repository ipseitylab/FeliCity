import Foundation

/// Lane numbers are not stable when a reverse-direction lane or a cycle
/// track is added. Match from the centre out by role and direction and drop
/// rules for movements physically removed by the replacement.
struct LaneRemap:Sendable {
    var pairs=[Int:Int]()
    let road:Int
    init(_ old:Section,_ new:Section,_ id:Int) {
        road=id
        for sign in [1,-1] {
            let a=(0..<old.count).filter{old.sign($0)==sign}
            let b=(0..<new.count).filter{new.sign($0)==sign}
            for role in Set(a.map(old.role)) {
                let src=a.filter{old.role($0)==role}
                let dst=b.filter{new.role($0)==role}
                for (from,to) in zip(sign>0 ? src:src.reversed(),sign>0 ? dst:dst.reversed()) {pairs[from]=to}
            }
        }
    }
    func orders(_ old:[SectionOrder]?)->[SectionOrder]? {
        guard let old else{return nil}
        let next=old.compactMap{item->SectionOrder? in
            guard let lane=item.lane else{return item}
            guard let new=pairs[lane] else{return nil}
            var item=item;item.lane=new;return item
        }
        return next.isEmpty ? nil:next
    }
    func junction(_ original:JunctionSettings)->JunctionSettings {
        guard original.roads.contains(road) else{return original}
        func lane(_ end:LaneEnd)->LaneEnd? {
            if end.road != road {return end}
            return pairs[end.lane].map{end.arm.end($0)}
        }
        var next=original
        if var signal=next.signal {
            for i in signal.phases.indices {
                for j in signal.phases[i].heads.indices where signal.phases[i].heads[j].arm.road==road {
                    guard let old=signal.phases[i].heads[j].laneGreens else{continue}
                    var updated=[Int:ArrowSet]()
                    for (index,mask) in old {if let mapped=pairs[index] {updated[mapped]=mask}}
                    signal.phases[i].heads[j].laneGreens=updated.isEmpty ? nil:updated
                }
            }
            next.signal=signal
        }
        next.movements=original.movements.compactMap{item in
            guard let src=lane(item.source) else{return nil}
            var item=item;item.source=src
            if let targets=item.explicit,!targets.isEmpty {
                let actual=targets.compactMap(lane)
                item.explicit=actual.isEmpty ? nil:actual
            }
            return item
        }
        return next
    }
}
extension Plan {
    mutating func remapApproach(_ remap:LaneRemap) {
        junctionSettings=junctionSettings?.map(remap.junction)
    }
}

