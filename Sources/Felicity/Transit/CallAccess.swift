import simd
import Foundation
import FelicityContracts

/// Only removal is sticky. A new road can reuse an ID or pass directly
/// under a demolished post. Relocation or undo must supply its new binding.
enum StopIssue:String,Codable,Sendable {
    case postRemoved,postBlocked,postNoAccess,postNoBerth,postDoors
}
extension StopPost {
    mutating func connectLanding(_ network:Network)->Bool {
        guard var rapid else{return true}
        let facing=perp(front)*(rapid.left ? 1:-1)
        let anchor=origin-xyz(perp(facing)*rapid.exitAt,grade*rapid.exitAt*(rapid.left ? -1:1))
        rapid.landing=rapid.access(at:anchor,facing:facing,on:road,network:network)
        self.rapid=rapid
        return rapid.landing != nil
    }
}
extension BusPlatforms.Survey {
    func hasLanding(_ m:Float,forward:Int,network:Network)->Bool {
        for dir in [forward,-forward] where road.section.brtBerth(dir) != nil {
            guard var candidate=post(m,dir:dir,mode:.brt,code:.init(line:0,ordinal:0,paint:0)),
                  candidate.connectLanding(network) else{return false}
        }
        return true
    }
}
extension BusPlatforms {
    mutating func issue(_ input:BusCall,line:Line,graph:StreetGraph,network:Network?)->StopIssue? {
        var call=input
        guard call.problem != .postRemoved,index[call.road] != nil else{return .postRemoved}
        call.problem=nil
        if let network {
            guard let s=survey(call.road,network),call.station<=s.progress.last!+0.16 else{return .postNoBerth}
            let m=s.position(call)
            guard s.clear(m,rapid:line.mode == .brt) else{return .postBlocked}
            if line.mode == .brt,!s.hasLanding(m,forward:call.forward,network:network) {return .postNoAccess}
        }else if let reason=input.problem,reason != .postNoBerth,reason != .postDoors {return reason}
        if call.berth(graph,reversing:false,mode:line.mode)==nil &&
           call.berth(graph,reversing:true,mode:line.mode)==nil {return .postNoBerth}
        return nil
    }
}

extension BusCall {
    fileprivate func needsDualDoors(_ graph:StreetGraph?)->Bool {
        if let section=graph?.styles[road] {
            return section.brtBerth(1)?.left==true || section.brtBerth(-1)?.left==true
        }
        // Rail edits can rebuild timetables without a street graph. A left
        // platform's entrance faces opposite the bus's travel direction.
        return problem == .postDoors || entrances?.contains{$0.sign != ($0.inbound ? -forward:forward)}==true
    }
}
extension Line {
    mutating func refreshDoorAccess(_ graph:StreetGraph?) {
        guard mode == .brt,var bindings=callsAt else{return}
        let dual=body == .brtExpress
        for i in bindings.indices where bindings[i].problem==nil || bindings[i].problem == .postDoors {
            let issue:StopIssue? = !dual && bindings[i].needsDualDoors(graph) ? .postDoors:nil
            if bindings[i].problem != issue {bindings[i].problem=issue}
        }
        callsAt=bindings
    }

    var intact:Bool {
        guard mode.usesStopPost else{return true}
        guard brokenRoute != true else{return false}
        guard let callsAt else{return mode != .brt}
        guard callsAt.count==stops.count else{return false}
        // Most lines have no broken stops. Avoid rebuilding the served-stop
        // array for each frame of the platform queue in that case.
        return callsAt.allSatisfy{$0.problem==nil} || through.allSatisfy{callsAt[$0].problem==nil}
    }
    var firstProblem:Int? {
        guard let callsAt,callsAt.count==stops.count else{return nil}
        return through.first{callsAt[$0].problem != nil}
    }

    /// Store the routed distance for timetabling. Distribute a non-stop leg
    /// between its intermediate anchors to preserve the station index space.
    mutating func measure(_ trip:Journey,reverse:Bool) {
        let service=reverse ? Array(through.reversed()):through
        let ends=trip.stops.sorted()
        guard ends.count==service.count-1 else{legMetres=nil;return}
        var metres=[Float](repeating:0,count:stops.count-1)
        var start=0
        for (i,end) in ends.enumerated() {
            guard end>start,trip.points.indices.contains(end) else{legMetres=nil;return}
            var length:Float=0
            for j in start..<end {length+=distance(trip.points[j],trip.points[j+1])}
            let a=service[i],b=service[i+1]
            for j in min(a,b)..<max(a,b) {metres[j]=length/Float(abs(b-a))}
            start=end
        }
        legMetres=metres
    }

