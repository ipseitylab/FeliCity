import Foundation
import simd
import SwiftUI
import FelicityContracts

enum TrafficPage:String,CaseIterable,Sendable {
    case turns,phasing,prioritySigns,parkingRules,segmentPolicy,trafficStats,vehicleRights,laneSpeeds
    var sectionTool:Bool {self == .vehicleRights || self == .laneSpeeds || self == .parkingRules || self == .segmentPolicy}
}
struct TrafficSelection {
    var page:TrafficPage = .turns
    var level:PickLevel = .visibleRoad
    var turnSlot:MedianOpening?
    var openingReference:OpeningReference?
    var stack:StackChange?
    var pickRampHost:Int?
    var locating=false
    var center:V3?
    var source:LaneEnd?
    var phase=0
    var editingTiming=false
    var straightPreset:(before:JunctionSettings,after:JunctionSettings)?
    var signalCopy:SignalCopy?
    var signalGroup=Set<Int>()
    var lightSwitch=false
    var scopeAll=false
    var speedScope:SpeedScope = .speedLane
    var speedUnit:SpeedUnit = .metric
    var editTemplate=false
    var extendSection=false
    var previewLights=true
    var cursor:V2?
}
extension Junction {
    func port(_ end:LaneEnd) -> V3 {
        guard let a=arms.first(where:{$0.id==end.arm}),end.lane>=0,end.lane<a.style.count else{return center}
        let tangent=a.mouth?.tangent ?? a.outward
        let start=a.mouth?.stop ?? (center.plane+a.outward*(span*1.8))
        return xyz(start+perp(tangent)*Float(a.along)*a.style.offset(end.lane),center.y+0.33)
    }
    var inputs:[LaneEnd] {
        arms.flatMap{a in JunctionBuilder.lanes(a,incoming:true).map{a.id.end($0)}}
    }
    var outputs:[LaneEnd] {
        arms.flatMap{a in JunctionBuilder.lanes(a,incoming:false).map{a.id.end($0)}}
    }
    func choices(_ end:LaneEnd)->[LaneEnd] {
        guard let src=arms.first(where:{$0.id==end.arm}),end.lane>=0 && end.lane<src.style.count else{return []}
        return outputs.filter{target in
            guard let dst=arms.first(where:{$0.id==target.arm}) else{return false}
            return (entry(src.id).uTurns || src.id != dst.id)
                && JunctionBuilder.compatible(src.style.role(end.lane),dst.style.role(target.lane))
        }
    }
    func defaultsForLane(_ source:LaneEnd)->ArrowSet {
        if let arrows=active?.movement(source)?.arrows {return arrows}
        var result=ArrowSet()
        for link in links where link.from==source {result.permit(turn(link),true)}
        return result
    }
    func signalState(_ s:LaneEnd,clock:Double,rules:[Int:Control],sensed:DetectorClock?=nil)->SignalAspect {
        guard let signals=program(rules) else{return .off}
        var result=SignalAspect.red
        for l in links where l.from==s {
            let current=signals.aspect(s.arm,turn(l),at:clock,clock:sensed,lane:s.lane)
            if current == .green {return .green}
            if current == .amber {result = .amber}
        }
        return result
    }
}
extension Traffic {
    /// Traverse only affected routes when a network policy is edited. A vehicle that is
    /// already crossing retains its entry reservation until the rear axle clears.
    mutating func revalidate(_ g:StreetGraph,_ town:Town,roads:Set<Int>?=nil,land:Land?=nil,refit:Set<Int>=[],preserveStaging:Bool=false) {
        // Re-use the same bank geometry as the departure scheduler. A
        // garage can move even when the set of affected lane IDs is empty.
        let hasBays = !parked.isEmpty || running.contains{$0.driver?.parking != nil}
        let inventory=hasBays ? ParkingIndexCache.shared.get(graph:g,town:town,land:land):nil
        if let inventory {dropInvalidBays(inventory,town:town,graph:g)}
        var rejected=0,reroutes=0
        let access=g.policies(town)
        let ports=g.highwayPorts(town)
        let blocked=Set(town.incidents.keys).union(town.lift.filter{$0.value}.keys)
        for i in running.indices {
            var m=running[i]
            guard m.travelsOnRoad,m.route.count>=2 else{continue}
            var moved=false
            if let prior=m.driver?.parking,prior.key>0,let inventory {
                guard let fresh=inventory.resite(prior) else {
                    resolve(m,interrupted:true);running[i].rate = -1;rejected+=1;continue
                }
                moved=prior.position != fresh.position || prior.facing != fresh.facing || prior.road != fresh.road
                m.driver?.parking=fresh
                running[i]=m
            }
            if let ticket=m.driver?.parking,ticket.unmarked==true,!g.fitsKerb(ticket.key,ticket.position,m.dimensions.y) {
                resolve(m,interrupted:true);running[i].rate = -1;rejected+=1;continue
            }
            if !moved,let changed=roads,let guide=m.guide,!guide.gates.contains(where:{changed.contains($0.source.road) || changed.contains($0.target.road)}),!changed.contains(m.road){continue}
            var profile=TravelProfile(user:m.driver?.hire != nil ? .cyclist:m.roadUser,stock:m.model,driverID:m.driver?.id ?? 0,dispatched:m.dispatchedResponder)
            let power=m.power ?? m.bodyModel(line:nil,town:town)?.power ?? .batteryDrive
            _=access.restrict(&profile,mode:m.vehicleClass,power:power)
            let shouldReplace:Bool
            if let plan=m.guide {
                let index=m.driver?.gate ?? 0
                let validity=plan.gates.dropFirst(max(0,index)).allSatisfy{gate in
                    if gate.link<0 {return g.lanes.junctions.indices.contains(gate.junction)}
                    guard g.lanes.turns.indices.contains(gate.link) else{return false}
                    let e=g.lanes.turns[gate.link],j=g.lanes.junctions[e.junction]
                    let x=j.node.links[e.local]
                    return e.junction==gate.junction && x.from==gate.source && x.to==gate.target &&
                        g.lanes.permits(e,profile) && town.rules[x.from.road]?.blockedTurns.contains(x.to.road) != true
                }
                let validLanes=plan.segments.dropFirst(max(0,m.driver?.leg ?? 0)).allSatisfy{step in
                    for key in [step.entry,step.exit] {
                        guard g.lanes.lanes.indices.contains(key) else{return false}
                        let occupied=g.lanes.lanes[key]
                        if occupied.loanInlet>=0 {
                            // An admitted car owns the crossover through the
                            // exit. Only uncommitted arrivals need a detour.
                            if let active=m.driver?.borrowed,
                               g.lanes.borrowLanes[occupied.loanInlet]?.site.matches(active)==true {continue}
                        }else if town.rules[occupied.road]?.directed?[occupied.number]==0 && !blocked.contains(occupied.road) {continue}
                        if !g.lanes.hasPassage(key,profile,town.rules,blocked) {return false}
                    }
                    return true
                }
                shouldReplace = !validity || !validLanes || (roads==nil && !m.alignment.allSatisfy{g.first[$0] != nil})
            } else {shouldReplace=m.alignment.contains{g.first[$0]==nil}}
            let realigned=(!preserveStaging || m.driver?.stageStop==nil) && m.stillUses(refit)
            if !shouldReplace && !realigned && !moved {continue}
            if m.line>0,let line=town.lines.first(where:{$0.id==m.line}),let land {
                if let trip=m.rerunLine(line,graph:g,town:town,land:land) {
                    running[i]=trip;reroutes+=1
                }else{
                    resolve(m,interrupted:true);running[i].rate = -1;rejected+=1
                }
                continue
            }
            if m.highway?.through==true {
                if let next=m.refitThrough(g,town:town,ports:ports,usage:counts,closed:blocked,clock:simulationTime) {
                    running[i]=next;reroutes+=1
                }else{
                    running[i].rate = -1;rejected+=1
                }
                continue
            }
            guard var path=m.remainingTrip(g,town,profile,counts,blocked) else{
                // A disconnected trip returns to its owner for rescheduling.
                resolve(m,interrupted:true);running[i].rate = -1;rejected+=1;continue
            }
            if let ticket=m.driver?.parking {
                if let drive=inventory?.driveway(ticket.key) {
                    path.enter(drive,slot:ticket.key&4095)
                }else if let site=inventory?.marked(ticket.key,near:ticket.position.plane) {
                    guard path.parallelPark(site,car:m.model ?? .cirrus,leaving:false) else {
                        resolve(m,interrupted:true);running[i].rate = -1;rejected+=1;continue
                    }
                }else if ticket.unmarked==true {path.parkAt(ticket)}
                else {resolve(m,interrupted:true);running[i].rate = -1;rejected+=1;continue}
            }
            guard let rerouted=m.refitted(path) else{
                resolve(m,interrupted:true);running[i].rate = -1;rejected+=1;continue
            }
            running[i]=rerouted;reroutes+=1
        }
        if rejected>0 || reroutes>0 {
            running.removeAll{$0.rate<0}
            var c=meter;c.deniedTurns+=rejected;c.recovery+=reroutes;c.abandonedTrips+=rejected;counters=c
        }
        // Evict through the same owner ledger as a demolished parking lot.
        // A signal edit on this road does not itself move a parked car.
        let orphaned=parked.compactMap{key,car->Int? in
            if g.first[car.road]==nil {return key}
            if car.unmarked==true && !g.fitsKerb(key,car.pose.xyz3,car.model?.width ?? 1.91) {return key}
            return nil
        }
        for key in orphaned {vacate(key)}
    }
}
extension City {
    mutating func validateTrips(_ graph:StreetGraph,affected:Set<Int>?=nil,previous:StreetGraph?=nil,network:Network?=nil) {
        traffic.joinDepartures()
        defer{traffic.separateDepartures()}
        if let previous {traffic.rebind(from:previous.lanes,to:graph.lanes)}
        traffic.queues=nil
        traffic.reconcileClocks(graph.lanes)
        traffic.updateReversals(graph,town:&town,force:true)
        reviewTransit(graph,network:network)
        let rebuilt=previous.map{graph.displacedRoutes(since:$0)} ?? []
        // Run indices are dense and may be reused by a completely different
        // road. Only transfer history between unchanged physical corridors.
        if let previous {
            if !roadFlow.isEmpty && roadFlow.count==previous.lanes.runs.count {
                var next=Array(repeating:LinkMeter(),count:graph.lanes.runs.count)
                for (id,runs) in graph.lanes.byRoad where !rebuilt.contains(id) {
                    guard let prior=previous.lanes.byRoad[id] else{continue}
                    for (i,j) in zip(runs,prior) {next[i]=roadFlow[j]}
                }
                roadFlow=next
            }else{roadFlow=[]}
            for id in rebuilt {
                traffic.roadVolumes?[id]=nil
                town.fieldTraffic?[id]=nil
            }
        }else if roadFlow.count != graph.lanes.runs.count {roadFlow=[]}
        traffic.revalidate(graph,town,roads:previous==nil ? affected:nil,land:land,refit:rebuilt)
    }
}
extension Studio {
    // Keep the selection on the physical strip when an edit changes its
    // direction. A stale approach would edit the other side of the road.
    func alignTrafficSelection() {
        guard let source=director.source,let section=built.streets.styles[source.road],
              section.canReverse(source.lane) else{return}
        let flow=section.flow(source.lane,rule:city.town.rules[source.road])
        guard flow != 0,flow != -source.along else{return}
        let end=ArmID(road:source.road,along:-flow).end(source.lane)
        if !director.page.sectionTool,let node=signalNode,!node.inputs.contains(end) {
            director.source=node.inputs.first{$0.arm==source.arm} ?? node.inputs.first
        }else{director.source=end}
    }
    var signalIndex:Int? {
        guard let p=director.center else{return nil}
        return built.net.junctions.firstIndex{distance_squared($0.center,p)<0.16}
    }
    var signalNode:Junction? {signalIndex.map{built.net.junctions[$0].live(city.town.rules)}}
    func selectJunction(_ i:Int,point:V2?=nil) {
        if director.turnSlot != nil {endOpening()}
        guard built.net.junctions.indices.contains(i) else{return}
        let node=built.net.junctions[i].live(city.town.rules)
        let query=point ?? node.center.plane
        director.center=node.center;director.straightPreset=nil
        director.source=node.inputs.min{distance_squared(node.port($0).plane,query)<distance_squared(node.port($1).plane,query)}
        director.phase=node.active?.signal?.heldPhase ?? 0;director.cursor=query;roadID=director.source?.road
    }
    func trafficClick(_ p:V2) {
        message=""
        if director.page.sectionTool && director.page != .segmentPolicy {chooseAccess(p,screen:cursorScreen);return}
        if pickRampStation(p) {return}
        if director.stack != nil {dismissRamp()}
        if moveOpening(p) {return}
        if director.turnSlot != nil {endOpening()}
        if let node=signalNode,let first=director.source,director.page == .turns {
            let ports=node.inputs+node.choices(first)
            if let closest=ports.min(by:{distance_squared(node.port($0).plane,p)<distance_squared(node.port($1).plane,p)}),
               distance(node.port(closest).plane,p)<2.2 {
                portClick(closest);return
            }
        }
        if selectOpening(at:p) {return}
        if director.page == .segmentPolicy {chooseAccess(p,screen:cursorScreen);return}
        if let index=built.net.junctions.indices.min(by:{distance_squared(built.net.junctions[$0].center.plane,p)<distance_squared(built.net.junctions[$1].center.plane,p)}),
           distance(built.net.junctions[index].center.plane,p)<max(45,built.net.junctions[index].span*2.6) {
            if let tie=built.net.junctions[index].rampTies?.min(by:{a,b in
                distance_squared(rampEnd(a),p)<distance_squared(rampEnd(b),p)
            }) {selectDeck(tie.host);beginRamp(tie.branch);return}
            selectJunction(index,point:p)
            if director.page == .phasing,director.lightSwitch,let selected=signalNode,
               selected.streetProgram != nil || selected.active?.signal != nil {
                let turnOn=selected.program(city.town.rules)==nil
                signalEdit{$0.enabled=turnOn}
            }
            return
        }
        if let hit=built.net.nearest(p,limit:34),let road=city.plan.roads.first(where:{$0.id==hit.road}),road.section.count>0 {
            let offset=dot(p-hit.point.plane,perp(hit.tangent))
            let lane=(0..<road.section.count).min{abs(road.section.offset($0)-offset)<abs(road.section.offset($1)-offset)} ?? 0
            roadID=hit.road;director.center=nil
            if director.page != .prioritySigns {director.page = .segmentPolicy}
            let dir=road.section.flow(lane,rule:city.town.rules[hit.road])
            director.source=LaneEnd(road:hit.road,lane:lane,along:dir==0 ? -road.section.sign(lane):-dir)
            director.cursor=hit.point.plane
            return
        }
        toast("pickNode")
    }
    func portClick(_ end:LaneEnd) {
        guard let node=signalNode else{return}
        if node.inputs.contains(end) {
            director.source=end;director.cursor=node.port(end).plane;roadID=end.road;return
        }
        guard let src=director.source,node.choices(src).contains(end) else{return}
        let active=node.links.filter{$0.from==src}.map(\.to)
        changeIntersection { config in
            config.modify(src){r in
                var ids=r.explicit ?? active
                if ids.contains(end){ids.removeAll{$0==end}}else{ids.append(end)}
                r.arrows=nil;r.explicit=ids
            }
        }
    }
    func changeIntersection(_ rebuild:Bool=true,_ body:(inout JunctionSettings)->Void) {
        guard let node=signalNode else{return}
        var c=node.settings
        body(&c)
        guard c.valid else{toast("invalidSignal");return}
        var plan=city.plan;plan.set(c,at:node)
        commitTraffic(plan,roads:Set(c.roads),rebuild:rebuild)
    }
    func commitTraffic(_ plan:Plan,roads:Set<Int>,rebuild:Bool=true) {
        guard !busy,plan != city.plan else{return}
        do {
            try plan.validate()
            var updated=city;updated.plan=plan
            var next=built
            if rebuild {
                if largeEdit {rebuildLarge(updated,change:Edit(city.plan,plan));return}
                next=try BuiltWorld(updated)
                updated.validateTrips(next.streets,affected:roads,previous:built.streets,network:next.net)
            } else {
                for j in next.net.junctions.indices where next.net.junctions[j].arms.contains(where:{roads.contains($0.road)}) {
                    let joint=next.net.junctions[j]
                    let c=plan.junctionSettings?.first{$0.matches(joint)}
                    next.net.junctions[j].active=c
                    if next.geometry.roadside.junctions.indices.contains(j) {next.geometry.roadside.junctions[j].active=c}
                    next.streets.lanes.junctions[j].node.active=c
                }
                next.streets.lanes.refreshDetectors()
                updated.traffic.reconcileClocks(next.streets.lanes)
                let topology=next.streets.lanes
                let suspended=topology.borrowLanes.values.contains { lane in
                    guard lane.site.required,roads.contains(lane.site.road) else{return false}
                    let node=topology.junctions[lane.site.junction].node
                    return !lane.site.supported(node,by:node.program(updated.town.rules))
                }
                if suspended {updated.validateTrips(next.streets,affected:roads)}
            }
            try history.push(Edit(city.plan,plan))
            city=updated;built=next;dirty=true;version+=1;canUndo=history.canUndo;canRedo=history.canRedo
            if rebuild {
                if draft.preview != nil || previewWork != nil {
                    discardPreview();draft.preview=nil;draft.awaitingPreview=false;draftID+=1
                }
                alignTrafficSelection();revision+=1;refreshNeeded=true
            }
            else {built.streets.mobility=MobilityIndex();built.streets.carriers=CarrierIndex()}
        } catch {toast(local(error))}
    }
    func signalEdit(_ edit:(inout SignalProgram)->Void) {
        guard let node=signalNode else{return}
        var controller=node.active?.signal ?? node.program(city.town.rules) ?? SignalProgram.automatic(node.arms)
        edit(&controller)
        if controller.group != 0 {controller.actuation=nil}
        if let held=controller.heldPhase,!controller.phases.indices.contains(held){controller.heldPhase=controller.phases.indices.last}
        guard controller.valid else{toast("invalidSignal");return}
        changeIntersection(false){$0.signal=controller}
        if director.phase>=controller.phases.count {director.phase=controller.phases.count-1}
    }
    func syncCorridor(){
        guard let timeline=progression else{toast("setGroup");return}
        guard !timeline.stops.isEmpty else{toast("noNeighbors");return}
        var plan=city.plan,roads=Set<Int>()
        for item in timeline.stops {
            let dest=built.net.junctions[item.id]
            var design=dest.settings
            design.signal=item.schedule
            plan.set(design,at:dest)
            roads.formUnion(design.roads)
        }
        commitTraffic(plan,roads:roads,rebuild:false);toast("waves")
    }
    var selectedRun:Corridor? {
        guard let lane=director.source,let range=built.streets.lanes.byRoad[lane.road] else{return nil}
        let choices=range.map{built.streets.lanes.runs[$0]}
        if let index=signalIndex,let match=choices.first(where:{lane.along>0 ? $0.from==index:$0.to==index}) {return match}
        if let p=director.cursor,let k=built.streets.closest(p,limit:100),
           let key=built.streets.lanes.corridors(k,road:lane.road).first {
            return built.streets.lanes.runs[key]
        }
        return choices.first
    }
    var selectedOrder:SectionOrder? {
        guard let lane=director.source,let part=rightSection else{return nil}
        return part.order(director.scopeAll ? nil:lane.lane,sign:-lane.along)
    }
    func editRun(_ change:(inout SectionOrder)->Void) {
        guard var order=selectedOrder,var road=selectedRoad else{return}
        change(&order);road.setOrder(order)
        changeAccess(road)
    }
}
