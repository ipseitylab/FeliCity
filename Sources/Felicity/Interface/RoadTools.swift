import SwiftUI
import simd

enum BoulevardKit:String,CaseIterable {
    case cadViaduct,cadFeeder,cadTransit,cadBRT,cadSkyBRT,cadMobility,cadCycle,cadGreen,cadExpress
    var section:Section {
        var s=Section.preset(self == .cadExpress ? .freeway:self == .cadCycle ? .street:.avenue)
        var left=[Strip](),center=[Strip]()
        switch self {
        case .cadViaduct:
            s = .preset(.freeway);s.elevation=11;s.stacking = .interchange
            s.lamps=true
            for k in 0..<s.lanes {s.configure(k,LaneControl(limit:80))}
            return s
        case .cadFeeder:
            left=[Strip(.sidewalk,width:3.1),Strip(.nonMotor,direction:-1,width:3),Strip(.green,width:1.65),
                  Strip(.bus,direction:-1),Strip(.drive,direction:-1),Strip(.drive,direction:-1)]
            center=[Strip(.pierReserve)]
            s.stacking = .interchange
        case .cadBRT,.cadSkyBRT:return .busRapidTransit(elevated:self == .cadSkyBRT)
        case .cadTransit:
            left=[Strip(.sidewalk),Strip(.nonMotor,direction:-1),Strip(.green,width:1.55),Strip(.bus,direction:-1),
                  Strip(.drive,direction:-1),Strip(.drive,direction:-1)]
            center=[Strip(.green,width:2.25)]
        case .cadMobility:
            left=[Strip(.sidewalk,width:2.6),Strip(.nonMotor,direction:-1,width:3.1),Strip(.green,width:1.45),
                  Strip(.drive,direction:-1,width:3.28),Strip(.drive,direction:-1,width:3.22)]
            center=[Strip(.green,width:1.65)]
        case .cadCycle:
            left=[Strip(.sidewalk),Strip(.nonMotor,direction:-1),Strip(.green,width:1.21),Strip(.drive,direction:-1)]
        case .cadGreen:
            left=[Strip(.sidewalk,width:3.8),Strip(.green,width:2.65),Strip(.parking),Strip(.drive,direction:-1)]
            center=[Strip(.green,width:3)]
        case .cadExpress:
            left=[Strip(.shoulder,width:2.28)]+Array(repeating:Strip(.drive,direction:-1,width:3.75),count:3)
            center=[Strip(.green,width:2.8)]
        }
        s.parts=left+center+left.reversed().map{Strip($0.kind,direction:1,width:$0.width)}
        s.walk=false;s.median=false;s.trees=self != .cadExpress;s.lamps=true;s.barrier=self == .cadExpress
        return s
    }
}
extension Section {
    mutating func openStrips() {
        if custom {return}
        let inside=walk ? 1:0
        let shoulder=Strip(.shoulder,width:verge)
        customize()
        var parts=self.parts ?? []
        parts.insert(shoulder,at:inside);parts.insert(shoulder,at:parts.count-inside)
        self.parts=parts
    }
    mutating func swapDirections(mirror:Bool) {
        guard var parts else{
            if way == .both {return}
            way = way == .forward ? .reverse:.forward;return
        }
        if mirror {remap((0..<count).reversed().map(Optional.some));parts.reverse()}
        for i in parts.indices where parts[i].kind.active {parts[i].direction *= -1}
        self.parts=parts
    }
}
extension Studio {
    func acceptSection(_ value:Section){
        var candidate=value
        if value.stacking==nil {
            candidate.stacking=section.stacking;candidate.crossDesign=section.crossDesign
            candidate.profile=section.profile;candidate.elevation=section.elevation
        }
        candidate.ending=section.ending
        candidate.water=section.water
        section=candidate;builder=false
        if usingProfile && alignment.stakes.isEmpty && value.stacking != nil {gradeInput = .suggested(candidate)}
    }
    func takeBackAnchor() {
        if anchors.isEmpty {return}
        if anchorLevels.count==anchors.count {anchorLevels.removeLast()}
        anchors.removeLast();discardPreview()
        draft=Draft(cursor:draft.cursor)
        draftID &+= 1
        refreshNeeded=true
    }
    func matchExtension() {
        guard followProfile,anchors.isEmpty,mode == .straight || mode == .arc || mode == .spline,
              let lock=draft.lock,case let .end(id,index)=lock.target,
              let road=city.plan.roads.first(where:{$0.id==id}),road.connector==nil,
              abs(road.section.elevation-section.elevation)<1.5 else{return}
        var profile=road.section
        profile.profile=section.profile
        profile.elevation=section.elevation
        if index==0 {profile.swapDirections(mirror:true)}
        for i in 0..<profile.count where profile.laneControl?[i] != nil {
            var value=profile.lanePolicy(i)
            value.destination=nil;value.lane=nil;profile.configure(i,value)
        }
        section=profile
    }
}
extension RoadClass {
    var key:String {
        switch self {
        case .street:"cadProfileRoad"
        case .avenue:"cadProfileAvenue"
        case .slip:"cadProfileSlip"
        case .rail:"cadProfileRail"
        case .freeway:"cadProfileFreeway"
        }
    }
}