    mutating func checkCalls(_ table:inout BusPlatforms,_ graph:StreetGraph,_ town:Town,_ land:Land,
                             network:Network?) {
        guard mode.usesStopPost,var bindings=callsAt,bindings.count==stops.count else{return}
        // A new emissions rule can change the automatically assigned body.
        // Check the route with the stock that will actually be dispatched.
        if mode.duty != nil,fleet?.vehicle==nil {_=town.assignedStock(&self,seed:id,graph:graph)}
        for j in bindings.indices {
            bindings[j].problem=table.issue(bindings[j],line:self,graph:graph,network:network)
            if let network,mode == .brt,bindings[j].problem==nil {
                bindings[j].entrances=table.survey(bindings[j].road,network)?.entrances(at:bindings[j],network:network)
            }
        }
        callsAt=bindings;brokenRoute=nil;legMetres=nil;direction=nil
        // Keep the physical route and its direction even when the current
        // depot lacks a dual-door bus. Changing stock requires no road edit.
        defer {refreshDoorAccess(graph)}
        guard intact else{return}
        let needsDual=mode == .brt && body != .brtExpress && through.contains{bindings[$0].needsDualDoors(graph)}
        let out=journey(graph,town,land,reverse:false,model:needsDual ? .rapidBus:nil)
        let back=journey(graph,town,land,reverse:true,model:needsDual ? .rapidBus:nil)
        if let out {
            measure(out,reverse:false)
            if back==nil {direction = .outboundOnly}
        }else if let back {
            measure(back,reverse:true)
            direction = .inboundOnly
        }else{brokenRoute=true}
    }
    mutating func relocate(_ i:Int,to point:V2,plan:Plan,network:Network,graph:StreetGraph,
                           town:Town,land:Land)throws {
        guard mode.usesStopPost,stops.indices.contains(i),stops.count>=2 else{throw Violation("lineHint")}
        var table=BusPlatforms(plan.roads),next=self
        if next.callsAt==nil {try next.attachPosts(on:plan,network:network)}
        let from=i>0 ? stops[i-1]:point
        let to=i+1<stops.count ? stops[i+1]:point
        guard let (call,xy)=table.snap(point,travel:to-from,net:network,mode:mode) else {
            throw Violation(mode == .brt ? "rapidClearance":"busClearance")
        }
        for k in stops.indices where k != i && next.callsAt?[k].problem != .postRemoved {
            let sep=distance_squared(stops[k],xy)
            if mode == .brt && sep<65*65 {throw Violation("rapidHeadway")}
            if sep<169,next.callsAt?[k].road==call.road,next.callsAt?[k].forward==call.forward {throw Violation("busClearance")}
        }
        next.stops[i]=xy;next.callsAt?[i]=call
        next.checkCalls(&table,graph,town,land,network:network)
        if let issue=next.callsAt?[i].problem {throw Violation(issue.rawValue)}
        // Allow sequential repair of a broken line, but don't break a
        // functioning line by moving a stop onto a disconnected network.
        if intact && !next.intact {throw Violation("invalidRoute")}
        next.clearSchedule()
        self=next
    }
    mutating func clearSchedule() {
        readings=nil;dispatches=nil;lastService = -100
    }
}

extension Traffic {
    mutating func withdrawService(_ ids:Set<Int>) {
        guard !ids.isEmpty else{return}
        for m in running where m.line>0 && ids.contains(m.line) {resolve(m,interrupted:true)}
        running.removeAll{$0.line>0 && ids.contains($0.line)}
        for m in departures ?? [] where m.line>0 && ids.contains(m.line) {resolve(m,interrupted:true)}
        departures?.removeAll{$0.line>0 && ids.contains($0.line)}
    }
}
extension City {
    /// A road edit may also block a staircase or reroute a connecting leg
    /// on a road with no stop. Ignore transient bridge openings and accidents.
    mutating func reviewTransit(_ graph:StreetGraph,network:Network?,only:Int?=nil) {
        guard town.lines.contains(where:{$0.callsAt != nil}) else{return}
        var table=BusPlatforms(plan.roads),planning=town
        planning.incidents=[:];planning.frontageIncidents=nil;planning.lift=[:]
        var paused=Set<Int>()
        for i in town.lines.indices where town.lines[i].callsAt != nil && (only==nil || town.lines[i].id==only) {
            var line=town.lines[i]
            let old=line.intact
            line.checkCalls(&table,graph,planning,land,network:network)
            if !line.intact || !old || town.lines[i].direction != line.direction {
                line.clearSchedule()
                paused.insert(line.id)
            }
            town.lines[i]=line
        }
        if !paused.isEmpty {
            town.calls?.removeAll{paused.contains(Int($0.line))}
            traffic.withdrawService(paused)
        }
        town.prepareTransit(graph:graph)
    }
}

