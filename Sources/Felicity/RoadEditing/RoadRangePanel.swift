import SwiftUI
import simd
import FelicityContracts

extension Studio {
    var usingRange:Bool {tool == .road && (mode == .erase || mode == .replace)}
    func rangePointer(_ point:V2,_ screen:V2,_ size:V2,bypass:Bool) {
        var guide=Draft()
        guide.cursor=point
        draftID &+= 1
        let projection=Projection(camera:city.rig.camera,size:size)
        let enabled=snaps.contains(.node) && !bypass
        let reach=enabled ? clamp(city.rig.camera.range*0.017,4,38):0
        let net=built.net
        guard let hit=net.editMark(point,plan:city.plan,land:city.land,level:roadLevel,magnet:reach,
                                   preferred:rangeStart?.road,view:projection,cursor:screen),
              let road=city.plan.roads.first(where:{$0.id==hit.road}) else{
            discardPreview();draft=guide;return
        }
        guide.cursor=hit.point.plane;guide.workMark=hit
        let axis=Chainage(net.design.alignment(road))
        if editExtent == .hubSection,mode == .replace,let limits=net.hubRange(road,axis) {
            guide.dots=[axis.point(limits.from),axis.point(limits.to)]
        }else if enabled {
            guide.dots=net.editStations(road,axis).filter{abs($0-hit.station)<max(90,reach*14)}.map(axis.point)
        }
        var spans=[RoadRange]()
        if editExtent == .customSection {
            guard let start=rangeStart else{discardPreview();draft=guide;return}
            do{spans=try net.between(start,hit,plan:city.plan)}
            catch{discardPreview();guide.problem=local(error);draft=guide;return}
        }else{
            // A click just before a junction works on the near section even
            // when the endpoint marker has snapped onto the junction centre.
            let pos=RoadMark(road:road.id,station:axis.closest(point),point:hit.point,snapped:false)
            spans=[net.workRange(pos,road:road,extent:mode == .erase && editExtent == .hubSection ? .nodeSection:editExtent)]
            if mode == .erase,editExtent == .wholeRoad,let interior=road.removableApproach(axis) {
                spans=[interior]
            }
        }
        guide.workRanges=spans
        for span in spans {
            if let road=city.plan.roads.first(where:{$0.id==span.road}) {
                guide.paths.append(span.line(Chainage(net.design.alignment(road))))
                guide.survey.meters+=span.length
            }
        }
        queuePreview([],guide)
    }
    func rangeClick(){
        guard let hit=draft.workMark else{toast("pickRoad");return}
        if editExtent == .customSection,rangeStart==nil {
            rangeStart=hit;discardPreview();return
        }
        guard draft.workRanges != nil else{toast(draft.problem ?? "pickRoad");return}
        commitLarge([])
    }
}

struct RoadRangePanel:View {
    @ObservedObject var s:Studio
    private var tint:Color {s.mode == .erase ? StudioPalette.coral:StudioPalette.amber}
    private var tip:String {
        switch s.editExtent {
        case .nodeSection:"rangeBetweenNodes"
        case .customSection:s.rangeStart==nil ? "rangePickA":"rangePickB"
        case .hubSection:s.mode == .erase ? "rangeBetweenNodes":"rangeJunction"
        case .wholeRoad:"rangeEntire"
        }
    }
    private func choices<T:RawRepresentable & Hashable>(_ values:[T],selected:Binding<T>)->some View where T.RawValue==String {
        HStack(spacing:4) {
            ForEach(values,id:\.self){value in
                Button{
                    s.cancel();selected.wrappedValue=value;s.refreshNeeded=true
                }label:{
                    Text(s.text(value.rawValue)).instrument(11.5).lineLimit(1).minimumScaleFactor(0.74)
                        .frame(maxWidth:.infinity,minHeight:26)
                }.buttonStyle(TouchPoint(on:selected.wrappedValue==value,hue:tint))
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            choices(EditExtent.allCases.filter{s.mode == .replace || $0 != .hubSection},selected:Binding(
                get:{s.mode == .erase && s.editExtent == .hubSection ? .nodeSection:s.editExtent},
                set:{s.editExtent=$0}))
            choices(PickLevel.allCases,selected:$s.roadLevel)
            HStack(spacing:6) {
                Image(systemName:"point.topleft.down.to.point.bottomright.curvepath").foregroundStyle(tint)
                Text(s.text(tip)).font(.system(size:11.5,weight:.semibold,design:.rounded))
                    .lineLimit(2).fixedSize(horizontal:false,vertical:true).help(s.text(tip))
                Spacer(minLength:0)
                if let spans=s.draft.workRanges {
                    Text(String(format:"%.1f m",spans.reduce(Float(0)){$0+$1.length})).instrument(12,weight:.bold).foregroundStyle(tint)
                }
                if s.rangeStart != nil {BadgeButton(symbol:"xmark",title:s.text("cadEscape"),extent:24){s.cancel()}}
            }
            if s.mode == .replace {
                Toggle(s.text("rangePreserve"),isOn:$s.keepProfile).toggleStyle(.switch).controlSize(.mini)
                    .font(.caption).onChange(of:s.keepProfile){s.refreshNeeded=true}
            }
        }.padding(9).recess(11)
    }
}
