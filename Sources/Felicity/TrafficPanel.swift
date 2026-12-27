import SwiftUI
import simd

extension HUD {
    func check(_ key:String,_ isOn:Bool,_ edit:@escaping @MainActor @Sendable (Bool)->Void)->some View{
        feature(key,Binding(get:{isOn},set:edit))
    }
    func numeric(_ key:String,_ value:Int,_ range:ClosedRange<Int>,step:Int=1,unit:String="",_ edit:@escaping @MainActor @Sendable (Int)->Void)->some View{
        Stepper(value:Binding(get:{value},set:edit),in:range,step:step) {
            row(key,"\(value)"+unit)
        }.controlSize(.small)
    }
    func arrows(_ values:ArrowSet,_ action:@escaping(Maneuver)->Void)->some View {
        HStack(spacing:5){
            ForEach(Maneuver.allCases,id:\.self){turn in
                Button{action(turn)}label:{
                    VStack(spacing:4){
                        Image(systemName:turn.icon).font(.system(size:16,weight:.semibold))
                        Text(t(turn.rawValue)).font(.system(size:10))
                    }.frame(maxWidth:.infinity,minHeight:46)
                }.buttonStyle(Press(selected:values.permits(turn)))
            }
        }
    }
    func approachBinding<T>(_ arm:ArmID,_ kp:WritableKeyPath<Approach,T>,_ current:T)->Binding<T>{
        Binding(get:{s.signalNode?.entry(arm)[keyPath:kp] ?? current},set:{v in
            s.changeIntersection{config in
                var data=s.signalNode?.entry(arm) ?? config.approach(arm)
                data[keyPath:kp]=v;config.modify(arm){$0=data}
            }
        })
    }
    func rightMode(_ binding:Binding<RightLaneMode>)->some View {
        VStack(alignment:.leading,spacing:5) {
            caption("rightLaneMode")
            HStack(spacing:4){
                ForEach(RightLaneMode.allCases,id:\.self){mode in
                    chip(mode.rawValue,binding.wrappedValue==mode){binding.wrappedValue=mode}
                }
            }
        }.help(t("rightAutoHelp"))
    }
    @ViewBuilder func turnEditor(_ node:Junction,_ source:LaneEnd)->some View {
        let entry=node.entry(source.arm)
        let arrow=node.defaultsForLane(source)
        let targets=node.links.filter{$0.from==source}.map(\.to)
        quickConnections(source)
        caption("turning")
        arrows(arrow){change in
            s.changeIntersection{settings in
                var mask=arrow;mask.permit(change,!arrow.permits(change))
                if change == .turnAround {settings.modify(source.arm){$0.uTurns=mask.permits(change)}}
                settings.modify(source){$0.explicit=nil;$0.arrows=mask}
            }
        }
        if let arm=node.arms.first(where:{$0.id==source.arm}),node.rightOutlet(arm),
           arm.style.role(source.lane) == .drive {
            let mode=approachBinding(source.arm,\.rightLane,entry.rightLane)
            rightMode(Binding(get:{mode.wrappedValue ?? arm.style.rightLane ?? .rightAuto},set:{mode.wrappedValue=$0}))
            if let i=node.rightLaneIndex(arm) {
                row("rightDedicated",arm.id.end(i).symbol,accent)
            }else{
                Button{s.proposeRightBay(node,arm)}label:{
                    Label(t("widenRight"),systemImage:"arrow.turn.up.right")
                        .instrument(12).frame(maxWidth:.infinity,minHeight:30)
                }.buttonStyle(TouchPoint())
                Text(t("rightAutoHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
        }
        stagingEditor(node,source)
        row("selectedExit","\(targets.count)",accent)
        Text(t("directionHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:5) {
            ForEach(node.choices(source),id:\.self){out in
                Button{s.portClick(out)}label:{
                    HStack{Image(systemName:targets.contains(out) ? "link":"plus");Text(out.symbol).monospacedDigit()}.frame(maxWidth:.infinity,minHeight:27)
                }.buttonStyle(Press(selected:targets.contains(out)))
            }
        }
        chip("clearOverrides",false){
            s.changeIntersection{$0.clearLinks(lane:source)}
        }
        Divider();title("primaryStop","signpost.right")
        let preference=approachBinding(source.arm,\.priority,entry.priority)
        HStack(spacing:5){
            ForEach(RightOfWay.allCases,id:\.self){rule in
                let symbol=rule == .regular ? "arrow.up":rule == .giveWay ? "arrowtriangle.down":rule == .priority ? "diamond.fill":"stop.fill"
                Button{preference.wrappedValue=rule}label:{
                    VStack(spacing:4){
                        Image(systemName:symbol)
                        Text(t(rule.rawValue)).instrument(11)
                    }.frame(maxWidth:.infinity,minHeight:42)
                }.buttonStyle(TouchPoint(on:entry.priority==rule,hue:StudioPalette.amber))
            }
        }
        if let arm=node.arms.first(where:{$0.id==source.arm}),arm.style.allowsMedian,arm.mouth != nil {
            HStack {
                chip("beforeTurnGate",false){s.beforeJunction(node,source:source,borrow:false)}
                if arm.style.medianLanes(1).count>=2 && arm.style.medianLanes(-1).count>=2 {
                    chip("borrowLeft",node.borrowSites.contains{$0.arm==source.arm}){
                        s.beforeJunction(node,source:source,borrow:true)
                    }
                }
            }
        }
        if let site=node.borrowSites.first(where:{$0.arm==source.arm && $0.required}) {
            let active=site.available(node,rules:town.rules) && site.supported(node,by:node.program(town.rules))
            Text(t(active ? "borrowDedicated":"borrowStandby")).font(.caption)
                .foregroundStyle(active ? StudioPalette.aqua:StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
        }
        feature("permitTurnback",approachBinding(source.arm,\.uTurns,entry.uTurns))
        feature("crosswalk",approachBinding(source.arm,\.crosswalk,entry.crosswalk))
        if entry.crosswalk {
            Picker(t("crosswalk"),selection:Binding(get:{entry.crosswalkStyle ?? .zebra},set:{v in
                s.changeIntersection{$0.modify(source.arm){$0.crosswalkStyle=v}}
            })){
                ForEach(CrossingPaint.allCases,id:\.self){style in Text(t(style.rawValue)).tag(style)}
            }
        }
        feature("blockEntry",approachBinding(source.arm,\.enterBlocked,entry.enterBlocked))
        feature("changeBox",approachBinding(source.arm,\.changeInside,entry.changeInside))
        numeric("stopBar",Int(entry.stopOffset ?? 0),-2...6,unit:" m"){v in
            s.changeIntersection{$0.modify(source.arm){$0.stopOffset=Float(v)}}
        }
    }

    @ViewBuilder func sectionEditor(_ source:LaneEnd)->some View {
        if let road=s.selectedRoad,let order=s.selectedOrder,let part=s.rightSection {
            row("sectionLength",value(part.limits.length,0)+" m")
            if road.deckCandidate || road.connector != nil {StackControls(s:s,road:road)}
            if road.section.allowsMedian && !road.ring && s.director.stack==nil {MedianControls(s:s,road:road)}
            let section=road.section
            LaneRibbon(s,section,source.lane,rule:town.rules[road.id]){i in
                let sign=section.flow(i,rule:town.rules[road.id])
                s.director.source=LaneEnd(road:road.id,lane:i,along:sign==0 ? -section.sign(i):-sign)
            }
            caption("laneLocalRules")
            feature("applyDirection",$s.director.scopeAll)
            check("laneClosure",order.closed){v in s.editRun{$0.closed=v}}
            check("weaving",order.change){v in s.editRun{$0.change=v}}
            if (0..<section.count).contains(source.lane) {
                SpeedDial(s:s,name:"laneLimit",speed:order.speed,fallback:part.speed(source.lane),
                          maxSpeed:section.kind == .rail ? 350:300){v in
                    let scope:SpeedScope=s.director.scopeAll ? .speedFlow:.speedLane
                    s.changeAccess(part.limit(source.lane,v,scope:scope))
                }
            }
            HStack{chip("vehicleRights",false){s.showRights()};chip("laneSpeeds",false){s.showSpeeds()}}
            DisclosureGroup(t("mainPriority")){sectionPriorities(part)}
            Divider()
            DisclosureGroup(t("wholeRoad")+" · #\(source.road)") {
                VStack(alignment:.leading,spacing:10) {
                    if (0..<section.count).contains(source.lane) {
                        LaneInspector(s:s,section:section,index:source.lane,running:section.flow(source.lane,rule:town.rules[road.id])){s.setLane(source,policy:$0)}
                    }
                    SpeedDial(s:s,name:"limit",speed:s.rule.postedSpeed ?? 0,fallback:part.classSpeed,
                              maxSpeed:section.kind == .rail ? 350:300){v in
                        var rule=s.rule
                        if v==0 {rule.inheritsSpeed=true}else{rule.speed=v}
                        s.applyRule(rule)
                    }
                    intSlider("toll",streetRule(\.toll),0...500,10," ¢")
                    row("roadWear",percent(town.wear[source.road,default:0]))
                    corridorLightPicker
                    if s.rule.signal {intSlider("cycle",streetRule(\.cycle),15...120,5," s")}
                }
            }
        }
    }
    @ViewBuilder func signalPanel(_ node:Junction,_ src:LaneEnd)->some View {
        let active=node.program(town.rules)
        if node.streetProgram != nil || node.active?.signal != nil {
            check("signalOn",active != nil){v in s.signalEdit{$0.enabled=v}}
            if node.active?.signal != nil {
                chip("resetLights",false){s.changeIntersection{$0.signal=nil;$0.signalArms=nil};s.director.phase=0}
            }else{
                row("lightOrigin",t(active==nil ? "uncontrolledJunction":"junctionAuto"))
            }
        }else{
            Text(t("signalGeometryHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
        if let program=active,!program.phases.isEmpty {
            let selected=clamp(s.director.phase,0,program.phases.count-1)
            let phase=program.phases[selected]
            let clock=program.position(at:s.city.traffic.simulationTime,clock:s.city.traffic.detector(node))
            signalTools(node,program,clock)
            signalLamps(node,src,program)
            if node.links.contains(where:{$0.from.arm==src.arm && node.turn($0) == .rightTurn}) {
                check("timedRight",!program.freeRight(src.arm)){on in
                    s.signalEdit{$0.timeRight(src.arm,on)}
                }
                Text(t(program.freeRight(src.arm) ? "freeRightHelp":"timedRightHelp"))
                    .font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
            if program.heldPhase==nil {detectorPanel(node,program)}
            DisclosureGroup(isExpanded:$s.director.editingTiming){
              VStack(alignment:.leading,spacing:10){
                HStack(spacing:3){
                ForEach(program.phases.indices,id:\.self){k in
                    Button {
                    if program.heldPhase != nil {s.holdSignal(k)}else{s.director.phase=k}
                }label:{
                        VStack(spacing:4){
                            Text("\(k+1)").fontWeight(.bold)
                            Capsule().fill(k==clock.phase ? clock.color.tint:Color.gray.opacity(0.4)).frame(height:3)
                        }.frame(maxWidth:.infinity,minHeight:29).padding(3)
                    }.buttonStyle(Press(selected:selected==k))
                }
            }
            HStack {
                chip("addPhase",false){
                    s.signalEdit{p in
                        p.phases.append(SignalPhase())
                        if p.heldPhase != nil {p.heldPhase=p.phases.count-1}
                    }
                    s.director.phase=program.phases.count
                }.disabled(program.phases.count>=12)
                chip("removePhase",false){
                    s.signalEdit{p in
                        p.phases.remove(at:selected)
                        if let held=p.heldPhase,held>selected {p.heldPhase=held-1}
                    }
                }.disabled(program.phases.count<=1)
            }
            if program.actuation != nil {phaseConditions(phase,selected)}
            numeric("greenSeconds",phase.duration,3...300,unit:" s"){v in s.signalEdit{$0.phases[selected].duration=v}}
            numeric("amberSeconds",phase.amber,1...12,unit:" s"){v in s.signalEdit{$0.phases[selected].amber=v}}
            numeric("clearSeconds",phase.clearance,1...10,unit:" s"){v in s.signalEdit{$0.phases[selected].clearance=v}}
            Divider();title("movementPlan","arrow.triangle.branch")
            let head=phase.heads.first{$0.arm==src.arm} ?? SignalHead(arm:src.arm,green:[])
            let displayed=program.displayedArrows(phase,arm:src.arm)
            arrows(displayed){turn in
                s.signalEdit{p in
                    if turn == .rightTurn {p.timeRight(src.arm,true)}
                    var h=head;h.green.permit(turn,!displayed.permits(turn))
                    p.phases[selected].heads.removeAll{$0.arm==h.arm};p.phases[selected].heads.append(h)
                }
            }
            laneHeads(node,src,phase,selected,program)
            check("walkInterval",head.walk){v in
                s.signalEdit{p in
                    var h=head;h.walk=v
                    if v,h.walkClearance==nil,let arm=node.arms.first(where:{$0.id==src.arm}) {h.walkClearance=SignalHead.clearance(arm.style)}
                    p.phases[selected].heads.removeAll{$0.arm==h.arm};p.phases[selected].heads.append(h)
                }
            }
            if head.walk {
                numeric("walkEntrySeconds",head.walkSeconds(phase.duration),min(6,phase.duration)...phase.duration,unit:" s") {seconds in
                    s.signalEdit{p in
                        guard let i=p.phases[selected].heads.firstIndex(where:{$0.arm==src.arm}) else{return}
                        p.phases[selected].heads[i].walkClearance=phase.duration-seconds
                    }
                }
                Text(t("walkClearanceHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
            ForEach(node.arms.map(\.id),id:\.self){a in
                let info=phase.heads.first{$0.arm==a}
                Button {if let lane=node.inputs.first(where:{$0.arm==a}) {s.portClick(lane)}}label:{
                    HStack {
                        Text("#\(a.road) \(a.along>0 ? "＋":"−")").monospacedDigit()
                        Spacer()
                        ForEach(Maneuver.allCases,id:\.self){turn in
                            Image(systemName:turn.icon).foregroundStyle(program.displayedArrows(phase,arm:a).permits(turn) ? accent:dim.opacity(0.42)).frame(width:19)
                        }
                        Image(systemName:"figure.walk").foregroundStyle(info?.walk==true ? accent:dim.opacity(0.42))
                    }.padding(6).background(a==src.arm ? accent.opacity(0.11):.clear,in:RoundedRectangle(cornerRadius:5))
                }.buttonStyle(.plain)
            }
            let unused=node.inputs.filter{end in
                !node.links.contains{link in link.from==end && program.expectedWait(end.arm,node.turn(link),lane:end.lane) != nil}
            }
            if !unused.isEmpty {row("unserved",String(unused.count),.orange)}
            Divider()
            numeric("phase",program.offset,-3600...3600,unit:" s"){v in s.signalEdit{$0.offset=v}}
                if program.heldPhase==nil {wavePanel(program)}
              }.padding(.top,8)
            }label:{
                Label(t("phaseControl"),systemImage:"slider.horizontal.3").instrument(12.5)
            }.tint(accent)
        } else {
            Text(t("phaseOffsetHint")).foregroundStyle(dim)
        }
    }
    @ViewBuilder var flowPanel:some View {
        let flow=s.city.traffic
        let counters=flow.meter
        let stats=flow.statistics
        streetSpeeds(s.displayTraffic)
        let options=flow.preferences
        check("keepQueued",!options.despawn){s.editTrafficOptions(\.despawn,!$0)}
        if options.despawn {numeric("maxWait",options.maxWait,30...900,step:15,unit:" s"){s.editTrafficOptions(\.maxWait,$0)}}
        ClearTrafficButton(s:s)
        queueBoard(flow)
        title("hourAssignment","arrow.triangle.swap")
        row("visitIntent",stats.requested.formatted())
        row("assignedMicro",stats.microscopic.formatted())
        row("carTrips",stats.driving.formatted())
        row("walkTrips",stats.walking.formatted())
        row("bikeTrips",stats.cycling.formatted())
        row("rideTrips",stats.transit.formatted())
        row("transferCount",stats.transfers.formatted())
        row("massActive",stats.active.formatted(),accent)
        row("arrivals",stats.arrived.formatted())
        row("tripFailures",stats.blocked.formatted(),stats.blocked>0 ? .orange:accent)
        row("ownedFleet",stats.parked.formatted())
        row("searchTries",stats.searches.formatted())
        row("worstQueue",stats.queued.formatted())
        row("personMinutes",value(Float(stats.duration)/Float(max(1,stats.assigned))/60)+" "+t("minutes"))
        row("tripReceipts",money(stats.charged))
        row("residual",String(stats.err),stats.err==0 ? accent:.orange)
        Divider()
        title("liveFleet","car.2")
        row("moving","\(flow.running.count)",accent)
        row("totalArrivals",flow.arrivals.formatted())
        row("boxPassed",counters.passed.formatted())
        row("holdSeconds",value(Float(counters.redWait)*0.10,1)+" s")
        row("overtakes",counters.laneChanges.formatted())
        row("flowRemoved",counters.removed.formatted())
        row("detours",counters.recovery.formatted())
        row("flowTotal",money(counters.paid))
        row("parked","\(flow.parked.count)")
        row("parkingTickets",String(flow.garages.tickets))
        row("parkingReturns",String(flow.garages.returned))
        row("parkingFails",String(flow.garages.missed))
        row("parkingEarnings",money(flow.garages.earned))
        numeric("parkRadius",options.parkSearch,50...500,step:25,unit:" m"){s.editTrafficOptions(\.parkSearch,$0)}
        Divider()
        check("laneChoice",options.laneChoice){s.editTrafficOptions(\.laneChoice,$0)}
        check("leisureRoutes",options.leisureRoutes){s.editTrafficOptions(\.leisureRoutes,$0)}.help(t("leisureHint"))
    }
    var roadControls:some View {
        VStack(alignment:.leading,spacing:11) {
            title("advancedTraffic","point.3.connected.trianglepath.dotted")
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:5) {
                ForEach(TrafficPage.allCases.filter{$0 != .vehicleRights && $0 != .laneSpeeds},id:\.self){page in
                    chip(page.rawValue,s.director.page==page){
                        if page.sectionTool {s.showSection(page)}
                        else {s.director.page=page}
                    }
                }
            }
            HStack(spacing:5){
                ForEach([TrafficPage.vehicleRights,.laneSpeeds],id:\.self){page in
                    Button{s.showSection(page)}label:{
                        Label(t(page.rawValue),systemImage:page == .vehicleRights ? "circle.grid.3x3.fill":"speedometer")
                            .instrument(12,weight:.semibold).frame(maxWidth:.infinity,minHeight:33)
                    }.buttonStyle(TouchPoint(on:s.director.page == page,hue:StudioPalette.amber))
                }
            }
            if s.director.page == .phasing {
                check("lightSwitch",s.director.lightSwitch){s.director.lightSwitch=$0}
            }
            if s.director.page == .segmentPolicy,s.director.stack==nil,s.director.turnSlot==nil {
                SectionLayers(s:s)
            }
            if s.director.page == .vehicleRights {PermissionPanel(s:s)}
            else if s.director.page == .laneSpeeds {SpeedPanel(s:s)}
            else if s.director.page == .parkingRules {ParkingRulesPanel(s:s)}
            else if s.director.page == .trafficStats {flowPanel}
            else if let source=s.director.source {
                if let node=s.signalNode,s.director.page != .segmentPolicy {
                    SignalApproach(s:s,node:node,source:source)
                    if s.director.page == .turns {turnEditor(node,source)}
                    else if s.director.page == .prioritySigns {priorityTools(node,source)}
                    else{signalPanel(node,source)}
                }else if s.director.page == .segmentPolicy {sectionEditor(source)}
                else if s.director.page == .prioritySigns,let part=s.rightSection {sectionPriorities(part)}
                else{Text(t("pickNode")).foregroundStyle(dim)}
            }else{Text(t("controlHint")).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)}
        }
    }
}
extension Studio {
    func editTrafficOptions<T>(_ path:WritableKeyPath<TrafficOptions,T>,_ value:T) {
        var options=city.traffic.preferences
        options[keyPath:path]=value;city.traffic.options=options;version+=1;dirty=true
    }
}

private struct ClearTrafficButton:View {
    @ObservedObject var s:Studio
    @State private var confirming=false
    var body:some View {
        Button(s.text("resetFlow"),role:.destructive){confirming=true}
            .disabled(s.busy)
            .confirmationDialog(s.text("clearTrafficConfirm"),isPresented:$confirming,titleVisibility:.visible){
                Button(s.text("resetFlow"),role:.destructive){
                    guard !s.busy else{return}
                    s.city.traffic.resetFlow()
                    s.city.ingestReceipts()
                    s.dirty=true;s.version+=1
                }
                Button(s.text("cancel"),role:.cancel){}
            }message:{Text(s.text("clearTrafficBody"))}
    }
}
