import Foundation
import simd

/// A reversible strip remains a single physical lane. Both routable
/// directions are compiled once. At any time at most one can accept trips.
struct Reversal:Codable,Equatable,Hashable,Sendable {
    var start=7,end=10
    var weekdays=false
    var valid:Bool {(0..<24).contains(start) && (0..<24).contains(end) && start != end}
    func active(hour:Int)->Bool {
        let h=hour%24
        let day=(hour/24+(start>end && h<end ? 6:0))%7
        if weekdays && day>=5 {return false}
        return start<end ? (h>=start && h<end):(h>=start || h<end)
    }
}
struct TidalStrip:Sendable {
    let road,slot,sign:Int
    let schedule:Reversal
    var key:Int {road*32+slot}
    func desired(_ hour:Int)->Int {schedule.active(hour:hour) ? -sign:sign}
}

enum PocketKind:String,CaseIterable,Codable,Sendable {case ordinary,turnPocket,throughPocket}
enum HeadStyle:String,CaseIterable,Codable,Sendable {case adaptiveHeads,roundHeads,arrowHeads}
struct Staging:Equatable,Codable,Sendable {
    var kind:PocketKind
    var length=9
    var turn:Maneuver {kind == .turnPocket ? .leftTurn:.through}
    var valid:Bool {(6...24).contains(length)}
}
extension Section {
    func lanePolicy(_ i:Int)->LaneControl {laneControl?[i] ?? LaneControl()}
    func canReverse(_ i:Int)->Bool {
        (0..<count).contains(i) && (role(i) == .drive || role(i) == .bus)
    }
    func reversible(_ i:Int)->Bool {laneControl?[i]?.tidal != nil && canReverse(i)}
    func flow(_ i:Int,rule:Control?)->Int {
        if reversible(i),let state=rule?.directed?[i] {return state}
        return sign(i)
    }
    func direction(_ i:Int,at hour:Int?)->Int {
        let base=sign(i)
        guard let hour,let shift=laneControl?[i]?.tidal,canReverse(i) else{return base}
        if hour<0 {return 0}
        return shift.active(hour:hour) ? -base:base
    }
    func defaultSpeed(_ i:Int,control:Control?=nil,template:Int?=nil)->Int {
        let posted=PostedLimit.configured(self,[],lane:i,sign:sign(i))
        return PostedLimit.value(posted,category:kind,control:control,template:template)
    }
    mutating func configure(_ i:Int,_ value:LaneControl) {
        guard (0..<count).contains(i) else{return}
        var table=laneControl ?? [:]
        if value==LaneControl() {table.removeValue(forKey:i)}else{table[i]=value}
        laneControl=table.isEmpty ? nil:table
    }
    /// Strip edits follow the identity of the travelled strip; a tree
    /// median, pavement or shoulder never consumes a vehicle-lane number.
    mutating func remap(_ source:[Int?]) {
        guard let table=laneControl else{return}
        var result=[Int:LaneControl]()
        for (i,key) in source.enumerated() {
            if let key,let policy=table[key] {result[i]=policy}
        }
        laneControl=result.isEmpty ? nil:result
    }
    var policiesValid:Bool {
        guard let table=laneControl else{return true}
        return table.count<=Self.maxParts && table.allSatisfy{key,value in
            (0..<Self.maxParts).contains(key) && (0...(kind == .rail ? 350:300)).contains(value.limit) &&
            (value.limit==0 || value.limit>=5) && value.tidal?.valid != false &&
            value.permissions?.isSubset(of:.all) != false && value.pocket?.valid != false && (value.tidal==nil || canReverse(key))
        }
    }
}
extension Traffic {
    /// Pre-existing itineraries retain their reservations. New paths cannot
    /// enter a draining strip in either direction. A short all-red clearance
    /// begins only after the last reserved vehicle and its rear have left.
    mutating func updateReversals(_ g:StreetGraph,town:inout Town,force:Bool=false) {
        let strips=g.lanes.tidal
        if force {
            for (id,control) in town.rules where control.directed != nil {
                let active=control.directed?.filter{g.styles[id]?.reversible($0.key)==true} ?? [:]
                var cleaned=control
                cleaned.directed=active.isEmpty ? nil:active
                let standard=Control(speed:g.styles[id]?.kind == .freeway ? 100:50,inheritsSpeed:true)
                if cleaned != control {town.rules[id]=cleaned==standard ? nil:cleaned}
            }
        }
        guard !strips.isEmpty else{clearAfter=nil;return}
        var seeking=[TidalStrip]()
        for lane in strips {
            let current=town.rules[lane.road]?.directed?[lane.slot] ?? lane.sign
            if current != lane.desired(town.hour) {seeking.append(lane)}
        }
        if seeking.isEmpty {clearAfter=nil;return}
        var busy=Set<Int>()
        let keys=Set(seeking.map(\.key))
        func reserve(_ key:Int) {
            guard g.lanes.lanes.indices.contains(key) else{return}
            let l=g.lanes.lanes[key],id=l.road*32+l.number
            if keys.contains(id) {busy.insert(id)}
        }
        for car in running where car.travelsOnRoad && car.kind != 4 {
            guard let plan=car.guide else{continue}
            if let active=car.driver?.weave {reserve(active.lane)}
            // A contraflow vehicle physically occupies both sides of the cut.
            // Its regular guide only contains the inbound side.
            if let run=car.driver?.borrowed,
               let id=g.lanes.borrowByKey[BorrowKey(road:run.road,cut:run.cut)],
               let loan=g.lanes.borrowLanes[id] {
                reserve(loan.approach);reserve(loan.opposite)
            }
            let tail=car.distance-car.dimensions.x/2-1
            for run in plan.segments.dropFirst(max(0,(car.driver?.leg ?? 0)-1)) where run.end>=tail {
                reserve(run.entry);reserve(run.exit)
            }
            if busy.count==keys.count {break}
        }
        var deadlines=(clearAfter ?? [:]).filter{keys.contains($0.key)}
        var changing=Set<Int>()
        for lane in seeking {
            var rule=town.rules[lane.road] ?? Control(speed:g.styles[lane.road]?.kind == .freeway ? 100:50,inheritsSpeed:true)
            let current=rule.directed?[lane.slot] ?? lane.sign,target=lane.desired(town.hour)
            let id=lane.key
            if busy.contains(id) {deadlines.removeValue(forKey:id)}
            else if deadlines[id]==nil {deadlines[id]=simulationTime+0.6}
            let next:Int
            if !busy.contains(id) && (simulationTime==0 || simulationTime+1e-6 >= (deadlines[id] ?? .infinity)) {
                next=target;deadlines.removeValue(forKey:id)
            }else{next=0}
            if next != current {
                var directions=rule.directed ?? [:]
                directions[lane.slot]=next
                rule.directed=directions;town.rules[lane.road]=rule
                if !force && !g.lanes.borrowLanes.isEmpty {changing.insert(lane.road)}
            }
        }
        clearAfter=deadlines.isEmpty ? nil:deadlines
        // A queued compulsory turn cannot drain as an ordinary left. Replan
        // before its pre-signal closes for the entire reversed interval.
        if !changing.isEmpty && g.lanes.borrowLanes.values.contains(where:{ loan in
            let site=loan.site
            return site.required && changing.contains(site.road) &&
                   !site.available(g.lanes.junctions[site.junction].node,rules:town.rules)
        }) {
            revalidate(g,town,roads:changing)
        }
    }
}
extension Junction {
    func permits(_ link:Connector,rules:[Int:Control])->Bool {
        guard let a=arms.first(where:{$0.id==link.from.arm}),
              let b=arms.first(where:{$0.id==link.to.arm}) else{return false}
        return a.style.flow(link.from.lane,rule:rules[a.road]) == -a.along &&
               b.style.flow(link.to.lane,rule:rules[b.road]) == b.along
    }
    func staging(_ end:LaneEnd)->Staging? {
        if let resolvedPockets {return resolvedPockets[end]?.policy}
        return configuredPocket(end)
    }
    func configuredPocket(_ end:LaneEnd)->Staging? {
        let plan=active?.movement(end)?.pocket ?? arms.first{$0.id==end.arm}?.style.laneControl?[end.lane]?.pocket
        return plan?.kind == .ordinary ? nil:plan
    }
}
extension Section {
    func tidalBoundary(_ x:Float)->Bool {
        guard let table=laneControl else{return false}
        for (i,value) in table where value.tidal != nil && (0..<count).contains(i) {
            if abs(abs(x-offset(i))-widthOfLane(i)/2)<0.035 {return true}
        }
        return false
    }
}
