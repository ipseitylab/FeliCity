import AppKit
import simd

enum SectionMatch {case lane,direction,any}
enum SpeedScope:String,CaseIterable {
    case speedLane,speedFlow,speedBoth
}
enum SpeedUnit:CaseIterable {
    case metric,imperial
    var symbol:String {self == .metric ? "km/h":"mph"}
    private var scale:Double {self == .metric ? 1:1.609344}
    func display(_ kmh:Int)->Int {Int((Double(kmh)/scale).rounded())}
    func reading(_ metresPerSecond:Float)->String {String(format:"%.1f",Double(metresPerSecond)*3.6/scale)}
    func kmh(_ value:Int)->Int {Int((Double(value)*scale).rounded())}
    func label(_ v:Int)->String {v==PostedLimit.unlimited ? "∞":String(display(v))}
    func step(_ speed:Int,_ delta:Int,maximum:Int)->Int {
        if speed==PostedLimit.unlimited {return maximum}
        return clamp(kmh(display(speed)+delta*5),5,maximum)
    }
}

extension AccessSection {
    var classSpeed:Int {PostedLimit.value(0,category:section.kind,control:nil,template:template)}
    func speed(_ lane:Int)->Int {
        let posted=PostedLimit.configured(section,rules,lane:lane,sign:direction(lane))
        return PostedLimit.value(posted,category:section.kind,control:policy,template:template)
    }
    func limit(_ lane:Int,_ speed:Int,scope:SpeedScope)->Road {
        guard (0..<section.count).contains(lane),speed==0 || PostedLimit.validDefault(speed) else{return road}
        var next=road
        let sign=direction(lane)
        if scope == .speedLane {
            var change=order(lane,sign:sign)
            change.speed=speed
            next.setOrder(change)
        }else{
            // An all-lanes edit supersedes earlier individual speeds, but
            // never removes another rule stored in the same span.
            for item in rules where item.lane != nil && item.speed>0 && (scope == .speedBoth || item.sign==sign) {
                var change=order(item.lane,sign:item.sign)
                change.speed=0
                next.setOrder(change)
            }
            for d in [-1,1] where scope == .speedBoth || d==sign {
                guard (0..<section.count).contains(where:{section.sign($0)==d || section.reversible($0)}) else{continue}
                var change=order(nil,sign:d)
                change.speed=speed
                next.setOrder(change)
            }
        }
        return next
    }
    func kerb(_ side:Int)->Float? {
        if let strip=section.layout.first(where:{$0.strip.kind == .parking && ($0.center<0 ? -1:1)==side}) {
            return strip.center
        }
        return section.plainKerb(side).map{Float(side)*($0-0.9)}
    }
    func parking(_ side:Int)->Bool {!rules.contains{$0.sign==side && $0.parking==false}}
    func park(_ side:Int,_ allow:Bool)->Road {
        guard allow || kerb(side) != nil else{return road}
        var next=road
        var rule=order(nil,sign:side)
        rule.parking=allow ? nil:false
        next.setOrder(rule)
        return next
    }
    func correspondingLane(_ index:Int,in target:Section,control:Control?,orientation:Int)->Int? {
        let flow=direction(index),role=section.role(index)
        let origin=(0..<section.count).filter{direction($0)==flow && section.role($0)==role}
        let lanes=(0..<target.count).filter{i in
            let d=target.flow(i,rule:control)
            return (d==0 ? target.sign(i):d)==flow*orientation && target.role(i)==role
        }
        guard let rank=origin.firstIndex(of:index),rank<lanes.count else{return nil}
        return lanes[orientation>0 ? rank:lanes.count-1-rank]
    }
}

extension Network {
    /// Follow only two-arm seams. A real intersection, including a fork,
    /// always ends a Shift edit. A roundabout is its own closed itinerary.
    func controlReach(_ part:AccessSection,plan:Plan)->[(range:RoadRange,orientation:Int)] {
        if part.road.ring {return [(RoadRange(part.road.id,0,part.axis.length),1)]}
        let index=Dictionary(uniqueKeysWithValues:plan.roads.map{($0.id,$0)})
        var result=[(RoadRange,Int)](),visited=Set<Int>()
        var pending=[(part.road,part.axis,(part.limits.from+part.limits.to)/2,1)]
        while let (road,axis,at,orientation)=pending.popLast() {
            guard visited.insert(road.id).inserted else{continue}
            var a:Float=0,b=axis.length
            var ends=[Arm]()
            for k in byRoad[road.id] ?? [] {
                let node=junctions[k]
                guard let arm=node.arms.first(where:{$0.road==road.id}) else{continue}
                if node.continuous,let other=node.arms.first(where:{$0.road != road.id}) {
                    ends.append(other);continue
                }
                let j=clamp(Int(arm.pos),0,axis.path.count-2)
                let station=axis.station(j,clamp(arm.pos-Float(j),0,1))
                if station<at {a=max(a,station)}else{b=min(b,station)}
            }
            result.append((RoadRange(road.id,a,b),orientation))
            for other in ends {
                guard let next=index[other.road],!next.ring,!visited.contains(next.id) else{continue}
                let line=Chainage(design.alignment(next))
                let entry:Float=other.along>0 ? 0:line.length
                let endpoint=line.point(entry)
                let side=distance_squared(axis.point(0),endpoint)<distance_squared(axis.point(axis.length),endpoint) ? -1:1
                guard side<0 ? a<0.05:b>axis.length-0.05 else{continue}
                pending.append((next,line,entry+Float(other.along)*0.01,orientation*side*other.along))
            }
        }
        return result
    }
}

