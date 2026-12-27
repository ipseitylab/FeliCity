import Foundation
import simd

/// Dense topology indices are not persistent identities. A change to
/// one junction can renumber lanes and movements on unrelated roads.
/// Bind the occupied identities before enforcing the new policy.
extension Traffic {
    mutating func rebind(from previous:LaneTopology,to graph:LaneTopology) {
        guard !running.isEmpty else{return}
        var lanes=[Int:Int](),turns=[Int:Int](),nodes=[Int:Int]()
        var byCenter=[Int:[Int]]()
        for (i,site) in graph.junctions.enumerated() {
            byCenter[Network.junctionKey(site.node.center),default:[]].append(i)
        }
        func node(_ old:Int)->Int? {
            if let value=nodes[old] {return value}
            guard previous.junctions.indices.contains(old) else{return nil}
            let center=previous.junctions[old].node.center
            guard let result=byCenter[Network.junctionKey(center)]?.first(where:{distance_squared(graph.junctions[$0].node.center,center)<0.17}) else{return nil}
            nodes[old]=result;return result
        }
        func lane(_ old:Int)->Int? {
            if let value=lanes[old] {return value}
            guard previous.lanes.indices.contains(old) else{return nil}
            let l=previous.lanes[old],run=previous.runs[l.corridor]
            if l.loanInlet>=0 {
                guard let site=previous.borrowLanes[l.loanInlet]?.site,
                      let inlet=graph.borrowByKey[BorrowKey(road:site.road,cut:site.cut)],
                      let loan=graph.borrowLanes[inlet],loan.site.required,loan.site.sign==l.sign else{return nil}
                lanes[old]=loan.approach
                return loan.approach
            }
            guard let choices=graph.byRoad[l.road],!choices.isEmpty else{return nil}
            let position=run.midpoint/max(0.01,run.length)
            for j in choices {
                let candidate=graph.runs[j]
                let x=candidate.unwrap(position*candidate.length)
                if x<candidate.start-0.02 || x>candidate.end+0.02 {continue}
                for k in candidate.lanes {
                    let other=graph.lanes[k]
                    if other.number==l.number && other.sign==l.sign && other.role==l.role {
                        lanes[old]=k;return k
                    }
                }
            }
            return nil
        }
        func movement(_ old:Int,at index:Int)->Int? {
            if old<0{return old}
            if let k=turns[old] {return k}
            guard previous.turns.indices.contains(old) else{return nil}
            let before=previous.turns[old]
            guard let a=lane(before.src),let b=lane(before.dst),
                  let k=graph.turnsFrom[a].first(where:{graph.turns[$0].dst==b && graph.turns[$0].junction==index}) else{return nil}
            turns[old]=k;return k
        }
        for i in running.indices {
            guard var path=running[i].guide else{continue}
            var changed=false
            for j in path.segments.indices {
                let old=path.segments[j]
                let a=lane(old.entry) ?? -1,b=lane(old.exit) ?? -1
                if a==old.entry && b==old.exit {continue}
                // Invalid future references are caught by revalidate().
                // Historic legs before the cursor are no longer consulted.
                let past=j<(running[i].driver?.leg ?? 0)
                path.segments[j]=LaneTrace(entry:past ? max(0,a):a,exit:past ? max(0,b):b,
                   start:old.start,end:old.end,shiftStart:old.shiftStart,shiftEnd:old.shiftEnd)
                changed=true
            }
            for j in path.gates.indices {
                let old=path.gates[j]
                guard let k=node(old.junction),let l=movement(old.link,at:k) else{
                    if j>=(running[i].driver?.gate ?? 0) {path.gates[j].junction = -1;changed=true}
                    continue
                }
                if old.junction != k || old.link != l {
                    path.gates[j].junction=k;path.gates[j].link=l;changed=true
                }
                if l>=0,j>=(running[i].driver?.gate ?? 0) {
                    let before=previous.turns[old.link].staging,after=graph.turns[l].staging
                    if before?.lane != after?.lane || before?.entry != after?.entry,
                       running[i].refitBay(&path,at:j,in:graph) {changed=true}
                }
            }
            if var active=running[i].driver?.weave {
                if let j=lane(active.lane) {active.lane=j;running[i].driver?.weave=active}
                else{running[i].driver?.weave=nil}
            }
            if changed {running[i].guide=path}
        }
    }
}
extension Traffic {
    /// Completed gates may refer to removed roads. Only pending gates
    /// are indexed by the intersection controller after a restart.
    func matchesTurns(_ network:LaneTopology)->Bool {
        func valid(_ move:Move)->Bool {
            guard let path=move.guide else{return true}
            return path.gates.dropFirst(max(0,move.driver?.gate ?? 0)).allSatisfy { gate in
                guard network.junctions.indices.contains(gate.junction) else{return false}
                if gate.link == -1 {return true}
                guard network.turns.indices.contains(gate.link) else{return false}
                let turn=network.turns[gate.link]
                let junction=network.junctions[gate.junction]
                guard turn.junction==gate.junction, junction.node.links.indices.contains(turn.local) else{return false}
                let link=junction.node.links[turn.local]
                return link.from==gate.source && link.to==gate.target
            }
        }
        return running.allSatisfy(valid) && departures?.allSatisfy(valid) != false
    }
    /// Reconnect saved routes after the order or number of generated turn
    /// arcs changes. LaneEnd is stable in the document, arena slots are not.
    /// The route, throttle, tail reservations, load and trip ID survive.
    @discardableResult
    mutating func restoreTurns(_ network:LaneTopology)->Bool {
        var complete=true
        for i in running.indices {
            guard var path=running[i].guide else{continue}
            var changed=false
            for j in path.gates.indices.dropFirst(max(0,running[i].driver?.gate ?? 0)) {
                let saved=path.gates[j]
                guard network.junctions.indices.contains(saved.junction) else{complete=false;continue}
                if saved.link<0 {continue}
                let place=network.junctions[saved.junction]
                func matches(_ key:Int)->Bool {
                    guard network.turns.indices.contains(key) else{return false}
                    let turn=network.turns[key]
                    guard turn.junction==saved.junction,place.node.links.indices.contains(turn.local) else{return false}
                    let candidate=place.node.links[turn.local]
                    return candidate.from==saved.source && candidate.to==saved.target
                }
                if !matches(saved.link) {
                    guard let replacement=place.turns.first(where:matches) else{complete=false;continue}
                    path.gates[j].link=replacement
                    changed=true
                }
                if running[i].refitBay(&path,at:j,in:network) {changed=true}
            }
            if changed {running[i].guide=path}
        }
        return complete
    }
}

