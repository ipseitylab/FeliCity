import SwiftUI
import simd
import FelicityContracts

extension Studio {
    func beforeJunction(_ node:Junction,source:LaneEnd,borrow:Bool) {
        guard let road=city.plan.roads.first(where:{$0.id==source.road}) else{return}
        let axis=Chainage(built.net.fitted(road))
        guard let ref=OpeningReference(node,source.arm,axis:axis) else{toast("medianUnavailable");return}
        let length=ref.sign>0 ? ref.stop:axis.length-ref.stop
        let station=ref.station(before:min(borrow ? 48:38,max(0,length-23)))
        roadID=road.id
        startOpening(road,at:axis.point(station).plane)
        director.openingReference=ref;director.locating=false
        director.turnSlot?.face(ref.sign>0 ? .forward:.reverse)
        director.cursor=axis.point(station).plane
        if let previous=(road.openings ?? []).filter({$0.sign==ref.sign && ref.distance(to:$0.station)>0 && ref.distance(to:$0.station)<=125})
            .min(by:{abs($0.station-station)<abs($1.station-station)}) {
            director.turnSlot=previous
        }
        if borrow {
            director.turnSlot?.borrow=ref.sign
            if let width=director.turnSlot?.width,width<MedianOpening.minimumBorrowWidth {director.turnSlot?.width=MedianOpening.minimumBorrowWidth}
        }
    }
    func startOpening(_ road:Road,at point:V2?=nil) {
        let rule=Chainage(built.net.fitted(road))
        let pick=point ?? director.cursor ?? rule.point(rule.length/2).plane
        let s=rule.closest(pick)
        let list=road.openings ?? []
        let next=(list.map(\.id).max() ?? 0)+1
        director.openingReference=nil
        let source=director.source
        let backward=source?.road==road.id && source?.along==1
        director.turnSlot=MedianOpening(id:next,station:s,direction:backward ? .reverse:.forward)
        director.center=nil
        director.page = .segmentPolicy
        director.locating=true
    }
    func selectOpening(at point:V2)->Bool {
        guard let hit=accessHit(point,screen:cursorScreen),
              let road=city.plan.roads.first(where:{$0.id==hit.road}),let cuts=road.openings,
              let edges=road.section.middleEdges else{return false}
        let axis=Chainage(built.net.fitted(road)),station=axis.closest(point)
        let offset=dot(point-axis.point(station).plane,axis.normal(station))
        guard offset>=edges.x-1.6,offset<=edges.y+1.6,
              let cut=cuts.first(where:{$0.covers(station)}) else{return false}
        roadID=road.id;director.center=nil;director.page = .segmentPolicy
        let sign=cut.sign
        let candidates=(0..<road.section.count).filter{road.section.sign($0)==sign}
        if let lane=candidates.min(by:{abs(road.section.offset($0))<abs(road.section.offset($1))}) {
            focusLane(lane)
        }else{focusLane(0)}
        director.cursor=axis.point(cut.station).plane
        director.turnSlot=cut;director.locating=false;director.openingReference=nil
        return true
    }
    func moveOpening(_ p:V2)->Bool {
        guard director.page == .segmentPolicy,director.locating,director.turnSlot != nil,let road=selectedRoad else{return false}
        let rule=Chainage(built.net.fitted(road))
        let s=rule.closest(p)
        guard distance(rule.point(s).plane,p)<road.section.half+16 else{toast("medianPick");return true}
        director.turnSlot?.station=s;director.cursor=rule.point(s).plane;director.locating=false
        return true
    }
    func endOpening(){
        director.locating=false;director.turnSlot=nil;director.openingReference=nil
    }
    func applyOpening(delete:Bool=false){
        guard !busy,let road=selectedRoad,let opening=director.turnSlot,
              let index=city.plan.roads.firstIndex(where:{$0.id==road.id}) else{return}
        do{
            var p=city.plan
            if !delete {try road.validateOpening(opening,built.net)}
            var list=road.openings ?? []
            list.removeAll{$0.id==opening.id}
            if !delete {list.append(opening)}
            p.roads[index].openings=list.isEmpty ? nil:list.sorted{$0.station<$1.station}
            if !delete,opening.borrow != nil,let site=p.roads[index].borrowSite(opening,net:built.net,axis:Chainage(built.net.fitted(road))) {
                var node=built.net.junctions[site.junction]
                let current=node.program(city.town.rules)
                node.borrowSites.removeAll{$0.arm==site.arm}
                node.borrowSites.append(site)
                node.prepareSignals()
                if !site.supported(node,by:current) {
                    var settings=node.settings
                    var protected=SignalProgram.protectedTurns(node.arms,bays:node.resolvedPockets)
                    if let prior=settings.signal ?? current {
                        protected.timedRightArms=prior.rightTimings
                        protected.offset=prior.offset;protected.group=prior.group;protected.actuation=prior.actuation
                    }
                    guard site.supported(node,by:protected) else{throw Violation("invalidSignal")}
                    settings.signal=protected;p.set(settings,at:node)
                }
            }
            try p.validate()
            commitTraffic(p,roads:[road.id])
            endOpening()
        }catch{toast(local(error))}
    }
}
struct MedianControls:View {
    @ObservedObject var s:Studio
    let road:Road
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String{s.text(key)}
    private var rule:Chainage {Chainage(s.built.net.fitted(road))}
    private func issue(_ m:MedianOpening)->String? {
        do{try road.validateOpening(m,s.built.net);return nil}catch{return s.local(error)}
    }
    @State private var widthDraft:String?
    @FocusState private var typingWidth:Bool
    private func metres(_ text:String)->Float? {
        let digits=text.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")
        guard let value=Float(digits),value.isFinite else{return nil}
        return value
    }
    private func openingWidth(_ m:MedianOpening)->some View {
        let bounds=m.widthBounds
        let width=Binding<Float>(get:{s.director.turnSlot?.width ?? m.width},set:{v in
            guard v.isFinite else{return}
            s.director.turnSlot?.width=clamp((v*10).rounded()/10,bounds.lowerBound,bounds.upperBound)
        })
        // Preserve incomplete input such as "2" and "21." while typing.
        // Only valid values update the live preview or the Apply action.
        let input=Binding<String>(get:{widthDraft ?? h.value(m.width,1)},set:{text in
            widthDraft=text
            if let v=metres(text),bounds.contains(v) {width.wrappedValue=v}
        })
        return VStack(spacing:4) {
            HStack {
                Text(t("gateWidth")).instrument(12).foregroundStyle(dim)
                Spacer()
                TextField(t("gateWidth"),text:input)
                    .multilineTextAlignment(.trailing).monospacedDigit().frame(width:58)
                    .focused($typingWidth)
                    .onSubmit{typingWidth=false}
                    .onChange(of:typingWidth){_,typing in
                        if !typing {widthDraft=nil}
                    }
                    .onChange(of:m.id){_,_ in widthDraft=nil}
                    .onDisappear{widthDraft=nil}
                Text("m").instrument(12)
                Stepper(t("gateWidth"),value:width,in:bounds,step:0.5).labelsHidden().controlSize(.small)
            }
            StepSlider(value:width,bounds:bounds,step:0.5)
            HStack {
                Text(h.value(bounds.lowerBound,0)+" m")
                Spacer()
                Text(h.value(bounds.upperBound,0)+" m")
            }.font(.caption).foregroundStyle(dim)
        }
    }
    var body:some View {
        let list=road.openings ?? []
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Label(t("medianPort"),systemImage:"arrow.uturn.left.circle.fill").instrument(12,weight:.semibold)
                Spacer()
                if s.director.turnSlot==nil {
                    h.chip("newGate",false){s.startOpening(road)}
                }
            }
            if !list.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:6){
                        ForEach(list){cut in
                            Button{s.director.turnSlot=cut;s.director.locating=false;s.director.openingReference=nil}label:{
                                Text((cut.sign>0 ? "→ ":"← ")+h.value(cut.station,0)+" m · "+h.value(cut.width,1)+" m").instrument(12).padding(.horizontal,8).frame(height:28)
                            }.buttonStyle(TouchPoint(on:s.director.turnSlot?.id==cut.id,hue:StudioPalette.aqua))
                        }
                    }
                }
            }
            if let m=s.director.turnSlot {
                let length=rule.length
                let existing=list.contains(where:{$0.id==m.id})
                let problem=issue(m)
                let invalidWidth=widthDraft.map{draft in
                    guard let v=metres(draft) else{return true}
                    return !m.widthBounds.contains(v)
                } ?? false
                if length>28 {
                    HStack {
                        Text(t("gateStation")).instrument(12).foregroundStyle(dim)
                        Spacer()
                        Text(h.value(m.station,1)+" / "+h.value(length,0)+" m").instrument(12)
                    }
                    StepSlider(value:Binding(get:{m.station},set:{s.director.turnSlot?.station=$0}),bounds:0...length,step:0.5)
                }
                if let ref=s.director.openingReference {
                    h.numeric("beforeStopLine",Int(ref.distance(to:m.station).rounded()),0...Int(length),unit:" m"){v in
                        s.director.turnSlot?.station=clamp(ref.station(before:Float(v)),0,length)
                    }
                }
                openingWidth(m)
                    .foregroundStyle(invalidWidth ? StudioPalette.amber:.white)
                Picker(t("openingDirection"),selection:Binding(get:{m.direction},set:{dir in
                    s.director.turnSlot?.face(dir)
                    let count=road.section.medianLanes(dir == .forward ? -1:1).count
                    if m.landing>count {s.director.turnSlot?.landing=0}
                })) {
                    Text(t("forward")).tag(Direction.forward)
                    Text(t("reverse")).tag(Direction.reverse)
                }.pickerStyle(.segmented)
                h.check("borrowLeft",m.borrow != nil){on in
                    s.director.turnSlot?.borrow=on ? m.sign:nil
                    if !on {s.director.turnSlot?.borrowOnly=nil}
                    if on && m.width<MedianOpening.minimumBorrowWidth {s.director.turnSlot?.width=MedianOpening.minimumBorrowWidth}
                }
                if m.borrow != nil {
                    if list.contains(m) {
                        let lanes=s.built.streets.lanes
                        let id=lanes.borrowByKey[BorrowKey(road:road.id,cut:m.id)]
                        let enabled=id.flatMap{lanes.borrowLanes[$0]}.map { lane in
                            let node=lanes.junctions[lane.site.junction].node
                            let rules=s.city.town.rules
                            return lane.site.available(node,rules:rules) && lane.site.supported(node,by:node.program(rules))
                        } ?? false
                        Text(t(enabled ? "borrowActive":"borrowStandby")).font(.caption).foregroundStyle(enabled ? StudioPalette.aqua:StudioPalette.amber)
                    }
                    h.check("borrowExclusive",m.borrowOnly==true){v in s.director.turnSlot?.borrowOnly=v ? true:nil}
                    Text(t("borrowSetupHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                }
                if m.borrowOnly != true {
                    let limit=road.section.medianLanes(-m.sign).count
                    Picker(t("gateLanding"),selection:Binding(get:{m.landing},set:{s.director.turnSlot?.landing=$0})){
                        Text(t("autoLane")).tag(0)
                        ForEach(0..<min(8,limit),id:\.self){i in Text(t("insideOut")+" \(i+1)").tag(i+1)}
                    }
                }
                if let problem {
                    Text(problem).font(.system(size:11.5)).foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
                }else if s.director.locating {
                    Text(t("medianPick")).font(.system(size:11.5)).foregroundStyle(StudioPalette.aqua)
                }
                HStack {
                    h.chip("pickOnAxis",s.director.locating){s.director.locating.toggle()}
                    h.chip("applyGate",true){s.applyOpening()}.disabled(invalidWidth || problem != nil)
                    if existing {BadgeButton(symbol:"trash",title:t("erase"),extent:27){s.applyOpening(delete:true)}}
                    BadgeButton(symbol:"xmark",title:t("cancel"),extent:27){s.endOpening()}
                }
            }
        }.padding(9).recess(11)
    }
}
