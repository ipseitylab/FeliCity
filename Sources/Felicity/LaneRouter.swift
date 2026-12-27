import simd
import Foundation
import FelicityContracts

struct PathHeap<Element:Sendable>:Sendable {
    private var storage=[(priority:Float,cost:Float,stable:Int,state:Element)]()
    private var sequence=0
    init(capacity:Int=0) {
        if capacity>0 {storage.reserveCapacity(capacity)}
    }
    var isEmpty:Bool{storage.isEmpty}
    mutating func reset() {
        storage.removeAll(keepingCapacity:true)
        sequence=0
    }
    private typealias Item=(priority:Float,cost:Float,stable:Int,state:Element)
    @inline(__always) private func first(_ a:Item,_ b:Item)->Bool {
        if a.priority != b.priority {return a.priority<b.priority}
        if a.cost != b.cost {return a.cost>b.cost}
        return a.stable<b.stable
    }
    mutating func push(_ id:Element,cost:Float,remaining:Float) {
        let item:Item=(cost+remaining,cost,sequence,id)
        sequence+=1
        var i=storage.count
        storage.append(item)
        while i>0 && first(item,storage[(i-1)/2]) {
            storage[i]=storage[(i-1)/2];i=(i-1)/2
        }
        storage[i]=item
    }
    mutating func pop()->(Float,Float,Element)? {
        guard let top=storage.first else{return nil}
        let last=storage.removeLast()
        if !storage.isEmpty {
            var i=0
            while i*2+1<storage.count {
                var c=i*2+1
                if c+1<storage.count && first(storage[c+1],storage[c]){c+=1}
                if first(last,storage[c]){break}
                storage[i]=storage[c];i=c
            }
            storage[i]=last
        }
        return (top.priority,top.cost,top.state)
    }
}