extension Move {
    /// An edit can leave both lane IDs valid while moving the second stop
    /// line. Replace just the untravelled connector, preserving stop indices,
    /// service calls and the chassis position on the incoming straight.
    mutating func refitBay(_ path:inout Itinerary,at index:Int,in graph:LaneTopology)->Bool {
        let gate=path.gates[index]
        guard graph.turns.indices.contains(gate.link),let state=driver,index>=state.gate,
              index != state.gate || (!state.granted && state.borrowed==nil) else{return false}
        let turn=graph.turns[gate.link]
        guard let box=turn.staging else{
            if index==state.gate && state.stageStop != nil {driver?.stageStop=nil}
            return false
        }
        let points=graph.junctions[turn.junction].node.links[turn.local].points
        guard let outlet=points.last,route.count>1 else{return false}
        var station:Float=0,start:Float=0,first:Int?,last:Int?
        for i in route.indices {
            if i>0 {station+=simd_distance(route[i-1],route[i])}
            if station>gate.exit+0.4 {break}
            if distance_squared(route[i].plane,box.lane.origin.plane)<0.0025 && abs(station-gate.line)<9 {
                start=station;first=i
            }
            if abs(station-gate.exit)<0.4 && distance_squared(route[i].plane,outlet.plane)<0.0025 {last=i;break}
        }
        guard let a=first,let b=last,b-a>=6,!stops.contains(where:{$0>a && $0<b}) else{return false}
        let inside=cursor>a
        if inside {
            // A shorter replacement cannot pull a vehicle backwards.
            let along=distance-start
            guard state.stageStop != nil,along>=0,along+dimensions.x*0.5<=box.finish,
                  distance_squared(basePosition.plane,box.lane.origin.plane+box.lane.axis*along)<0.0025 else{return false}
        }
        // Ordinary routes have 16 intervals. Older heavy-vehicle turns can
        // have a denser sampling, so preserve the original number of points.
        var next=start
        for i in (a+1)...b {
            if i<b {
                let t=Float(i-a)*Float(points.count-1)/Float(b-a)
                let k=min(Int(t),points.count-2)
                route[i]=lerp(points[k],points[k+1],t-Float(k))+V3(0,0.115,0)
            }
            next+=simd_distance(route[i-1],route[i])
        }
        if inside {
            cursor=a+1
            var left=distance-start
            while cursor<b {
                let d=simd_distance(route[cursor-1],route[cursor])
                if left<d {break}
                left-=d;cursor+=1
            }
            progress=clamp(left/max(0.0001,simd_distance(route[cursor-1],route[cursor])),0,1)
        }
        let delta=next-gate.exit
        path.gates[index].exit=next
        path.gates[index].line=clamp(start-box.entry,0,min(start+1.6,next))
        if index==state.gate,state.stageStop != nil {
            let front=max(distance+dimensions.x*0.5,start+box.finish-StagingBox.setback)
            driver?.stageStop=front
        }
        for j in path.gates.indices where j>index {
            path.gates[j].line+=delta;path.gates[j].exit+=delta
        }
        for j in path.segments.indices {
            let leg=path.segments[j]
            if leg.start<gate.exit-0.01 {continue}
            path.segments[j]=LaneTrace(entry:leg.entry,exit:leg.exit,start:leg.start+delta,end:leg.end+delta,
                                       shiftStart:leg.shiftStart+delta,shiftEnd:leg.shiftEnd+delta)
        }
        path.access=path.access?.map{$0.start>=gate.exit-0.01 ? $0.shifted(delta):$0}
        path.turns=path.turns?.map{$0.start>=b ? $0.shifted(by:0,metres:delta):$0}
        path.distance+=delta;length+=delta;stopMetres=nil
        if operation != nil,let model {
            operation=OperatingCurve(Journey(points:route,roads:[],seconds:0,stops:stops,guide:path),stock:model,speed:cruise)
        }
        return true
    }
}
