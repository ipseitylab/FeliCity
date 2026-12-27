import SwiftUI

extension Snap {
    var symbol:String {
        switch self {
        case .node:"scope"
        case .angle:"angle"
        case .length:"ruler"
        case .grid:"square.grid.3x3"
        case .parallelAxis:"road.lanes"
        case .extensionLine:"arrow.up.right.and.arrow.down.left"
        case .contour:"mountain.2.fill"
        }
    }
    var label:String {self == .grid ? "gridSnap":rawValue}
}
struct SnapPanel:View {
    @ObservedObject var s:Studio
    @State private var expanded=true
    private func t(_ k:String)->String {s.text(k)}
    private func choice(_ snap:Snap)->some View {
        let on=s.snaps.contains(snap),engaged=s.draft.active.contains(snap)
        return Button{
            if on {s.snaps.remove(snap)}else{s.snaps.insert(snap)}
        }label:{
            HStack(spacing:9) {
                Image(systemName:snap.symbol).font(.system(size:12,weight:.semibold)).frame(width:24,height:24)
                    .foregroundStyle(on ? ink:dim)
                    .background(on ? engaged ? StudioPalette.amber:accent:Color.white.opacity(0.064),in:RoundedRectangle(cornerRadius:7))
                Text(t(snap.label)).instrument(12,weight:engaged ? .bold:.medium)
                    .foregroundStyle(engaged ? StudioPalette.amber:on ? StudioPalette.paper:dim)
                Spacer(minLength:1)
                if engaged {Circle().fill(StudioPalette.amber).frame(width:6,height:6)}
                Image(systemName:on ? "checkmark":"plus").font(.system(size:10,weight:.bold)).foregroundStyle(on ? accent:dim)
            }.padding(.trailing,4).frame(height:27)
        }.buttonStyle(TouchPoint(quiet:true)).help(t(snap.label))
            .accessibilityValue(t(on ? "enabled":"garageOut"))
    }
    var body:some View {
        VStack(spacing:6) {
            HStack(spacing:5){
                Button{expanded.toggle()}label:{
                    HStack(spacing:7){
                        Image(systemName:"scope").foregroundStyle(accent)
                        Text(t("cadSnap")).instrument(13)
                        Text("\(s.snaps.count)").instrument(11.5).foregroundStyle(accent)
                        Spacer(minLength:0)
                        Image(systemName:expanded ? "chevron.up":"chevron.down").font(.system(size:10,weight:.bold))
                    }.padding(.horizontal,4).frame(height:25).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if expanded {
                    Menu {
                        Button(t("cadSnapsOn")){s.snaps=Set(Snap.allCases)}
                        Button(t("cadSnapsOff")){s.snaps=[]}
                        Button(t("cadRestore")){s.snaps=[.node,.extensionLine]}
                    }label:{Image(systemName:"ellipsis").fontWeight(.bold).frame(width:23,height:22)}
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
            }
            if expanded {
                Divider()
                ForEach(Snap.allCases,id:\.self){choice($0)}
                Divider()
                Toggle(t("guides"),isOn:$s.guides).font(.system(size:12,weight:.medium))
                    .toggleStyle(.switch).controlSize(.small).tint(accent).padding(.horizontal,2)
                Text(t("cadClear")).instrument(10,weight:.medium).foregroundStyle(dim).padding(.vertical,2)
            }
        }.padding(12).frame(width:expanded ? 199:157).cockpit(16,color:accent)
    }
}

private struct CompassNeedle:View {
    @ObservedObject var s:Studio
    @ObservedObject var projection:MapProjection
    var body:some View {
        Image(systemName:"location.north.fill").font(.system(size:14,weight:.heavy))
            .foregroundStyle(StudioPalette.amber).rotationEffect(.radians(Double(-s.viewRig.camera.yaw)))
    }
}

struct MapButtons:View {
    @ObservedObject var s:Studio
    private func t(_ k:String)->String {s.text(k)}
    var body:some View {
        HStack(spacing:5) {
            BadgeButton(symbol:"magnifyingglass",title:t("cityDesk")+"  ⌘K",active:s.desk != nil,extent:30){s.openDesk()}
            Button {
                s.runKey(.northUp)
            }label:{
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.3),lineWidth:1).frame(width:31,height:31)
                    CompassNeedle(s:s,projection:s.projection)
                }.frame(width:33,height:33).contentShape(Circle())
            }.buttonStyle(.plain).help(t("northUp"))
            BadgeButton(symbol:"square.3.layers.3d",title:t("mapServiceLayers"),active:s.showInformation || s.activeLayer != .normal,extent:30){s.showInformation.toggle()}
            BadgeButton(symbol:"scope",title:t("home"),extent:30){s.camera(.orbit)}
            BadgeButton(symbol:"camera.fill",title:t("photo"),extent:30){s.savePanel(photo:true)}
            BadgeButton(symbol:s.city.town.bulletins?.active.isEmpty==false ? "bell.badge.fill":"bell",
                        title:t("cityBulletins"),active:s.tool == .manage && s.page==8,extent:30){s.changeManagement(8)}
            BadgeButton(symbol:"waveform.path.ecg",title:t("survey"),active:s.tool == .survey,extent:30){s.changeTool(.survey)}
        }.padding(7).cockpit(16)
        if let queue=s.city.town.streetReview,!queue.isEmpty,s.movingSite==nil {
            Button{s.visitSetback()}label:{
                HStack(spacing:7){
                    Image(systemName:"building.2.crop.circle.fill")
                    Text(t("relocateSites")+"  \(queue.count)").instrument(12,weight:.semibold)
                    Image(systemName:"scope")
                }.foregroundStyle(StudioPalette.amber).padding(.horizontal,11).frame(height:35)
                    .cockpit(13,color:StudioPalette.amber)
            }.buttonStyle(.plain).help(t("relocateCycle"))
        }
    }
}
struct BuildReadout:View {
    @ObservedObject var s:Studio
    let limit:CGFloat
    private var h:HUD{HUD(s:s)}
    private func t(_ k:String)->String{s.text(k)}
    private func value(_ k:String,_ val:String,bad:Bool=false)->some View {
        VStack(alignment:.leading,spacing:2){
            Text(t(k)).instrument(10.5,weight:.medium).foregroundStyle(dim)
            Text(val).instrument(13,weight:.bold).foregroundStyle(bad ? StudioPalette.coral:StudioPalette.paper)
        }
    }
    private var survey:some View {
        let q=s.draft.survey
        return HStack(spacing:13) {
            value("distance",q.meters>0 ? h.value(q.meters)+" m":"—")
            Divider().frame(height:24)
            value("cadPeak",q.meters>0 ? h.value(q.grade)+"%":"—",bad:q.grade>s.section.designSlope*100+0.01)
            Divider().frame(height:24)
            value("cadSpan",q.radius.isFinite && q.radius<100000 ? h.value(q.radius,0)+" m":"—",bad:q.radius<s.section.half)
            Divider().frame(height:24)
            value("cadBridge",q.clearance.isFinite ? h.value(q.clearance)+" m":"—",bad:q.unsafe)
            if let p=s.draft.preview {
                Divider().frame(height:24)
                value("cadBill",h.compactMoney(p.price))
            }
        }.padding(.horizontal,15).padding(.vertical,9).cockpit(14,color:StudioPalette.amber)
    }
    private var action:some View {
        let problem=s.draft.problem != nil || !s.message.isEmpty
        let lock=s.tool == .road && s.draft.lock != nil
        let hue=problem ? StudioPalette.amber:lock ? accent:s.activity.tint
        return HStack(spacing:7) {
            if s.busy {ProgressView().controlSize(.small)}
            else{Image(systemName:problem ? "exclamationmark.triangle.fill":lock ? "scope":"cursorarrow.rays")
                .font(.system(size:13,weight:.semibold)).foregroundStyle(hue)}
            if lock && !problem {Text(t("cadLocked")).instrument(11).foregroundStyle(accent)}
            Text(t(s.hint)).font(.system(size:12.5,weight:.medium)).lineLimit(2).multilineTextAlignment(.leading)
                .minimumScaleFactor(0.84).fixedSize(horizontal:false,vertical:true)
            if s.showBuilding,let item=s.draft.building,item.valid {
                Text(h.compactMoney(item.cost)).instrument(12.5).foregroundStyle(accent)
            }
            if let item=s.draft.tarmac {Text("\(Int(item.span)) m  ·  "+h.compactMoney(item.cost)).instrument(12).foregroundStyle(accent)}
            if !s.anchors.isEmpty || !s.campus.outline.isEmpty || !s.planning.outline.isEmpty || !s.transit.anchors.isEmpty {
                Button{s.cancel()}label:{
                    Text("esc").instrument(10).padding(.horizontal,5).padding(.vertical,2).recess(4)
                }.buttonStyle(.plain).help(t("cadEscape"))
            }
        }.padding(.horizontal,14).padding(.vertical,8).cockpit(14,color:hue)
    }
    var body:some View {
        VStack(spacing:7){
            if let p=s.draft.preview,s.mode == .replace,!p.setbacks.moves.isEmpty {
                Label(t("automaticSetback")+"  \(p.setbacks.moves.count)",systemImage:"arrow.up.backward.and.arrow.down.forward.square.fill")
                    .instrument(12).foregroundStyle(StudioPalette.aqua).padding(8).cockpit(12,color:StudioPalette.aqua)
            }
            if let p=s.draft.preview,s.mode == .replace,!p.setbacks.additions.isEmpty {
                Label(t("relocateLater")+"  \(p.setbacks.additions.count)",systemImage:"arrow.up.right.square.fill")
                    .instrument(12).foregroundStyle(StudioPalette.amber).padding(9).cockpit(12,color:StudioPalette.amber)
            }
            if s.busy || !s.message.isEmpty || s.panel || !s.anchors.isEmpty || s.movingSite != nil {action}
            if s.tool == .road && (s.draft.survey.meters>0 || s.draft.preview != nil) {survey}
        }.frame(maxWidth:max(348,limit))
    }
}
