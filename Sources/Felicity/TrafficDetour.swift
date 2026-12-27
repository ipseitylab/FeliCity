import Foundation
import simd

extension Itinerary {
    func suffix(after gate:Int,cut:Int=0)->Self {
        let pivot=gates[gate].exit
        var next=Itinerary(user:user,distance:max(0,distance-pivot))
        for leg in segments where leg.end>pivot+0.008 {
            next.segments.append(.init(entry:leg.entry,exit:leg.exit,start:max(0,leg.start-pivot),
                                      end:leg.end-pivot,shiftStart:max(0,leg.shiftStart-pivot),shiftEnd:max(0,leg.shiftEnd-pivot)))
        }
        for var g in gates.dropFirst(gate+1) {
            g.line=max(0,g.line-pivot);g.exit=max(g.line,g.exit-pivot)
            next.gates.append(g)
        }
        next.turns=turns?.filter{$0.start>=cut}.map{$0.shifted(by:-cut,metres:-pivot)}
        next.access=access?.filter{$0.start>=pivot}.map{$0.shifted(-pivot)}
        return next
    }
}

extension Move {
    /// A previous detour may start part-way down the approach taper.
    /// Its first lane trace can then be zero metres long. Recover the
    /// longitudinal offset only on the same physical line, never by cutting
    /// sideways across an adjacent queue or opposing carriageway.
    static func matchesSplice(_ pose:V3,_ first:V3,_ next:V3,_ lead:Float)->Bool {
        let u=next-first,d=pose-first
        let fraction=dot(u,d)/max(length_squared(u),0.000001)
        if fraction>=0 && fraction<1 && length_squared(d-fraction*u)<0.28*0.28 {return true}
        return simd_length(d)<max(1.68,lead+0.32) && abs(cross2(unit(u.plane),d.plane))<1.28
    }