struct RoadTools:View {
    @ObservedObject var s:Studio
    private var h:HUD{HUD(s:s)}
    private func t(_ key:String)->String{s.text(key)}
    private var section:Section {s.section}
    private var hue:Color {StudioPalette.amber}
    private var columns:[GridItem]{Array(repeating:GridItem(.flexible(),spacing:5),count:3)}
    private var modes:some View {
        LazyVGrid(columns:columns,spacing:5){
            ForEach(DrawMode.allCases.filter{$0 != .adaptiveHub && $0 != .engineered},id:\.self){mode in
                Button{s.changeMode(mode)}label:{
                    HStack(spacing:5) {
                        Image(systemName:h.icons[mode]!).font(.system(size:12.5,weight:.semibold))
                        Text(t(mode.rawValue)).instrument(11.5)
                    }.padding(.horizontal,4).frame(maxWidth:.infinity,minHeight:34)
                }.buttonStyle(TouchPoint(on:s.mode==mode,hue:mode == .erase ? StudioPalette.coral:hue))
                    .help(t(mode.rawValue))
            }
        }
    }
    @ViewBuilder private var extra:some View {
        if !s.anchors.isEmpty {
            HStack(spacing:6){
                Text(t("cadCount")+"  \(s.anchors.count)").instrument(12.5).foregroundStyle(hue)
                Spacer()
                if s.mode == .spline && s.anchors.count>=2 {
                    Button{s.finishCurve()}label:{
                        Label(t("done"),systemImage:"checkmark").instrument(12).padding(.horizontal,10).frame(height:28)
                    }.buttonStyle(TouchPoint(on:true))
                }
                BadgeButton(symbol:"arrow.uturn.backward",title:t("cadPrevious"),extent:28){s.takeBackAnchor()}
                BadgeButton(symbol:"xmark",title:t("cadEscape"),extent:28){s.cancel()}
            }
        }
        if s.mode == .grid {
            Stepper(value:$s.grid,in:1...12){h.row("cells",String(s.grid))}
            h.slider("orientation",$s.angle,-90...90,5,"°")
        }
        if s.mode == .roundabout {h.slider("radius",$s.radius,14...100,1)}
        if s.mode == .parallel {h.slider("gap",$s.gap,12...100,1)}
        if s.mode == .replace {Text(t("sampleRoad")+"  "+t("relocateRule")).foregroundStyle(hue).font(.caption).fixedSize(horizontal:false,vertical:true)}
    }
private var classes:some View {
        VStack(spacing:5) {
        HStack(spacing:5){
            ForEach([BoulevardKit.cadBRT,.cadSkyBRT],id:\.self){kit in
                let raised=kit == .cadSkyBRT
                Button{s.acceptSection(kit.section)}label:{
                    Label(t(kit.rawValue),systemImage:raised ? "road.lanes.curved.right":"bus.fill")
                        .instrument(11.5,weight:.semibold).frame(maxWidth:.infinity,minHeight:27)
                }.buttonStyle(TouchPoint(on:section.hasBRT && (section.elevation>4)==raised,hue:StudioPalette.aqua))
            }
        }
        standardClasses
        }
    }
    private var standardClasses:some View {
        HStack(spacing:5){
            ForEach(RoadClass.allCases,id:\.self){k in
                let choose=k==section.kind && !section.hasBRT
                Button{s.acceptSection(.preset(k))}label:{
                    VStack(spacing:0) {
                        RoadPortrait(section:.preset(k)).equatable().frame(height:40)
                        Text(t(k.key)).instrument(11.5).foregroundStyle(choose ? hue:StudioPalette.paper)
                    }.frame(maxWidth:.infinity,minHeight:59).padding(.bottom,4)
                        .background(.white.opacity(0.044),in:RoundedRectangle(cornerRadius:11))
                        .recess(11,selected:choose,color:hue).contentShape(Rectangle())
                }.buttonStyle(.plain).help(t(k.rawValue))
            }
        }
    }
    private var samples:some View {
        Button{s.roadChoices()}label:{
            Label(t("cadKits"),systemImage:"square.grid.2x2.fill").instrument(12)
                .padding(.horizontal,10).frame(height:29)
        }.buttonStyle(TouchPoint(hue:StudioPalette.amber)).help(t("cadKitHelp"))
    }
    private var roadSection:some View {
        VStack(spacing:8){
            HStack(spacing:5){
                Text(t("cadProfile")).instrument(12.5).foregroundStyle(dim)
                Spacer()
                samples
            }
            classes
            Button{s.section.openStrips();s.builder.toggle()} label:{
                HStack(spacing:10){
                    ZStack{
                        LightTable(tint:hue)
                        RoadPortrait(section:section).equatable().scaleEffect(1.05)
                    }.frame(width:124,height:85).clipShape(RoundedRectangle(cornerRadius:9))
                    VStack(alignment:.leading,spacing:7){
                        Text(t(section.custom ? "custom":"cadSection")).instrument(12,weight:.bold)
                        HStack(spacing:7) {
                            Text(h.value(section.half*2)+" m").instrument(15,weight:.bold).foregroundStyle(hue)
                            Text("·   \(section.count) "+t(section.kind == .rail ? "tracks":"lanes")).instrument(11).foregroundStyle(dim)
                        }
                        Label(t("cadDesign"),systemImage:"slider.horizontal.3").instrument(11.5)
                            .foregroundStyle(ink).padding(.vertical,5).padding(.horizontal,10)
                            .background(accent,in:RoundedRectangle(cornerRadius:7))
                    }
                    Spacer(minLength:1)
                }.padding(6).recess(13,selected:s.builder,color:accent).contentShape(Rectangle())
            }.buttonStyle(.plain).help(t("custom"))
            if section.custom {
                HStack(spacing:5){
                    button("cadFlip","arrow.up.arrow.down"){s.section.swapDirections(mirror:false)}
                    button("cadMirror","arrow.left.and.right.righttriangle.left.righttriangle.right"){s.section.swapDirections(mirror:true)}
                    BadgeButton(symbol:"arrow.counterclockwise",title:t("cadReset")){s.acceptSection(.preset(section.kind))}
                }
            }else{
                HStack(spacing:8){
                    Stepper(value:$s.section.lanes,in:1...8){Text(t(section.kind == .rail ? "tracks":"lanes")+"  \(section.lanes)").instrument(12.5)}.fixedSize()
                    ForEach(Direction.allCases,id:\.self){dir in
                        Button{s.section.way=dir}label:{
                            Text(t(dir.rawValue)).instrument(11).frame(maxWidth:.infinity,minHeight:27)
                        }.buttonStyle(TouchPoint(on:section.way==dir,hue:hue))
                    }
                }
            }
        }
    }
    private func button(_ key:String,_ sf:String,_ action:@escaping ()->Void)->some View{
        Button(action:action){
            Label(t(key),systemImage:sf).instrument(11.5).frame(maxWidth:.infinity,minHeight:30)
        }.buttonStyle(TouchPoint())
    }
    private var stagePicker:some View {
        HStack(spacing:6){
            ForEach(0..<3,id:\.self){i in
                Button{s.roadTab=i}label:{
                    Label(t(["roadShapeTab","roadGradeTab","roadDetailsTab"][i]),
                          systemImage:["road.lanes","square.3.layers.3d","tree.fill"][i])
                        .instrument(11.7).frame(maxWidth:.infinity,minHeight:34)
                }.buttonStyle(TouchPoint(on:s.roadTab==i,hue:hue))
            }
        }
    }
    private var levelText:String {
        section.elevation==0 ? "0.0 m":String(format:"%+.1f m",section.elevation)
    }
    private func shortcut(_ key:GameKey,_ alternate:UInt16)->String {
        let stroke=KeyStroke(alternate)
        let extra=s.bindings[key] != stroke && s.bindings.roadAction(stroke)==key
        return s.bindings.label(key)+(extra ? " (\(stroke.label))":"")
    }
    private var elevationControls:some View {
        VStack(spacing:5) {
            HStack(spacing:6) {
                if s.roadTab != 1 {
                    Button{s.roadTab=1}label:{
                        HStack(spacing:5) {
                            Image(systemName:"square.3.layers.3d")
                            Text(t(section.profile.rawValue)).lineLimit(1).minimumScaleFactor(0.8)
                            Image(systemName:"chevron.right").font(.system(size:9))
                        }.instrument(11.5).frame(maxWidth:.infinity,minHeight:28)
                    }.buttonStyle(TouchPoint()).help(t("editCivil"))
                }
                BadgeButton(symbol:"minus",title:t("lower")+"  "+s.bindings.label(.lower),extent:27){s.adjustElevation(up:false)}
                if s.roadTab==1 {StepSlider(value:$s.section.elevation,bounds:-36...60,step:s.step,tint:hue,origin:0)}
                Text(levelText).instrument(12.5,weight:.bold).monospacedDigit().foregroundStyle(hue).frame(width:61)
                BadgeButton(symbol:"plus",title:t("raise")+"  "+s.bindings.label(.higher),extent:27){s.adjustElevation(up:true)}
                BadgeButton(symbol:"arrow.counterclockwise",title:t("keyGroundLevel")+"  "+s.bindings.label(.groundLevel),extent:27){s.resetElevation()}
            }
            HStack(spacing:5) {
                Text("↓ "+shortcut(.lower,43))
                Text("↑ "+shortcut(.higher,47))
                Spacer(minLength:0)
                Text(h.value(s.step,s.step<1 ? 1:0)+" m")
                Text("· "+t("elevationFine"))
            }.instrument(10.5).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.82)
        }.disabled(!s.canAdjustElevation)
    }
    private var heightSteps:some View {
        HStack(spacing:4){
            Text(t("step")).instrument(11).foregroundStyle(dim)
            Spacer(minLength:0)
            ForEach([Float(0.1),0.5,1,2,3,5,10],id:\.self){n in
                Button{s.step=n}label:{Text(h.value(n,n<1 ? 1:0)).instrument(11.5).frame(width:26,height:24)}
                    .buttonStyle(TouchPoint(on:s.step==n,hue:hue,radius:7))
            }
        }
    }
    private var grade:some View {
        VStack(spacing:9) {
            HStack(spacing:4){
                ForEach(Profile.allCases,id:\.self){p in
                    let symbol=switch p {
                    case .automatic:"wand.and.stars"
                    case .grade:"road.lanes"
                    case .bridge:"road.lanes.curved.right"
                    case .tunnel:"mountain.2.fill"
                    case .quay:"water.waves"
                    }
                    Button{s.section.profile=p}label:{
                        VStack(spacing:4){
                            Image(systemName:symbol).font(.system(size:15))
                            Text(t(p.rawValue)).instrument(11)
                        }.frame(maxWidth:.infinity,minHeight:48)
                    }.buttonStyle(TouchPoint(on:section.profile==p,hue:hue))
                }
            }
            if s.mode != .roundabout {
                elevationControls
                heightSteps
            }
            if section.profile == .automatic || s.draft.survey.civil.noCover {
                let needsLength=s.draft.survey.civil.noCover
                Label(t(needsLength ? "shortBore":"civilHelp"),systemImage:needsLength ? "exclamationmark.triangle":"mountain.2")
                    .font(.system(size:11.5)).foregroundStyle(needsLength ? StudioPalette.amber:dim)
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
            }
            if section.kind != .slip && section.kind != .rail && (section.profile == .automatic || section.profile == .bridge) {
                StackOptions(s:s)
            }
            if (section.profile == .automatic || section.profile == .bridge) && section.kind != .slip {
                WaterDesignEditor(s:s)
            }
        }
    }
    private var details:some View {
        VStack(alignment:.leading,spacing:10){
            if ![RoadClass.slip,.rail].contains(section.kind){
                h.caption("cadEnding")
                HStack(spacing:4) {
                    ForEach(RoadEnd.allCases,id:\.self){v in
                        h.chip(v.rawValue,(section.ending ?? .automaticEnd)==v){
                            s.section.ending=v == .automaticEnd ? nil:v
                        }
                    }
                }
            }
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],alignment:.leading,spacing:8){
                if !section.custom {
                    h.feature("median",$s.section.median)
                    h.feature("walk",$s.section.walk)
                }
                h.feature("trees",$s.section.trees);h.feature("lamps",$s.section.lamps)
                h.feature("barrier",$s.section.barrier);h.feature("links",$s.links)
            }
            if section.kind == .street || section.kind == .avenue {
                h.rightMode(Binding(get:{section.rightLane ?? .rightAuto},set:{s.section.rightLane=$0}))
            }
            h.feature("cadFollow",$s.followProfile)
            Text(t("cadSample")).font(.system(size:11)).foregroundStyle(dim)
        }
    }
    var body:some View {
        if let bay=s.rightBay {
            VStack(alignment:.leading,spacing:11){
                h.title("widenRight","arrow.turn.up.right")
                h.row("sectionLength",h.value(bay.range.length,1)+" m")
                h.row("lanes",String(bay.style.count))
                Text(t("rightBayHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                if let problem=s.draft.problem {Text(t(problem)).font(.caption).foregroundStyle(StudioPalette.coral)}
                HStack {
                    h.chip("cancel",false){s.changeTool(.traffic)}
                    Button{s.commitLarge([])}label:{
                        HStack{
                            Text(t("stackApply"))
                            if let preview=s.draft.preview {Text(h.money(preview.price)).monospacedDigit()}
                        }.instrument(12,weight:.semibold).frame(maxWidth:.infinity,minHeight:34)
                    }.buttonStyle(TouchPoint(on:s.rightBayReady,hue:hue)).disabled(!s.rightBayReady)
                }
            }
        }else if s.mode == .adaptiveHub {
            InterchangePanel(s:s)
        }else{
        VStack(alignment:.leading,spacing:10){
            modes
            HStack(spacing:5) {
            Button{s.changeMode(.adaptiveHub)}label:{
                HStack(spacing:5) {
                    TransferPortrait(transfer:.crossTurbine).frame(width:38,height:30).clipped()
                    Text(t("adaptiveHub")).font(.system(size:12.5,weight:.semibold,design:.rounded))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.86)
                }.padding(.horizontal,5).frame(maxWidth:.infinity,minHeight:38).foregroundStyle(hue)
            }.buttonStyle(TouchPoint()).help(t("hubLocate"))
            Button{s.changeMode(.engineered)}label:{
                Label(t("engineered"),systemImage:"point.topleft.down.to.point.bottomright.curvepath")
                    .instrument(12.5,weight:.semibold).frame(maxWidth:.infinity,minHeight:38)
            }.buttonStyle(TouchPoint(on:s.usingProfile,hue:hue))
            }
            if s.usingRange {RoadRangePanel(s:s)}
            else if s.usingProfile {GradePanel(s:s)}
            else{extra}
            if s.mode != .erase {
                Divider()
                stagePicker
                if s.roadTab != 1 && !s.usingProfile && !s.usingRange && s.mode != .roundabout {
                    elevationControls
                }
                if s.roadTab==0 {
                    roadSection
                }else if s.roadTab==1 {
                    if s.usingProfile {
                        heightSteps
                        if section.kind != .slip && section.kind != .rail {StackOptions(s:s)}
                    }else{grade}
                }else{details}
            }else{
                Label(t("remove"),systemImage:"eraser.fill").foregroundStyle(StudioPalette.coral).padding(11).recess(11)
            }
        }
        }
    }
}
