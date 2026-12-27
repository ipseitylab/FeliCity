import SwiftUI
import simd

struct PocketPicker:View {
    @ObservedObject var s:Studio
    let value:Staging?
    let update:(Staging?)->Void
    var body:some View {
        let selected=value?.kind ?? .ordinary
        HStack(spacing:4) {
            ForEach(PocketKind.allCases,id:\.self){mode in
                Button {
                    update(mode == .ordinary ? nil:Staging(kind:mode,length:value?.length ?? 9))
                } label:{
                    VStack(spacing:4) {
                        Image(systemName:mode == .ordinary ? "minus":mode == .turnPocket ? "arrow.turn.up.left":"arrow.up")
                        Text(s.text(mode.rawValue)).instrument(10.5)
                    }.frame(maxWidth:.infinity,minHeight:45)
                }.buttonStyle(TouchPoint(on:selected==mode,hue:StudioPalette.amber))
            }
        }
        if selected != .ordinary,let value {
            Stepper(value:Binding(get:{value.length},set:{update(Staging(kind:selected,length:$0))}),in:6...24) {
                HStack{Text(s.text("pocketSpan"));Spacer();Text("\(value.length) m").instrument(12)}
            }.controlSize(.small)
        }
    }
}
struct LaneInspector:View {
    @ObservedObject var s:Studio
    let section:Section
    let index:Int
    var running:Int?
    let update:(LaneControl)->Void
    private var value:LaneControl {section.lanePolicy(index)}
    private var flow:Int {running ?? section.sign(index)}
    private func change(_ apply:(inout LaneControl)->Void) {
        var next=value;apply(&next)
        if next != value {update(next)}
    }
    private func clock(_ reverse:Reversal,from:Bool)->some View {
        let hour=from ? reverse.start:reverse.end
        return HStack(spacing:5){
            let blocked=from ? reverse.end:reverse.start
            Button{
                var v=(hour+23)%24
                if v==blocked {v=(v+23)%24}
                change{rule in if from {rule.tidal?.start=v}else{rule.tidal?.end=v}}
            }label:{Image(systemName:"minus.circle.fill")}
                .accessibilityLabel("−1 h")
            Text(String(format:"%02d:00",hour)).instrument(12).frame(width:43)
            Button{
                var v=(hour+1)%24
                if v==blocked {v=(v+1)%24}
                change{rule in if from {rule.tidal?.start=v}else{rule.tidal?.end=v}}
            }label:{Image(systemName:"plus.circle.fill")}
                .accessibilityLabel("+1 h")
        }.buttonStyle(.plain).padding(5).recess(8)
    }
    @ViewBuilder private func timeStrip(_ shift:Reversal)->some View {
        HStack {
            clock(shift,from:true)
            Image(systemName:"arrow.right").font(.system(size:10)).foregroundStyle(dim)
            clock(shift,from:false)
            if shift.end<shift.start {Text(s.text("endsTomorrow")).instrument(10).foregroundStyle(StudioPalette.amber)}
            Spacer()
        }
        VStack(spacing:4){
            HStack(spacing:2){
                ForEach(0..<24,id:\.self){h in
                    let reversed=shift.active(hour:h)
                    RoundedRectangle(cornerRadius:2).fill(reversed ? StudioPalette.amber:StudioPalette.aqua.opacity(0.46))
                        .frame(height:running != nil && h==s.city.town.hour%24 ? 17:10)
                }
            }.frame(height:17)
            HStack{ForEach(0...4,id:\.self){k in
                if k>0{Spacer()}
                Text(String(format:"%02d",k*6)).font(.system(size:9,design:.monospaced)).foregroundStyle(dim)
            }}
        }
        HStack(spacing:6){
            Toggle(s.text("workdaysOnly"),isOn:Binding(get:{shift.weekdays},set:{v in change{$0.tidal?.weekdays=v}}))
                .toggleStyle(.checkbox).controlSize(.small)
            Spacer()
            if running != nil {
                Label(s.text(flow==0 ? "tidalClearing":flow==section.sign(index) ? "tidalBase":"tidalTurned"),
                      systemImage:flow==0 ? "xmark":flow>0 ? "arrow.up":"arrow.down")
                    .instrument(11).foregroundStyle(flow==0 ? StudioPalette.coral:StudioPalette.aqua)
            }
        }
    }
    var body:some View {
        if (0..<section.count).contains(index){
            VStack(alignment:.leading,spacing:8) {
                HStack{
                    Image(systemName:section.role(index).icon).foregroundStyle(StudioPalette.sky)
                    Text(s.text("assetLaneRule")+" · "+String(index+1)).instrument(12)
                    Spacer()
                }
                let base=section.defaultSpeed(index,control:running==nil ? nil:s.rule,
                                              template:running==nil ? nil:s.city.plan.speedDefaults?[section.kind])
                SpeedDial(s:s,name:"lanePosted",speed:value.limit,fallback:base,maxSpeed:section.kind == .rail ? 350:160){speed in
                    change{$0.limit=speed}
                }
                if running==nil {
                    let defaults=section.standardPermissions(index,section.sign(index))
                    let rights=value.permissions ?? defaults
                    HStack{
                        Text(s.text("vehicleRights")).instrument(12)
                        Spacer()
                        Button(s.text("restoreDefault")){change{$0.permissions=nil}}.controlSize(.small)
                    }
                    AccessPalette(s:s,domain:section.domain(index),allowed:rights){user in
                        var mask=rights
                        mask.permit(user,!rights.allows(user))
                        change{$0.permissions=mask==defaults ? nil:mask}
                    }
                }
                if section.canReverse(index) {
                    Toggle(isOn:Binding(get:{value.tidal != nil},set:{v in change{$0.tidal=v ? Reversal():nil}})){
                        Label(s.text("tidalLane"),systemImage:"arrow.up.arrow.down")
                    }.toggleStyle(.switch).controlSize(.small).help(s.text("tidalHelp"))
                    if let shift=value.tidal {timeStrip(shift)}
                    if section.kind != .freeway && section.kind != .slip {
                        PocketPicker(s:s,value:value.pocket){next in change{$0.pocket=next}}
                            .help(s.text("stageHelp"))
                    }
                }
            }.padding(10).background(.white.opacity(0.046),in:RoundedRectangle(cornerRadius:10))
        }
    }
}