    /// Bypass a congested movement between two exact lane stations. Rejoin
    /// the existing route before the next stop so a reroute cannot skip a
    /// platform, courier receipt, ambulance call or reserved parking bay.
    func bypass(in graph:StreetGraph,town t:Town,survey:QueueSurvey,clock:Double,trace:Bool=false,lookAhead:Bool=false)->Move? {
        guard let state=driver,state.borrowed==nil,let gate=approach(),gate.link>=0,let guide,
              line==0,stops.min().map({$0>=cursor}) != false,alignment.count==route.count else{return nil}
        let net=graph.lanes
        guard net.turns.indices.contains(gate.link) else{return nil}
        let lane:Int
        if let active=currentLane {lane=active}
        else if let access=onSite,!access.backwards(distance),access.end-distance<0.42,
                guide.segments.indices.contains(state.leg),abs(guide.segments[state.leg].start-access.end)<0.5 {
            // A legacy gate may end a few centimetres before the beginning
            // of the public lane. Finish that merge on its assigned side.
            lane=net.turns[gate.link].src
        }else{return nil}
        guard net.lanes.indices.contains(lane),
              net.turns[gate.link].src==lane,(lookAhead || net.turnsFrom[lane].count>1),guide.segments.indices.contains(state.leg) else{return nil}
        let source=net.lanes[lane],street=net.runs[source.corridor]
        guard let from=graph.first[source.road] else{return nil}
        let margin=guide.segments[state.leg].end-distance
        // A paved junction often has a short lead between the end of the
        // sampled approach and the stop line. The driver may be on that lead.
        let lead=max(0,gate.line-guide.segments[state.leg].end)
        if trace {print("Diversion",state.id,"lane",lane,"link",gate.link,"about to cross",gate.line-distance,"margin",margin,"lead",lead,"limit",stops.min() ?? -1)}
        if margin < -lead-0.15 || margin>(lookAhead ? 112:dimensions.x+8) {return nil}
        let at=street.left(source.sign)-Float(source.sign)*max(0,margin)
        var p=TravelProfile(user:roadUser,stock:model,driverID:state.id,clock:clock)
        p.startOn=LanePosition(lane:lane,station:at)
        p.avoidTurn=gate.link
        p.occupation=survey.lanes;p.turnDelays=survey.delays
        p.avoidLanes=t.blockedLanes
        let policy=graph.policies(t)
        guard policy.restrict(&p,mode:vehicleClass,power:power ?? model?.power ?? .fuelDrive) else{return nil}
        var closed=Set(t.lift.filter{$0.value}.keys)
        if roadUser != .rescue {closed.formUnion(t.incidents.keys)}
        let boundary=stops.min() ?? route.count-1
        guard boundary>=cursor,route.indices.contains(boundary) else{return nil}
        var anchors=[(Int,Int)]()
        var travelled=distance,last=position,j=cursor
        for index in state.gate..<min(state.gate+6,guide.gates.count) {
            let exit=guide.gates[index].exit
            if exit-distance>650 {break}
            while travelled<exit-0.058 && j<=boundary {
                travelled+=simd_distance(last,route[j]);last=route[j];j+=1
            }
            if travelled<exit-0.058 {break}
            if abs(travelled-exit)<0.1 && j>cursor && j<=boundary {anchors.append((index,j-1))}
        }
        if trace {print("Anchors",anchors)}
        for (index,cut) in anchors.reversed().prefix(4) {
            let target=guide.gates[index]
            guard net.turns.indices.contains(target.link) else{continue}
            let goalKey=net.turns[target.link].dst,goal=net.lanes[goalKey]
            let exit=net.runs[goal.corridor].entered(goal.sign)
            guard lane != goalKey,let to=graph.first[goal.road] else{continue}
            p.finishOn=LanePosition(lane:goalKey,station:exit)
            if trace {
                if let option=net.search(from,to,in:graph,profile:p,rules:t.rules,usage:t.fieldTraffic ?? [:],wear:t.wear,
                    closures:closed,expansionLimit:2800),let trip=graph.materialize(option,profile:p,rules:t.rules),let nav=trip.guide {
                    print("Link to",goalKey,"m",option.meters,target.exit-distance,"turns",nav.gates.map{$0.link},"seams",simd_distance(trip.points[0],position),simd_distance(trip.points.last!,route[cut]),"heading",dot(dir,unit((trip.points[1]-position).plane)))
                }else{print("No alternative to",goalKey)}
            }
            guard let path=net.search(from,to,in:graph,profile:p,rules:t.rules,usage:t.fieldTraffic ?? [:],wear:t.wear,
                                      closures:closed,expansionLimit:950),
                  path.meters<=target.exit-distance+min(950,max(lookAhead ? 145:205,wait*6)),
                  var diversion=graph.materialize(path,profile:p,rules:t.rules),var nav=diversion.guide,
                  let alternative=nav.gates.first,alternative.link != gate.link,
                  alternative.junction==gate.junction,nav.gates.count<=index-state.gate+10,
                  diversion.points.count+route.count-cut<=8192,diversion.points.count>=3,
                  simd_distance(diversion.points.last!,route[cut])<0.34,
                  Self.matchesSplice(position,diversion.points[0],diversion.points[1],lead) else{continue}

            // Preserve the exact pose instead of rounding to a road sample.
            if lookAhead {
                // Only a single adjacent legal lane change is allowed on
                // the approach. Keep a stop or driveway before the gate.
                guard let next=nav.segments.first,next.entry==lane,
                      next.exit != lane,abs(net.lanes[next.exit].number-source.number)==1,
                      next.shiftEnd+1<=next.end,alternative.turn==gate.turn,
                      !(guide.access ?? []).contains(where:{$0.start>=distance && $0.start<target.exit})
                        else{continue}
            }
            let start=diversion.points[1]
            let old=simd_distance(diversion.points[0],start),now=simd_distance(position,start)
            guard now>0.035,dot(dir,unit((start-position).plane))>0.61 else{continue}
            let correction=now-old
            diversion.points[0]=position
            if abs(correction)>0.00001 {
                nav.distance+=correction
                nav.turns=nav.turns?.map{$0.shifted(by:0,metres:correction)}
                for k in nav.segments.indices {
                    let s=nav.segments[k]
                    nav.segments[k]=LaneTrace(entry:s.entry,exit:s.exit,start:k==0 ? 0:max(0,s.start+correction),
                                              end:max(0,s.end+correction),shiftStart:max(0,s.shiftStart+correction),
                                              shiftEnd:max(0,s.shiftEnd+correction))
                }
                for k in nav.gates.indices {
                    nav.gates[k].line=max(0,nav.gates[k].line+correction)
                    nav.gates[k].exit=max(nav.gates[k].line,nav.gates[k].exit+correction)
                }
            }
            diversion.guide=nav
            let tail=Journey(points:Array(route[cut...]),roads:[],seconds:0,segments:Array(alignment[cut...]),
                             stops:Set(stops.map{$0-cut}),guide:guide.suffix(after:index,cut:cut))
            diversion.join(tail)
            guard let planned=diversion.guide,planned.distance>1,diversion.stops.count==stops.count,
                  diversion.segments.count==diversion.points.count else{continue}
            var result=self
            result.route=diversion.points;result.alignment=diversion.segments;result.guide=planned
            result.length=planned.distance;result.distance=0;result.distanceCarry=nil;result.cursor=1;result.progress=0
            result.stops=diversion.stops;result.stopMetres=nil
            result.driver?.leg=0;result.driver?.gate=0;result.driver?.through=nil
            result.driver?.granted=false;result.driver?.stageStop=nil;result.driver?.stopped=0;result.driver?.weave=nil
            result.driver?.nextDetour=clock+63;result.driver?.detours=clamp(state.detours ?? 0,0,65534)+1
            if operation != nil,let model {result.operation=OperatingCurve(diversion,stock:model,speed:cruise)}
            return result
        }
        return nil
    }
    borrowing func relieveCandidate(
        index i:Int,graph g:borrowing StreetGraph,now:Double,
        field:borrowing StreetOccupancy,decisions:borrowing IntersectionArbiter,
        early:inout [(Int,Float)],candidates:inout [(Int,Float)]
    ) {
        guard kind<=1,line==0,rate>=0,let dLeg=driver.flatMap({$0.read({d -> Int? in
            guard d.pointee.dwell==0 && d.pointee.weave==nil && !d.pointee.granted && d.pointee.stageStop==nil &&
                  (wait>78 || (d.pointee.detours ?? 0)<3) && (d.pointee.nextDetour ?? 0)<=now else{return nil}
            return d.pointee.leg
        })}) else{return}
        if rate>1.4,let gate=approach(),gate.link>=0,
           (37...112).contains(gate.line-distance),let lane=currentLane,
           g.lanes.lanes.indices.contains(lane),g.lanes.turns.indices.contains(gate.link),
           let segCount=guide?.segments.count,dLeg>=0 && dLeg<segCount,
           guide!.segments[dLeg].entry==guide!.segments[dLeg].exit,
           g.lanes.turns[gate.link].src==lane {
            let line=g.lanes.lanes[lane],flow=field.laneDensity(lane)
            let after=g.lanes.turns[gate.link].dst
            let backlog=field.laneDensity(after)
            if line.change && (flow>3 || backlog>3) {
                let run=g.lanes.runs[line.corridor]
                let alternate=run.lanes.contains{other in
                    guard other != lane,abs(line.number-g.lanes.lanes[other].number)==1,
                          line.sign==g.lanes.lanes[other].sign else{return false}
                    return field.laneDensity(other)+2<flow || backlog>3
                }
                let ahead=field.leader(i)
                if alternate,ahead.gap>max(16,rate*1.45),
                   ahead.speed<rate*0.77 || !field.freeExit(of:gate,for:i,network:g.lanes) {
                    early.append((i,Float(flow+backlog)*3-min(35,ahead.gap)*0.16))
                }
            }
        }
        guard wait>18,rate<0.28,
              let decision=decisions.verdicts[i],!decision.granted,!decision.red,
              decision.stopDistance<2,let gate=approach(),gate.link>=0,
              g.lanes.turns.indices.contains(gate.link),g.lanes.turnsFrom[g.lanes.turns[gate.link].src].count>1,
              field.leader(i).gap>2.92 else{return}
        candidates.append((i,wait))
    }
}
extension Traffic {
    /// The budget is independent of network size. A driver waiting at an
    /// ordinary red light will wait for its phase before considering a detour.
    mutating func relieveCongestion(_ g:borrowing StreetGraph,_ tPtr:UnsafePointer<Town>,at now:Double,field:borrowing StreetOccupancy,
                                   decisions:borrowing IntersectionArbiter,counters c:inout FlowCounters) {
        var candidates=[(Int,Float)](),early=[(Int,Float)]()
        for i in running.indices {
            running[i].relieveCandidate(index:i,graph:g,now:now,field:field,decisions:decisions,early:&early,candidates:&candidates)
        }
        if candidates.isEmpty && early.isEmpty {return}
        candidates.sort{$0.1==$1.1 ? $0.0<$1.0:$0.1>$1.1}
        let survey=QueueSurvey(running)
        if let (i,_)=early.max(by:{$0.1==$1.1 ? $0.0>$1.0:$0.1<$1.1}),
           let old=running[i].currentLane,let prior=running[i].approach() {
            running[i].driver?.nextDetour=now+5
            if let next=running[i].bypass(in:g,town:tPtr.pointee,survey:survey,clock:now,lookAhead:true),
               let lane=next.guide?.segments.first?.exit,let gate=next.approach() {
                let a=g.lanes.lanes[old],b=g.lanes.lanes[lane]
                let across=(b.offset-a.offset)*Float(a.sign)
                let oldCost=Float(field.laneDensity(old))*2.3+(survey.delays[prior.link] ?? 0)
                let cost=Float(field.laneDensity(lane))*2.3+(survey.delays[gate.link] ?? 0)
                if oldCost>cost+5,field.available(i,lateral:across,reservations:[]),
                   field.leader(i,lateral:across).gap>max(12,running[i].rate*1.75),
                   field.freeExit(of:gate,for:i,network:g.lanes) {
                    running[i]=next;running[i].driver?.changes+=1;c.laneChanges+=1;c.recovery+=1
                }
            }
        }
        for (i,_) in candidates.prefix(2) {
            if let m=running[i].bypass(in:g,town:tPtr.pointee,survey:survey,clock:now),let move=m.approach(),
              decisions.usableExit(move,i,g.lanes,field) {
                running[i]=m;c.recovery+=1
            }else{
                running[i].driver?.nextDetour=now+17
            }
        }
    }
}