struct LaneStep:Sendable {
    let entry,exit:Int
    let from,to:Float
    let action:Int
}
struct DriveSearch:Sendable {
    var steps:[LaneStep]
    var seconds:Float
    var meters:Float
}
extension LaneTopology {
    private struct Record {
        let cost:Float
        var parent:Int
        let action:Int
        let station:Float
    }
    private struct LabelTable {
        private var keys:[Int]
        private var records:[Record]
        private var touched:[Int]
        private var mask:Int
        private var count:Int=0
        init(capacity:Int=512) {
            keys=[Int](repeating:-1,count:capacity)
            records=[Record](repeating:Record(cost:.infinity,parent:-1,action:-1,station:0),count:capacity)
            touched=[]
            touched.reserveCapacity(capacity/2)
            mask=capacity-1
        }
        mutating func reset() {
            if touched.count*4 < keys.count {
                for i in touched {keys[i] = -1}
            } else {
                keys.withUnsafeMutableBufferPointer { buf in
                    for i in 0..<buf.count {buf[i] = -1}
                }
            }
            touched.removeAll(keepingCapacity:true)
            count=0
        }
        @inline(__always) private static func slot(_ key:Int,_ mask:Int)->Int {
            let h=UInt(bitPattern:key) &* 0x9e3779b97f4a7c15
            return Int(truncatingIfNeeded:(h >> 32) ^ (h >> 48)) & mask
        }
        @inline(__always) func cost(for key:Int)->Float {
            var i=Self.slot(key,mask)
            while true {
                let k=keys[i]
                if k==key {return records[i].cost}
                if k == -1 {return .infinity}
                i=(i+1) & mask
            }
        }
        @inline(__always) func get(_ key:Int)->Record? {
            var i=Self.slot(key,mask)
            while true {
                let k=keys[i]
                if k==key {return records[i]}
                if k == -1 {return nil}
                i=(i+1) & mask
            }
        }
        @inline(__always) mutating func set(_ key:Int,_ record:Record) {
            if (count+1)*3>=(mask+1)*2 {grow()}
            var i=Self.slot(key,mask)
            while true {
                let k=keys[i]
                if k==key {records[i]=record;return}
                if k == -1 {keys[i]=key;records[i]=record;touched.append(i);count+=1;return}
                i=(i+1) & mask
            }
        }
        @inline(never) private mutating func grow() {
            let newCap=(mask+1) << 1
            let newMask=newCap-1
            var newKeys=[Int](repeating:-1,count:newCap)
            var newRecs=[Record](repeating:Record(cost:.infinity,parent:-1,action:-1,station:0),count:newCap)
            touched.removeAll(keepingCapacity:true)
            for old in 0..<(mask+1) {
                let k=keys[old]
                if k == -1 {continue}
                var i=Self.slot(k,newMask)
                while newKeys[i] != -1 {i=(i+1) & newMask}
                newKeys[i]=k
                newRecs[i]=records[old]
                touched.append(i)
            }
            keys=newKeys;records=newRecs;mask=newMask
        }
    }
    private final class SearchScratch:@unchecked Sendable {
        var open=PathHeap<Int>(capacity:256)
        var labels=LabelTable(capacity:512)
        var fallback=[Int:SignalProgram]()
        func reset() {
            open.reset()
            labels.reset()
            fallback.removeAll(keepingCapacity:true)
        }
    }
    private final class ScratchPool:@unchecked Sendable {
        static let shared=ScratchPool()
        private var lock=os_unfair_lock_s()
        private var items=[SearchScratch]()
        func acquire()->SearchScratch {
            os_unfair_lock_lock(&lock)
            let s=items.popLast()
            os_unfair_lock_unlock(&lock)
            if let s {s.reset();return s}
            return SearchScratch()
        }
        func release(_ s:SearchScratch) {
            os_unfair_lock_lock(&lock)
            if items.count<16 {items.append(s)}
            os_unfair_lock_unlock(&lock)
        }
    }
    private func hasPassageFast(
        _ laneID:Int,_ l:DrivingLane,_ userBit:UInt16,_ profile:borrowing TravelProfile,
        _ isCarOrTaxi:Bool,_ isFreight:Bool,
        _ rules:borrowing [Int:Control],_ hasRules:Bool,
        _ closed:borrowing Set<Int>,_ hasClosures:Bool,
        _ hasAvoidRuns:Bool,_ hasAvoidLanes:Bool,_ hasTidal:Bool
    )->Bool {
        if profile.prohibited || ((l.allowed.rawValue & userBit)==0 && !(profile.blueLight && l.emergencyCapable)) {return false}
        if hasAvoidRuns && profile.avoidRuns.contains(l.corridor) {return false}
        if hasClosures && closed.contains(l.road) {return false}
        if hasAvoidLanes && profile.avoidLanes.contains(laneID) {return false}
        if l.loanInlet>=0 && !allowsBorrowing(l.loanInlet,profile,rules) {return false}
        if hasTidal,let style=trafficSettings[l.road],style.reversible(l.number),
           style.flow(l.number,rule:hasRules ? rules[l.road]:nil) != l.sign {return false}
        if !hasRules {return true}
        guard let c=rules[l.road] else{return true}
        if isCarOrTaxi && !c.allowCars {return false}
        if isFreight && !c.allowTrucks {return false}
        return c.speed>0
    }
    private func canChangeFast(
        from src:Int,to dst:Int,meters:Float,_ userBit:UInt16,_ profile:borrowing TravelProfile,
        _ isCarOrTaxi:Bool,_ isFreight:Bool,_ isRail:Bool,
        _ rules:borrowing [Int:Control],_ hasRules:Bool,
        _ closed:borrowing Set<Int>,_ hasClosures:Bool,
        _ hasAvoidRuns:Bool,_ hasAvoidLanes:Bool,_ hasTidal:Bool
    )->Bool {
        let a=lanes[src]
        if src==dst {return hasPassageFast(src,a,userBit,profile,isCarOrTaxi,isFreight,rules,hasRules,closed,hasClosures,hasAvoidRuns,hasAvoidLanes,hasTidal)}
        let b=lanes[dst]
        if a.sign != b.sign || a.corridor != b.corridor || !a.change || !b.change || isRail {return false}
        let available=meters-6
        let side=abs(a.offset-b.offset)
        let clearance:Float=(profile.stock?.long ?? 4.5)>8 ? 6.05:5.04
        if side*clearance+Float(max(0,abs(a.number-b.number)-1))*3>available {return false}
        if a.hasSectionCache && !a.hasReversible && !hasTidal {
            if a.hasDivide,(a.number<a.halfLanes) != (b.number<a.halfLanes) {return false}
            if a.isCustomLayout,let strips=trafficSettings[a.road]?.layout {
                let loOff=min(a.offset,b.offset),hiOff=max(a.offset,b.offset)
                for r in strips where r.center>loOff && r.center<hiOff {
                    if r.strip.kind != .drive && !r.strip.kind.busway {return false}
                }
            }
            for key in min(src,dst)...max(src,dst) {
                let l=lanes[key]
                if l.sign != a.sign || !l.change || !hasPassageFast(key,l,userBit,profile,isCarOrTaxi,isFreight,rules,hasRules,closed,hasClosures,hasAvoidRuns,hasAvoidLanes,false) {return false}
            }
            return true
        }
        return canChange(from:src,to:dst,meters:meters,profile:profile,rules:rules,closed:closed)
    }
    private func arcCostFast(
        _ axis:DrivingLane,_ lane:Int,_ distance:Float,_ profile:borrowing TravelProfile,
        _ policy:Control?,_ load:Int,_ wear:Float,_ hasOccupation:Bool,
        _ isBusOrBlue:Bool,_ isEBike:Bool
    )->Float {
        let speed=max(0.4,min(profile.speed,self.speed(axis,control:policy)))
        let congestion:Float=profile.dynamic ? Float(load)/Float(14*(axis.hasSectionCache ? axis.roadLaneCount:max(1,trafficSettings[axis.road]?.count ?? 1))):0
        let perLane:Float=hasOccupation ? Float(profile.occupation[lane,default:0])/max(1,(runs[axis.corridor].hi-runs[axis.corridor].lo)/9):0
        let v=min(4,max(congestion,perLane))
        let v2=v*v
        let base=distance/speed
        let delay=base*(1+0.15*v2*v2+clamp(wear,0,1)*0.35)
        let fuel=distance*profile.centsPerKilometer*3.6/profile.value
        let discomfort=max(0,min(1,wear))*0.09*base*profile.comfortWeight
        let dedicated:Float=axis.role.busway && isBusOrBlue ? 0.86:
            (isEBike && !axis.role.cycleFacility ? 1.62:1)
        let jitter=profile.variation==0 ? 1:max(0.75,1+(hashF(profile.driverID &* 1949 &+ axis.road)-0.5)*profile.variation)
        return (delay+fuel+discomfort)*dedicated*jitter
    }
    func canChange(from src:Int,to dst:Int,meters:Float,profile:TravelProfile,rules:[Int:Control],closed:Set<Int>)->Bool {
        if src==dst {return hasPassage(src,profile,rules,closed)}
        let a=lanes[src],b=lanes[dst]
        if a.sign != b.sign || a.corridor != b.corridor || !a.change || !b.change || profile.user.isRail {return false}
        let available=meters-6
        let side=abs(a.offset-b.offset)
        let clearance:Float=(profile.stock?.long ?? 4.5)>8 ? 6.05:5.04
        if side*clearance+Float(max(0,abs(a.number-b.number)-1))*3>available {return false}
        let style=trafficSettings[a.road]
        if let style,style.divide>0,(a.number<style.lanes/2) != (b.number<style.lanes/2) {return false}
        if style?.custom==true,let strips=style?.layout {
            for r in strips where r.center>min(a.offset,b.offset) && r.center<max(a.offset,b.offset) {
                if r.strip.kind != .drive && !r.strip.kind.busway {return false}
            }
        }
        for key in min(src,dst)...max(src,dst) {
            let l=lanes[key]
            if l.sign != a.sign && style?.reversible(l.number)==true {continue}
            if l.sign != a.sign || !l.change || !hasPassage(key,profile,rules,closed){return false}
        }
        if !tidal.isEmpty {
            if !hasPassage(src,profile,rules,closed) || !hasPassage(dst,profile,rules,closed) {return false}
        }
        return true
    }
    /// The label is the *entrance lane of a directed corridor*. An exit lane can only
    /// be reached if the clear weaving length and every intervening permission allow it.
    func search(_ origin:Int,_ destination:Int,in g:StreetGraph,profile p:TravelProfile,
                rules:[Int:Control],usage:[Int:Int],wear:[Int:Float],closures:Set<Int>,
                expansionLimit:Int=100000)->DriveSearch? {
        guard g.nodes.indices.contains(origin),g.nodes.indices.contains(destination) else{return nil}
        let a=g.nodes[origin],b=g.nodes[destination]
        guard g.component[a.road]==g.component[b.road], origin != destination || p.originLane != p.destinationLane || p.startOn != nil else{return nil}
        if let anchor=p.startOn,(!lanes.indices.contains(anchor.lane) || !anchor.station.isFinite) {return nil}
        if let anchor=p.finishOn,(!lanes.indices.contains(anchor.lane) || !anchor.station.isFinite) {return nil}
        let starts=p.startOn.map{[lanes[$0.lane].corridor]} ?? corridors(origin,road:a.road)
        let goals=p.finishOn.map{[lanes[$0.lane].corridor]} ?? corridors(destination,road:b.road)
        if starts.isEmpty || goals.isEmpty {return nil}
        let userBit=p.user.bit
        let hasRules = !rules.isEmpty
        let hasUsage = p.dynamic && !usage.isEmpty
        let hasWear = !wear.isEmpty
        let hasClosures = !closures.isEmpty
        let hasAvoidRuns = !p.avoidRuns.isEmpty
        let hasAvoidLanes = !p.avoidLanes.isEmpty
        let hasTidal = !tidal.isEmpty
        let hasOccupation=p.dynamic && !p.occupation.isEmpty
        let emergency=p.user == .rescue
        let hasTurnDelays=p.dynamic && !emergency && !p.turnDelays.isEmpty
        let hasClock=p.clock != nil
        let clockVal=p.clock ?? 0
        let isCarOrTaxi=p.user == .privateCar || p.user == .taxiCab || p.user == .rideHail
        let isFreight=p.user == .freightTruck
        let isRail=p.user.isRail
        let isBusOrBlue=p.user.isBus || p.blueLight
        let isEBike=p.user == .electricCycle
        let laneCount=lanes.count
        let singleGoal=goals.count==1
        let goal0=goals[0]
        let scratch=ScratchPool.shared.acquire()
        defer {ScratchPool.shared.release(scratch)}
        var best=Float.infinity,winner:LaneStep?,expanded=0
        let target=p.finishOn.map{at in
            let lane=lanes[at.lane]
            return g.lanePoint(lane,at:at.station,offset:lane.offset).plane
        } ?? b.xyz.plane
        // A kerb trip on a single section can require two legal U-turns
        // and a return to the initial lane *upstream* of the driveway.
        var winningState = -1
        for r in starts {
            let run=runs[r]
            let startPos=clamp(p.startOn?.station ?? run.unwrap(station[origin]),run.lo,run.hi)
            let isGoalStart=singleGoal ? (r==goal0):goals.contains(r)
            for k in run.lanes {
                let lane=lanes[k]
                guard hasPassageFast(k,lane,userBit,p,isCarOrTaxi,isFreight,rules,hasRules,closures,hasClosures,hasAvoidRuns,hasAvoidLanes,hasTidal) else{continue}
                if let fixed=p.originLane,lane.number != fixed {continue}
                if let live=p.startOn,k != live.lane {continue}
                let key=isGoalStart ? k+laneCount:k
                scratch.labels.set(key,Record(cost:0,parent:-1,action:-1,station:startPos))
                scratch.open.push(key,cost:0,remaining:0)
            }
        }
        let terminal=Float(p.destinationFee)*3600/p.value+p.transferSeconds
        let destStation=station[destination]
        let invHeuristicSpeed=(p.scenic>0 ? 0.43:0.56)/p.speed
        junctions.withUnsafeBufferPointer { jBuf in
            lanes.withUnsafeBufferPointer { lBuf in
            runs.withUnsafeBufferPointer { rBuf in
            turns.withUnsafeBufferPointer { tBuf in
            turnsFrom.withUnsafeBufferPointer { tfBuf in
            let jBase=jBuf.baseAddress!
            let lBase=lBuf.baseAddress!
            let rBase=rBuf.baseAddress!
            let tBase=tBuf.baseAddress!
            let tfBase=tfBuf.baseAddress!
            while let (score,cost,state)=scratch.open.pop() {
                let current=state>=laneCount ? state-laneCount:state
                if score>best || expanded>=expansionLimit {break}
                guard let record=scratch.labels.get(state),record.cost==cost else{continue}
                expanded+=1
                let lane=lBase[current],run=rBase[lane.corridor],sign=lane.sign
                let id=lane.road,rule=hasRules ? rules[id]:nil
                let hasBlockedTurns = !(rule?.blockedTurns.isEmpty ?? true)
                let startPos=record.station
                let exitPoint=run.left(sign)
                let full=max(0,Float(sign)*(exitPoint-startPos))
                let demand=hasUsage ? usage[id,default:0]:0
                let condition=hasWear ? wear[id,default:0]:0
                let weight=p.scenic>0 ? scenicFactor(id,p):1
                let isGoal=singleGoal ? (lane.corridor==goal0):goals.contains(lane.corridor)
                let finish:Float
                let distanceToTarget:Float
                if isGoal {
                    finish=clamp(p.finishOn?.station ?? run.unwrap(destStation),run.lo,run.hi)
                    distanceToTarget=Float(sign)*(finish-startPos)
                } else {
                    finish=0;distanceToTarget = -1
                }
                let laneIsTurningHead=lane.hasSectionCache ? lane.isTurningHead:(trafficSettings[id]?.ending == .turningHead)
                for out in lane.loanInlet<0 ? run.lanes:current..<(current+1) {
                    let exit=lBase[out]
                    guard exit.sign==sign else{continue}
                    let shifts=abs(exit.number-lane.number)
                    if shifts>0 && !canChangeFast(from:current,to:out,meters:full,userBit,p,isCarOrTaxi,isFreight,isRail,rules,hasRules,closures,hasClosures,hasAvoidRuns,hasAvoidLanes,hasTidal) {continue}
                    let penalty=Float(shifts)*(1.9+1.3*p.safetyWeight)
                    if lane.loanInlet<0 && isGoal && distanceToTarget>=0 && (p.finishOn==nil || p.finishOn?.lane==out) && (p.destinationLane==nil || exit.number==p.destinationLane) {
                        if shifts==0 || canChangeFast(from:current,to:out,meters:distanceToTarget,userBit,p,isCarOrTaxi,isFreight,isRail,rules,hasRules,closures,hasClosures,hasAvoidRuns,hasAvoidLanes,hasTidal) {
                            let value=cost+penalty+terminal+weight*arcCostFast(exit,out,distanceToTarget,p,rule,demand,condition,hasOccupation,isBusOrBlue,isEBike)
                            if value<best {
                                best=value;winningState=state;winner=LaneStep(entry:current,exit:out,from:startPos,to:finish,action:-1)
                            }
                        }
                    }
                    let outTurns=tfBase[out]
                    if outTurns.isEmpty {continue}
                    let nextBase=cost+penalty+weight*arcCostFast(exit,out,full,p,rule,demand,condition,hasOccupation,isBusOrBlue,isEBike)
                    if nextBase>=best {continue}
                    let exitSpeed=max(1,speed(exit,control:rule))
                    let exitEmergency=exit.emergencyCapable
                    for action in outTurns {
                        if action==p.avoidTurn {continue}
                        let movement=tBase[action]
                        let nextID=movement.dst,next=lBase[nextID]
                        if ((movement.allowed.rawValue & userBit)==0 && !(p.blueLight && exitEmergency && next.emergencyCapable)) || (hasBlockedTurns && rule!.blockedTurns.contains(next.road)) {continue}
                        if !hasPassageFast(nextID,next,userBit,p,isCarOrTaxi,isFreight,rules,hasRules,closures,hasClosures,hasAvoidRuns,hasAvoidLanes,hasTidal) {continue}
                        if next.loanInlet>=0 {
                            guard let site=borrowLanes[next.loanInlet]?.site,
                                  site.canReach(from:lane,via:exit,meters:full,profile:p) else{continue}
                        }
                        let jIdx=movement.junction
                        let jPtr=jBase + jIdx
                        // Automatic terminal bulbs are local access manoeuvres.
                        // A through route cannot use them to evade turn controls.
                        if jPtr.pointee.isTurningHeadReturn && !p.frontageTrip && !laneIsTurningHead {continue}
                        guard let delay=Crossing.edgeDelay(
                            of:jPtr,
                            local:movement.local,road:id,sign:sign,turn:movement.turn,
                            blueLight:p.blueLight,emergency:emergency,hasClock:hasClock,clock:clockVal,nextBase:nextBase,
                            rules:rules,hasRules:hasRules,junctionIndex:jIdx,fallback:&scratch.fallback
                        ) else{continue}
                        let curveLimit:Float=movement.turn == .through ? p.speed:movement.turn == .turnAround ? 3.5:8
                        let extraTravel=movement.length/min(curveLimit,exitSpeed)
                        let toll=next.road == id || emergency ? 0:Float(rule?.toll ?? 0)*3600/p.value
                        let turnLoss:Float=movement.turn == .through ? 0:movement.turn == .rightTurn ? 0.7:2.2
                        let localDelay=hasTurnDelays ? p.turnDelays[action,default:0]:0
                        let tentative=nextBase+max(delay,localDelay)+extraTravel+toll+turnLoss*p.safetyWeight
                        if tentative>=best || tentative>=scratch.labels.cost(for:nextID) {continue}
                        let nextStart=rBase[next.corridor].entered(next.sign)
                        scratch.labels.set(nextID,Record(cost:tentative,parent:state,action:action,station:nextStart))
                        let heuristic=max(0,distance(jPtr.pointee.centerPlane,target)-80)*invHeuristicSpeed
                        scratch.open.push(nextID,cost:tentative,remaining:heuristic)
                    }
                }
            }
            }}}}}
        guard let last=winner else{return nil}
        var steps=[last],k=winningState,meters=abs(last.to-last.from)
        while let record=scratch.labels.get(k),record.parent>=0 {
            let action=turns[record.action],lane=lanes[action.src],run=runs[lane.corridor]
            guard let entry=scratch.labels.get(record.parent),steps.count<=laneCount else{return nil}
            let exit=run.left(lane.sign)
            let step=LaneStep(entry:record.parent>=laneCount ? record.parent-laneCount:record.parent,exit:action.src,from:entry.station,to:exit,action:record.action)
            steps.append(step);meters+=abs(step.to-step.from)+action.length
            k=record.parent
        }
        if p.scenic>0 && p.user == .privateCar {
            for step in steps {
                let lane=lanes[step.exit],id=lane.road
                let value=arcCostFast(lane,step.exit,abs(step.to-step.from),p,rules[id],
                    hasUsage ? usage[id,default:0]:0,wear[id,default:0],hasOccupation,isBusOrBlue,isEBike)
                best+=value*(1-scenicFactor(id,p))
            }
        }
        return DriveSearch(steps:steps.reversed(),seconds:best,meters:meters)
    }
}
extension StreetGraph {
    /// Parametric lane sample using the same fitted road and tangent as the road mesh.
    func lanePoint(_ lane:DrivingLane,at m:Float,offset:Float)->V3{
        let first:Int,count:Int
        if lane.firstNode>=0 {
            first=lane.firstNode;count=lane.nodeCount
        } else if let f=self.first[lane.road],let c=self.size[lane.road] {
            first=f;count=c
        } else {return .zero}
        let last=first+count-1,length=lanes.station[last]
        let pos=m>length ? (lanes.ring.contains(lane.road) ? m-length:length):m
        var lo=first,hi=last
        while hi>lo+1 {
            let mid=(hi+lo)/2
            if lanes.station[mid]<=pos {lo=mid}else{hi=mid}
        }
        let t=clamp((pos-lanes.station[lo])/max(0.00001,lanes.station[hi]-lanes.station[lo]),0,1)
        let a=nodes[lo],b=nodes[hi]
        let normal=unit(lerp(a.normal,b.normal,t))
        if !blends.isEmpty,let sample=blends[lane.road]?.sample(pos) {
            let lateral=lane.role == .sidewalk ? sample.offset(offset):sample.lane(offset)
            return lerp(a.xyz,b.xyz,t)+xyz(normal*lateral,0.115)
        }
        return lerp(a.xyz,b.xyz,t)+xyz(normal*offset,0.115)
    }
    func materialize(_ route:DriveSearch,profile:TravelProfile,rules:[Int:Control])->Journey? {
        var points=[V3](),roads=[Int](),segments=[Int]()
        var guide=Itinerary(user:profile.user)
        var meters:Float=0
        func add(_ p:V3,road:Int) {
            if let last=points.last {
                let d=distance(p,last)
                if d<0.025 {return}
                meters+=d
            }
            points.append(p);segments.append(road)
        }
        let cap=8192
        guard route.steps.count<cap else{return nil}
        // A diagonal crossing can exceed 46 km. Sample long, constant-offset
        // runs at the actual road knots instead of spending the whole save
        // budget on collinear points. Keep turns, tapers and merges dense.
        let regional=route.meters>16_000
        func cruise(_ lane:DrivingLane,_ from:Float,_ to:Float,_ offset:Float)->Bool {
            guard regional,abs(to-from)>320,lane.firstNode>=0 else{return false}
            let first=lane.firstNode,last=first+lane.nodeCount-1
            guard min(from,to)>=0,max(from,to)<=lanes.station[last] else{return false}
            let direction=to>from ? 1:-1
            let start=direction>0 ? first:last
            var prior=from
            func append(_ pos:Float) {
                let near=min(abs(pos-from),abs(pos-to))<60
                let delta=pos-prior
                let steps=max(1,Int(ceil(abs(delta)/(near ? 4:28))))
                for i in 1...steps {
                    let m=prior+delta*Float(i)/Float(steps)
                    add(lanePoint(lane,at:m,offset:offset),road:lane.road)
                }
                prior=pos
            }
            for i in stride(from:start,through:direction>0 ? last:first,by:direction) {
                let m=lanes.station[i]
                if (m-from)*Float(direction)<=0 {continue}
                if (to-m)*Float(direction)<=0 {break}
                append(m)
            }
            append(to)
            return true
        }
        let steering=SteeringGeometry(profile.user,stock:profile.stock)
        var setback:Float=0,extraTime:Float=0
        for (index,step) in route.steps.enumerated() {
            let lane=lanes.lanes[step.entry],end=lanes.lanes[step.exit]
            let from=step.from+Float(lane.sign)*setback
            setback=0
            var planned:RoadTurnPath?
            if step.action>=0,lanes.turns[step.action].turn == .turnAround {
                let action=lanes.turns[step.action]
                let node=lanes.junctions[action.junction].node
                let link=node.links[action.local]
                if let a=link.points.first,let b=link.points.last {
                    let section=node.arms.first{$0.id==link.from.arm}?.style
                    let cap=section.map{$0.half-0.5*($0.sidewalk(-1)+$0.sidewalk(1))}
                    let depth:Float
                    if node.paved && node.returnPoint==nil {
                        let forward=unit((link.points[1]-a).plane)
                        depth=dot(node.center.plane-(a.plane+b.plane)*0.5,forward)
                    }else{depth=0}
                    planned=RoadTurnPath(separation:distance(a.plane,b.plane),user:profile.user,
                                         terminal:node.returnPoint == .turningHead,cap:cap,depth:depth,stock:profile.stock,aperture:node.divider?.width)
                }
                if let planned,planned.setback>0,index+1<route.steps.count {
                    let next=route.steps[index+1]
                    setback=min(planned.setback,abs(step.to-from)*0.32,abs(next.to-next.from)*0.32)
                }
            }
            let to=step.to-Float(end.sign)*setback
            if roads.last != lane.road {roads.append(lane.road)}
            let start=meters,len=abs(to-from)
            // A detour rejoins at the exact end of the last connector.
            // Its original tail already contains the exit apron.
            if profile.finishOn != nil,step.action<0,len<0.001,!points.isEmpty {break}
            var borrowLead:Float?
            if step.action>=0 {
                let inlet=lanes.lanes[lanes.turns[step.action].dst].loanInlet
                if inlet>=0,let site=lanes.borrowLanes[inlet]?.site {borrowLead=site.stopLead}
            }
            let weaveLength=max(0,len-(borrowLead ?? 0))
            let entryShift=index==0 ? profile.startOn?.berthShift ?? 0:0
            let exitShift=index==route.steps.count-1 ? profile.finishOn?.berthShift ?? 0:0
            let docking=entryShift != 0 || exitShift != 0
            let berth=BerthApproach(from:entryShift,to:exitShift,length:len)
            if step.entry==step.exit {
                add(lanePoint(lane,at:from,offset:lane.offset+entryShift),road:lane.road)
                if docking || !cruise(lane,from,to,lane.offset) {
                    let n=max(1,Int(ceil(len/(docking && len<70 ? 1.6:4))))
                    if points.count+n>cap {return nil}
                    for i in 1...n {
                        let f=Float(i)/Float(n)
                        let shift=docking ? berth.shift(at:len*f):0
                        add(lanePoint(lane,at:mixF(from,to,f),offset:lane.offset+shift),road:lane.road)
                    }
                }
                if points.count>cap {return nil}
                guide.segments.append(.init(entry:step.entry,exit:step.exit,start:start,end:meters,shiftStart:start,shiftEnd:start))
            } else {
                // A single long diagonal across multiple lanes misrepresents
                // both occupancy and the moment a driver can safely merge.
                // Track each adjacent change with a straight settling interval.
                let lo=min(lane.offset,end.offset),hi=max(lane.offset,end.offset)
                let run=lanes.runs[lane.corridor]
                var sweep=[step.entry]
                for k in run.lanes {
                    let middle=lanes.lanes[k]
                    if middle.sign==lane.sign && middle.offset>lo && middle.offset<hi {sweep.append(k)}
                }
                sweep.append(step.exit)
                let sign:Float=end.offset>lane.offset ? 1:-1
                sweep.sort{lanes.lanes[$0].offset*sign<lanes.lanes[$1].offset*sign}
                let count=sweep.count-1
                let fraction=min(weaveLength-3,Float(count)*max(27,profile.speed*2.04))
                guard fraction>=Float(count)*7 else{return nil}
                let lead=max(1,(weaveLength-fraction)*0.28)
                let space=min(5.2,fraction/Float(count)*0.16)
                let window=(fraction-Float(count-1)*space)/Float(count)
                var progress:Float=0
                func sample(_ goal:Float,_ x0:Float,_ x1:Float) {
                    let width=goal-progress
                    if !docking && x0==x1 && cruise(lane,from+Float(lane.sign)*progress,from+Float(lane.sign)*goal,x0) {
                        progress=goal
                        return
                    }
                    let n=max(1,Int(ceil(width/(x0==x1 ? 4:1.65))))
                    for i in 1...n {
                        let f=Float(i)/Float(n)
                        let ease=f*f*f*(10+f*(6*f-15))
                        let station=from+Float(lane.sign)*(progress+f*width)
                        let shift=docking ? berth.shift(at:progress+f*width):0
                        add(lanePoint(lane,at:station,offset:mixF(x0,x1,ease)+shift),road:lane.road)
                    }
                    progress=goal
                }
                add(lanePoint(lane,at:from,offset:lane.offset+entryShift),road:lane.road)
                for j in 0..<count {
                    let a=sweep[j],b=sweep[j+1]
                    let x=lanes.lanes[a].offset,y=lanes.lanes[b].offset
                    let start=j==0 ? start:meters
                    let at=lead+Float(j)*(window+space)
                    sample(at,x,x)
                    let begin=meters
                    sample(at+window,x,y)
                    let finish=meters
                    sample(j==count-1 ? len:at+window+space/2,y,y)
                    if points.count>cap {return nil}
                    guide.segments.append(.init(entry:a,exit:b,start:start,end:meters,shiftStart:begin,shiftEnd:finish))
                }
            }
            if step.action<0 {continue}
            let turn=lanes.turns[step.action]
            let jIdx=turn.junction
            if lanes.junctions[jIdx].node.controlBoundary {continue}
            let isPaved=lanes.junctions[jIdx].isPaved
            let hasReturnPoint=lanes.junctions[jIdx].node.returnPoint != nil
            let link=lanes.junctions[jIdx].node.links[turn.local]
            let inLane=lanes.lanes[turn.src],outLane=lanes.lanes[turn.dst]
            if isPaved,let entryPoint=link.points.first {
                add(entryPoint+V3(0,0.115,0),road:inLane.road)
            }
            let stop=clamp(meters-0.36-lanes.junctions[jIdx].turnMeta[turn.local].stopOffset,start,meters+1.6)
            if let planned,let a=points.last,let last=link.points.last,let first=link.points.first {
                let station=lanes.runs[outLane.corridor].entered(outLane.sign)+Float(outLane.sign)*setback
                let b=setback>0 ? lanePoint(outLane,at:station,offset:outLane.offset):last+V3(0,0.115,0)
                let incoming=(link.points[1]-first).plane
                let curve=planned
                let arc=curve.sample(from:a,to:b,entering:incoming)
                let begin=points.count-1,entry=meters
                guard begin+arc.points.count<=cap else{return nil}
                for p in arc.points.dropFirst() {add(p,road:inLane.road)}
                guard points.count==begin+arc.points.count else{return nil}
                if guide.turns==nil {guide.turns=[]}
                guide.turns!.append(TurnMotion(start:begin,end:points.count-1,changes:arc.changes.map{$0+begin},
                                                station:entry,speed:curve.speed))
                extraTime+=max(0,(meters-entry)/curve.speed-turn.length/3.5)+Float(curve.reversals)*1.35
            }else if let steering,isPaved,(turn.turn == .leftTurn || turn.turn == .rightTurn),
                     turn.staging==nil,let curve=steering.corner(link,node:lanes.junctions[jIdx].node) {
                guard points.count+curve.count<=cap else{return nil}
                let begin=points.count-1,entry=meters
                for p in curve.dropFirst() {add(p+V3(0,0.115,0),road:inLane.road)}
                if guide.turns==nil {guide.turns=[]}
                guide.turns!.append(TurnMotion(start:begin,end:points.count-1,changes:[],station:entry,speed:steering.cornerSpeed))
                extraTime+=max(0,(meters-entry)/steering.cornerSpeed-turn.length/8)
            }else if isPaved || (hasReturnPoint && turn.turn == .turnAround) {
                if points.count+link.points.count/2+1>cap {return nil}
                for index in stride(from:0,to:link.points.count,by:2){add(link.points[index]+V3(0,0.115,0),road:inLane.road)}
            } else {
                let station=lanes.runs[outLane.corridor].entered(outLane.sign)
                let next=lanePoint(outLane,at:station,offset:outLane.offset)
                if let prev=points.last,distance(prev,next)>1.5 {
                    let d=min(8,distance(prev,next)*0.48)
                    let u=nodes[first[inLane.road]!].normal
                    let v=nodes[first[outLane.road]!].normal
                    let a=points.count>1 ? unit((prev-points[points.count-2]).plane) : -perp(u)*Float(inLane.sign)
                    let b = -perp(v)*Float(outLane.sign)
                    for j in 1...6 {
                        let t=Float(j)/6
                        let p=Alignment.cubic(prev.plane,prev.plane+a*d,next.plane-b*d,next.plane,t)
                        add(xyz(p,mixF(prev.y,next.y,t)),road:inLane.road)
                    }
                }
            }
            let fee=link.from.road==link.to.road ? 0:(rules[inLane.road]?.toll ?? 0)
            guide.gates.append(SignalGate(junction:turn.junction,link:step.action,source:link.from,target:link.to,
                               turn:turn.turn,line:stop,exit:max(stop,meters),fee:fee,borrowLead:borrowLead))
        }
        guard points.count>1 && points.count<=cap && meters>0.1 else{return nil}
        guide.distance=meters
        return Journey(points:points,roads:roads,seconds:route.seconds+extraTime,segments:segments,guide:guide,stock:profile.stock)
    }
    func drive(_ from:Int,_ to:Int,profile:TravelProfile,control:[Int:Control]=[:],usage:[Int:Int]=[:],
               wear:[Int:Float]=[:],closures:Set<Int>=[])->Journey? {
        var direct=profile
        direct.scenic=0
        guard let path=lanes.search(from,to,in:self,profile:direct,rules:control,usage:usage,wear:wear,closures:closures) else{return nil}
        if profile.scenic>0 && profile.user == .privateCar,path.meters>90,path.steps.count>1,
           let alternate=lanes.search(from,to,in:self,profile:profile,rules:control,usage:usage,wear:wear,closures:closures),
           alternate.withinLeisureBudget(path),let journey=materialize(alternate,profile:profile,rules:control) {
            return journey
        }
        return materialize(path,profile:direct,rules:control)
    }
}