extension Plan {
    mutating func defaultLimit(_ speed:Int,for kind:RoadClass) {
        guard speed==0 || PostedLimit.validDefault(speed) else{return}
        var table=speedDefaults ?? [:]
        table[kind]=speed==0 ? nil:speed
        speedDefaults=table.isEmpty ? nil:table
    }
    /// Partition at pre-existing policy boundaries before editing. Copying
    /// the clicked order across the whole reach would also copy its bans.
    mutating func editSections(_ origin:AccessSection,lane:Int,extended:Bool,network:Network,rules:[Int:Control],
                               matching:SectionMatch = .lane,edit:(AccessSection,Int,Int)->Road)->Set<Int> {
        guard (0..<origin.section.count).contains(lane) else{return []}
        if !extended {
            guard let k=roads.firstIndex(where:{$0.id==origin.road.id}) else{return []}
            let updated=edit(origin,lane,1)
            guard updated != roads[k] else{return []}
            roads[k]=updated
            return [updated.id]
        }
        let reach=network.controlReach(origin,plan:self)
        var changed=Set<Int>()
        let indices=Dictionary(uniqueKeysWithValues:roads.indices.map{(roads[$0].id,$0)})
        for (range,orientation) in reach {
            guard let k=indices[range.road] else{continue}
            let original=roads[k],policy=rules[original.id]
            let mapped:Int
            switch matching {
            case .lane:
                guard let i=origin.correspondingLane(lane,in:original.section,control:policy,orientation:orientation) else{continue}
                mapped=i
            case .direction:
                // The selected outer lane might end at a narrowing. A
                // direction-wide rule still applies to the remaining lanes.
                let sign=origin.direction(lane)*orientation
                let s=original.section
                guard let i=(0..<s.count).first(where:{index in
                    let flow=s.flow(index,rule:policy)
                    return (flow==0 ? s.sign(index):flow)==sign
                }) else{continue}
                mapped=i
            case .any:mapped=0
            }
            let axis=original.id==origin.road.id ? origin.axis:Chainage(network.design.alignment(original))
            var cuts=[range.from]
            cuts+=original.policyBounds.map{$0*axis.length}.filter{$0>range.from+0.01 && $0<range.to-0.01}
            cuts.append(range.to)
            var road=original
            for (a,b) in zip(cuts,cuts.dropFirst()) {
                let section=AccessSection(road,range:RoadRange(road.id,a,b),axis:axis,at:(a+b)*0.5,
                                          policy:policy,template:speedDefaults?[road.section.kind])
                road=edit(section,mapped,orientation)
            }
            if road != original {roads[k]=road;changed.insert(road.id)}
        }
        return changed
    }
}
extension Studio {
    func editSections(_ lane:Int,matching:SectionMatch = .lane,edit:(AccessSection,Int,Int)->Road) {
        guard !busy,let part=rightSection else{return}
        let extend=director.extendSection || NSEvent.modifierFlags.contains(.shift)
        var plan=city.plan
        let changed=plan.editSections(part,lane:lane,extended:extend,network:built.net,rules:city.town.rules,
                                      matching:matching,edit:edit)
        if !changed.isEmpty {commitTraffic(plan,roads:changed)}
    }
    func setSpeed(_ lane:Int,_ speed:Int) {
        guard !busy,let part=rightSection,(0..<part.section.count).contains(lane) else{return}
        focusLane(lane)
        if director.editTemplate {
            var plan=city.plan
            let kind=part.section.kind
            plan.defaultLimit(speed,for:kind)
            commitTraffic(plan,roads:Set(plan.roads.lazy.filter{$0.section.kind==kind}.map(\.id)))
        }else{
            let scope=director.speedScope
            let matching:SectionMatch=scope == .speedLane ? .lane:scope == .speedFlow ? .direction:.any
            editSections(lane,matching:matching){section,i,_ in section.limit(i,speed,scope:scope)}
        }
    }
    func toggleParking(_ side:Int) {
        guard let part=rightSection,let lane=director.source?.lane else{return}
        let enabled = !part.parking(side)
        editSections(lane,matching:.any){section,_,orientation in section.park(side*orientation,enabled)}
    }
}
