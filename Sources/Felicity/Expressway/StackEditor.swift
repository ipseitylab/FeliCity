import Foundation
import SwiftUI
import simd
import FelicityContracts

struct StackChange:Equatable,Sendable {
    var host:Int
    var ramp:Int?
    var low:Float=0,high:Float=0
    var height:Float=11
    var lanes=6
    var mode:StackMode = .interchange
    var separation:Separation?
    var transfer:CrossDesign = .crossSurvey
    func shows(_ road:Road)->Bool {
        guard let r=road.connector else{return false}
        if let ramp {return ramp==road.id}
        if let span=separation {
            return r.lower==span.bottom && r.upper==span.top && r.bend != nil
        }
        return r.touches(host)
    }
    func apply(to plan:inout Plan,_ land:Land,_ net:Network,protecting:Town?=nil)throws {
        if let separation {
            try plan.changeCrossing(separation,design:transfer,land:land,protecting:protecting)
        }else if let ramp {
            try plan.moveRamp(ramp,low:low,high:high,land:land,net:net)
        }else{
            var s=BoulevardKit.cadViaduct.section
            s.elevation=height;s.stacking=mode;s.lanes=lanes
            s.laneControl=nil
            for k in 0..<lanes {s.configure(k,LaneControl(limit:80))}
            try plan.elevate(host,style:s,land:land,net:net)
        }
    }
}
extension Studio {
    func dismissRamp() {
        director.stack=nil;director.pickRampHost=nil
        discardPreview();draft=Draft(cursor:draft.cursor);draftID &+= 1
    }
    func rampEnd(_ tie:RampTie)->V2 {
        guard let r=city.plan.roads.first(where:{$0.id==tie.branch}) else{return .zero}
        return (tie.outbound ? r.path[0]:r.path.last!).plane
    }
    func selectDeck(_ id:Int) {
        guard let r=city.plan.roads.first(where:{$0.id==id}),r.section.count>0 else{return}
        if director.stack != nil {dismissRamp()}
        endOpening()
        let lane=r.section.driveSide(1).last ?? 0
        roadID=id;director.center=nil;director.page = .segmentPolicy
        director.source=LaneEnd(road:id,lane:lane,along:-r.section.sign(lane))
        director.cursor=r.path[r.path.count/2].plane
    }
    func beginRamp(_ id:Int?) {
        guard let road=selectedRoad else{return}
        endOpening()
        var change=StackChange(host:road.id)
        if let id {
            guard let r=city.plan.roads.first(where:{$0.id==id})?.connector else{return}
            change.ramp=id;change.low=r.lowAt;change.high=r.highAt
        }
        director.stack=change;director.pickRampHost=nil
        queuePreview([],Draft(cursor:director.cursor))
    }
    func beginTransfer(_ span:Separation,_ design:CrossDesign) {
        guard let road=selectedRoad,!busy else{return}
        endOpening()
        director.stack=StackChange(host:road.id,separation:span,transfer:design)
        director.pickRampHost=nil
        director.cursor=span.center.plane
        queuePreview([],Draft(cursor:span.center.plane))
    }
    func alterRamp(_ update:(inout StackChange)->Void) {
        guard var value=director.stack,!busy else{return}
        update(&value)
        director.stack=value
        queuePreview([],Draft(cursor:draft.cursor))
    }
    func moveTie(_ id:Int,_ m:Float) {
        guard let branch=director.stack?.ramp,let link=city.plan.roads.first(where:{$0.id==branch})?.connector,
              link.touches(id) else{return}
        let tie=RampTie(link:link,branch:branch,host:id)
        let snapped=tie.snap(m,roads:city.plan.roads)
        alterRamp {if tie.lower {$0.low=snapped}else{$0.high=snapped}}
    }
    func pickRampStation(_ point:V2)->Bool {
        guard let change=director.stack,let id=director.pickRampHost,let ramp=change.ramp,
              let link=city.plan.roads.first(where:{$0.id==ramp})?.connector,link.touches(id),
              let road=city.plan.roads.first(where:{$0.id==id}) else{return false}
        let axis=Chainage(built.net.fitted(road))
        let s=axis.closest(point)
        guard distance(axis.point(s).plane,point)<road.section.half+19 else{toast("rampPick");return true}
        director.pickRampHost=nil
        moveTie(id,s)
        return true
    }
    func confirmRamp() {
        guard !draft.awaitingPreview,draft.problem==nil,director.stack != nil,
              draft.preview != nil,shownRoad==intent([]) else{toast("rampReview");return}
        commitLarge([])
    }
}
struct StackOptions:View {
    @ObservedObject var s:Studio
    var body:some View {
        let current=s.section.stacking ?? .interchange
        VStack(alignment:.leading,spacing:7) {
            Label(s.text("deckOverlap"),systemImage:"square.3.layers.3d").instrument(12)
            HStack(spacing:5) {
                ForEach(StackMode.allCases,id:\.self){mode in
                    let symbol=mode == .interchange ? "arrow.triangle.branch":mode == .viaduct ? "rectangle.split.3x1":"square.stack.3d.down.right"
                    Button{s.section.stacking=mode}label:{
                        VStack(spacing:4){
                            Image(systemName:symbol).font(.system(size:14))
                            Text(s.text("shortStack"+mode.rawValue)).instrument(11)
                        }.frame(maxWidth:.infinity,minHeight:43)
                    }.buttonStyle(TouchPoint(on:current==mode,hue:StudioPalette.amber)).help(s.text("stack"+mode.rawValue))
                }
            }
            if current == .interchange {
                TransferChooser(s:s,design:Binding(get:{s.section.crossDesign ?? .crossSurvey},set:{v in
                    s.section.crossDesign=v
                    s.section.stacking = .interchange
                }))
            }
            Text(s.text("stackHelp"+current.rawValue)).font(.system(size:11.4)).foregroundStyle(dim)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
}
struct StackControls:View {
    @ObservedObject var s:Studio
    let road:Road
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private func byID(_ id:Int)->Road? {s.city.plan.roads.first{$0.id==id}}
    private var siblings:[Road] {
        s.city.plan.roads.filter{r in
            guard let link=r.connector else{return false}
            if let x=road.connector {return x.lower==link.lower && x.upper==link.upper}
            return link.touches(road.id)
        }
    }
    private var spans:[Separation] {
        let origin=s.director.cursor ?? road.path[road.path.count/2].plane
        let candidates=s.built.net.crossings.filter{span in
            guard span.top==road.id || span.bottom==road.id || (span.top==road.connector?.upper && span.bottom==road.connector?.lower),
                  let low=byID(span.bottom),low.deckCandidate,let high=byID(span.top),high.deckCandidate else{return false}
            return true
        }
        return candidates.sorted{distance_squared(origin,$0.center.plane)<distance_squared(origin,$1.center.plane)}
    }
    private func nearby(_ roads:[Road],at span:Separation?)->[Road] {
        guard let span,let low=byID(span.bottom) else{return roads}
        let axis=Chainage(low.path)
        let station=axis.closest(span.center.plane)
        return roads.filter{r in
            guard let link=r.connector,let bend=link.bend else{return false}
            return link.lower==span.bottom && link.upper==span.top && abs(bend.ground-station)<35
        }
    }
    private func transferButton(_ x:Separation,_ candidates:[Separation],_ links:[Road])->some View {
        let policy=byID(x.top)?.transferOverride(x) ?? CrossDesign.layout(links)
        return VStack(alignment:.leading,spacing:6) {
            if candidates.count>1 {
                ChoiceField(s,t("crossView"),selection:Binding(get:{0},set:{i in
                    guard candidates.indices.contains(i) else{return}
                    let center=candidates[i].center
                    s.director.cursor=center.plane
                    var target=s.viewRig.camera
                    target.focus=center
                    if target.mode != .orbit {target.pitch=0.77;target.range=292}
                    s.focusMap(target)
                }),choices:Array(candidates.indices)){i in
                    let item=candidates[i],p=item.center
                    return GameOption("#\(item.bottom) × #\(item.top)","scope","\(Int(p.x)) m · \(Int(p.z)) m")
                }
            }
            Button{
                s.presentOptions(t("crossStyle"),hint:t("crossHelp"),Binding(get:{policy},set:{s.beginTransfer(x,$0)}),
                                 CrossDesign.allCases,s.transferCard)
            }label:{
                HStack(spacing:9){
                    s.transferCard(policy).portrait(compact:true,selected:false).frame(width:66,height:45)
                    VStack(alignment:.leading,spacing:3){
                        Text(t(links.isEmpty ? "crossNew":"crossEdit")).instrument(12)
                        Text(t(policy.rawValue)+" · "+h.value(x.clearance,1)+" m").instrument(11).foregroundStyle(dim)
                    }
                    Spacer()
                    Image(systemName:"chevron.right").font(.system(size:10))
                }.padding(6)
            }.buttonStyle(TouchPoint(on:false,hue:accent))
        }
    }
    private func station(_ change:StackChange,_ link:StackRamp,_ low:Bool)->some View {
        let id=low ? link.lower:link.upper
        let ruler=Chainage(byID(id)?.path ?? [])
        let at=low ? change.low:change.high
        return VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(t(low ? "rampStreet":"rampUpper")).instrument(12).foregroundStyle(dim)
                Spacer()
                Text(h.value(at,1)+" m").instrument(12)
                BadgeButton(symbol:"scope",title:t("rampPick"),extent:26){
                    s.director.pickRampHost=s.director.pickRampHost==id ? nil:id
                }
            }
            if ruler.length>28 {
                StepSlider(value:Binding(get:{at},set:{v in
                    s.moveTie(id,v)
                }),bounds:12...(ruler.length-12),step:0.5)
            }
            if s.director.pickRampHost==id {Text(t("rampPick")).instrument(11).foregroundStyle(accent)}
        }
    }
    @ViewBuilder private func parameters(_ value:StackChange) ->some View {
        if value.separation != nil {
            TransferChooser(s:s,design:Binding(get:{value.transfer},set:{v in s.alterRamp{$0.transfer=v}}))
        }else if let id=value.ramp,let link=byID(id)?.connector {
            if link.singlePoint {
                Label(t("diamondShared"),systemImage:"trafficlight").instrument(11.5).foregroundStyle(dim)
            }else{
                station(value,link,true)
                if link.diamond {Text(t("diamondTogether")).instrument(11.5).foregroundStyle(dim)}
            }
            station(value,link,false)
        }else{
            h.numeric("deckHeight",Int(value.height),8...30,unit:" m"){v in s.alterRamp{$0.height=Float(v)}}
            Picker(t("lanes"),selection:Binding(get:{value.lanes},set:{v in s.alterRamp{$0.lanes=v}})){
                ForEach([4,6,8],id:\.self){i in Text("\(i)").tag(i)}
            }.pickerStyle(.segmented)
            Picker(t("deckOverlap"),selection:Binding(get:{value.mode},set:{v in s.alterRamp{$0.mode=v}})){
                ForEach([StackMode.interchange,.viaduct],id:\.self){m in Text(t("stack"+m.rawValue)).tag(m)}
            }.pickerStyle(.segmented)
        }
        if s.draft.awaitingPreview {
            ProgressView().controlSize(.small)
        }else if let key=s.draft.problem {
            Text(t(key)).instrument(11.5).foregroundStyle(StudioPalette.coral).fixedSize(horizontal:false,vertical:true)
        }else if let preview=s.draft.preview {
            let ramps=preview.candidate.roads.filter{value.shows($0)}
            let grade=ramps.map{Survey($0.path).grade}.max() ?? 0
            HStack {
                Label("\(ramps.count)",systemImage:"arrow.triangle.branch")
                Spacer()
                Text(h.value(grade,1)+" %")
                Spacer()
                Text(h.money(preview.price)).foregroundStyle(accent)
            }.instrument(12)
            if let span=value.separation {
                HStack(spacing:5) {
                    Label(h.value(span.clearance,1)+" m",systemImage:"arrow.up.and.down")
                    Spacer()
                    Label(String(ramps.filter{$0.connector?.climbing==true}.count),systemImage:"arrow.up.forward")
                    Label(String(ramps.filter{$0.connector?.climbing==false}.count),systemImage:"arrow.down.forward")
                }.instrument(11).foregroundStyle(dim)
                if value.transfer == .crossStraight {
                    Text(t("crossRemoval")).font(.caption).foregroundStyle(StudioPalette.amber)
                }else if let a=byID(span.bottom),let b=byID(span.top),let site=CrossSurvey(a,b,near:span.center.plane),
                         ramps.count<site.movements.filter({(value.transfer != .crossOuter && value.transfer != .crossDiamond) || $0.right}).count {
                    Text(t("crossFewer")).font(.caption).foregroundStyle(StudioPalette.amber)
                }
            }else if ramps.isEmpty && value.mode == .interchange {
                Text(t("stackNoReach")).instrument(11.5).foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
            }
        }
        HStack {
            h.chip("cancel",false){s.dismissRamp()}
            h.chip("stackApply",true){s.confirmRamp()}.disabled(s.draft.awaitingPreview || s.draft.problem != nil || s.draft.preview==nil || s.busy)
        }
    }
    var body:some View {
        let neighborhood=spans
        let selected=neighborhood.first
        let links=nearby(siblings,at:selected)
        let pair=road.connector ?? links.first?.connector
        let upper=selected?.top ?? pair?.upper ?? road.reservation?.decks.first
        let lower=selected?.bottom ?? pair?.lower ?? s.city.plan.roads.first{$0.reservation?.decks.contains(road.id)==true}?.id
        if upper != nil || lower != nil || !links.isEmpty ||
            (!road.ring && road.section.kind != .slip && !road.hasTunnel && abs(road.section.elevation)<2 && Chainage(road.path).length>=44) {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Label(t(selected==nil ? "stackTitle":"crossTitle"),systemImage:"road.lanes.curved.right").instrument(12,weight:.semibold)
                    Spacer()
                    if upper != nil || lower != nil {
                        Button{ s.selectDeck(lower ?? road.id) }label:{Text(t("rampStreet")).instrument(11).padding(5)}
                            .buttonStyle(TouchPoint(on:road.id==(lower ?? road.id),hue:accent))
                        Button{ s.selectDeck(upper ?? road.id) }label:{Text(t("rampUpper")).instrument(11).padding(5)}
                            .buttonStyle(TouchPoint(on:road.id==(upper ?? road.id),hue:accent))
                    }
                }
                if let selected,s.director.stack==nil {
                    transferButton(selected,neighborhood,links)
                }
                if !links.isEmpty && s.director.stack?.separation==nil {
                    Text(t("crossSelect")).instrument(11).foregroundStyle(dim)
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:5) {
                        ForEach(links,id:\.id){r in
                            if let link=r.connector {
                                Button{s.beginRamp(r.id)}label:{
                                    HStack(spacing:4) {
                                        Image(systemName:link.climbing ? "arrow.up.forward":"arrow.down.forward")
                                        Text(t(link.bend?.form.rawValue ?? (link.climbing ? "rampUp":"rampDown")))
                                        Spacer()
                                        Text(h.value(link.lowAt,0)+" m")
                                    }.instrument(11.3).padding(.horizontal,7).frame(height:28)
                                }.buttonStyle(TouchPoint(on:s.director.stack?.ramp==r.id,hue:accent))
                            }
                        }
                    }
                }
                if let edit=s.director.stack {parameters(edit)}
                else if upper==nil && lower==nil {
                    h.chip("raiseDeck",false){s.beginRamp(nil)}
                }else if links.isEmpty && selected==nil {
                    Text(t("stackNoReach")).instrument(11.5).foregroundStyle(dim)
                }
            }.padding(9).recess(11)
        }
    }
}