extension Studio {
    func setLane(_ end:LaneEnd,policy:LaneControl) {
        guard let index=city.plan.roads.firstIndex(where:{$0.id==end.road}),
              (0..<city.plan.roads[index].section.count).contains(end.lane) else{return}
        var next=city.plan
        let old=next.roads[index].section.lanePolicy(end.lane).pocket
        next.roads[index].section.configure(end.lane,policy)
        if let stage=policy.pocket,stage.kind != old?.kind {
            for j in built.net.byRoad[end.road] ?? [] {
                var node=built.net.junctions[j]
                guard node.active?.signal != nil else{continue}
                for k in node.arms.indices where node.arms[k].road==end.road {
                    node.arms[k].style=next.roads[index].section
                }
                node.connect()
                guard node.resolvedPockets?.keys.contains(where:{$0.road==end.road && $0.lane==end.lane})==true else{continue}
                node.adaptStagingSignal()
                if node.active?.signal != built.net.junctions[j].active?.signal {next.set(node.settings,at:node)}
            }
        }
        commitTraffic(next,roads:[end.road])
    }
    func setStaging(_ lane:LaneEnd,_ value:Staging?) {
        guard var node=signalNode else{return}
        if let value,value.kind != .ordinary,!node.links.contains(where:{$0.from==lane && node.turn($0)==value.turn}) {
            toast("noStageEntry");return
        }
        changeIntersection { config in
            config.modify(lane){$0.pocket=value}
            if config.signal != nil,node.configuredPocket(lane)?.kind != value?.kind {
                node.active=config
                node.connect()
                if node.staging(lane) != nil {
                    node.adaptStagingSignal()
                    config.signal=node.active?.signal
                }
            }
        }
    }
    func splitProgram(_ first:Maneuver,forBays:Bool=false) {
        guard let node=signalNode else{return}
        var fresh=SignalProgram.protectedTurns(node.arms,advance:first,bays:forBays ? node.resolvedPockets:nil)
        if let old=node.program(city.town.rules) {fresh.timedRightArms=old.rightTimings;fresh.offset=old.offset;fresh.group=old.group;fresh.actuation=old.actuation}
        changeIntersection{$0.signal=fresh}
        director.phase=0
    }
}
extension HUD {
    @ViewBuilder func stagingEditor(_ node:Junction,_ lane:LaneEnd)->some View {
        if let arm=node.arms.first(where:{$0.id==lane.arm}),arm.style.canReverse(lane.lane),node.paved,!node.isCircle {
            let override=node.active?.movement(lane)?.pocket
            let stage=node.configuredPocket(lane)
            HStack{
                caption("pocketKind")
                Spacer()
                if override != nil {
                    Button(t("ruleParent")){s.setStaging(lane,nil)}
                        .buttonStyle(.plain).foregroundStyle(accent).font(.caption)
                }
            }
            PocketPicker(s:s,value:stage){next in
                s.setStaging(lane,next ?? Staging(kind:.ordinary))
            }
            if let stage {
                if let bay=node.resolvedPockets?[lane] {
                    row("pocketProjected",value(bay.finish-bay.begin,1)+" m")
                    Text(t("stageHelp")).font(.caption).foregroundStyle(StudioPalette.aqua).fixedSize(horizontal:false,vertical:true)
                    if node.program(town.rules)?.supportsStage(arm.id,turn:stage.turn) != true {
                        Text(t("pocketDisabled")).font(.caption).foregroundStyle(StudioPalette.amber)
                        chip("protectTurns",false){s.splitProgram(stage.turn,forBays:true)}
                    }
                }else{Text(t("pocketShort")).font(.caption).foregroundStyle(StudioPalette.amber)}
            }
        }
    }
    @ViewBuilder func signalLamps(_ node:Junction,_ source:LaneEnd,_ program:SignalProgram) -> some View {
        if let arm=node.arms.first(where:{$0.id==source.arm}) {
            let heads=node.lamps(arm,program:program,clock:s.city.traffic.simulationTime,rules:town.rules,sensed:s.city.traffic.detector(node))
            HStack(spacing:7) {
                if heads.isEmpty {Text(t("lampNoVehicle")).foregroundStyle(dim)}
                ForEach(Array(heads.reversed().enumerated()),id:\.offset){_,face in
                    let tone=face.aspect.tint
                    let move=node.representative(arm,face)
                    let number=program.remaining(arm.id,move,at:s.city.traffic.simulationTime,lane:face.lane)
                    let label=(face.lane.map{"\($0+1) · "} ?? "")+t(face.movement?.rawValue ?? "oneLens")
                    VStack(spacing:5) {
                        HStack(spacing:5){
                            Image(systemName:face.movement?.icon ?? "circle.fill")
                                .font(.system(size:16,weight:.bold))
                            if let number {Text("\(number)").instrument(14,weight:.bold)}
                        }.foregroundStyle(tone).frame(minHeight:25)
                        Text(label).instrument(11,weight:.medium).foregroundStyle(dim)
                    }.frame(maxWidth:.infinity,minHeight:55)
                        .background(ink.opacity(0.92),in:RoundedRectangle(cornerRadius:11))
                        .accessibilityElement(children:.ignore)
                        .accessibilityLabel(label+" · "+t("lampState"+String(face.aspect.rawValue)))
                        .accessibilityValue(number.map{"\($0) s"} ?? "")
                }
            }
            let split=program.protectsJunction(node)
            let straightFirst=program.phases.first?.heads.contains{$0.green.permits(.through)} == true
            caption("wholeJunctionTiming")
            HStack(spacing:5){
                chip("lightGrouped",!split){
                    var common=SignalProgram.automatic(node.arms)
                    common.timedRightArms=program.rightTimings
                    common.offset=program.offset;common.group=program.group;common.actuation=program.actuation
                    s.changeIntersection{$0.signal=common};s.director.phase=0
                }
                chip("protectLeft",split && straightFirst){s.splitProgram(.leftTurn)}
                chip("protectRight",split && !straightFirst){s.splitProgram(.through)}
            }
            HStack(spacing:5){
                caption("headStyle")
                ForEach(HeadStyle.allCases,id:\.self){style in
                    let selected=(node.entry(arm.id).heads ?? .adaptiveHeads)==style
                    let symbol=style == .adaptiveHeads ? "wand.and.stars":style == .roundHeads ? "circle.fill":"arrow.turn.up.left"
                    let label=t(style == .adaptiveHeads ? "commonAuto":style == .roundHeads ? "commonRound":"commonArrow")
                    Button{s.changeIntersection(false){$0.modify(arm.id){$0.heads=style}}}label:{
                        HStack(spacing:3){
                            Image(systemName:symbol).font(.system(size:10))
                            Text(label).instrument(11)
                        }.frame(maxWidth:.infinity,minHeight:30)
                    }.buttonStyle(TouchPoint(on:selected,hue:accent)).help(t(style.rawValue))
                }
            }.help(t("varyingSignals"))
            if split && node.entry(arm.id).heads == .roundHeads {
                Text(t("sharedLightsHelp")).font(.caption).foregroundStyle(StudioPalette.amber)
            }
        }
    }
}
