import SwiftUI

struct InterchangePanel:View {
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private var gold:Color {StudioPalette.amber}
    private func t(_ key:String)->String {s.text(key)}
    private func message(_ key:String,_ color:Color=dim)->some View {
        Text(t(key)).font(.system(size:11.8)).foregroundStyle(color).fixedSize(horizontal:false,vertical:true)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                BadgeButton(symbol:"chevron.left",title:t("standard"),extent:28){s.changeMode(.straight)}
                Text(t("adaptiveHub")).instrument(15,weight:.bold)
                Spacer()
                if s.hub != nil {
                    BadgeButton(symbol:"viewfinder",title:t("hubFrame"),extent:28){s.frameHub()}
                }
            }
            if let job=s.hub {
                dimensions(job)
                approaches(job)
                if s.hubAdding {
                    message("hubExtend",accent)
                    HStack(spacing:5) {
                        ForEach([RoadClass.street,.avenue,.freeway],id:\.self){k in
                            h.chip(k.key,s.section.kind==k){s.section = .preset(k)}
                        }
                    }
                }
                if job.site.legs.count>=3,job.main != nil {
                    layouts(job)
                    summary(job)
                }else if let problem=s.draft.problem {message(problem,StudioPalette.coral)}
                HStack(spacing:7) {
                    h.chip("hubStep",false){s.stepBackHub()}
                    h.chip("cancel",false){s.cancel()}
                }
            }else{
                TransferPortrait(transfer:.crossTurbine).frame(maxWidth:.infinity).frame(height:138)
                    .clipped().recess(12)
                Label(t("hubLocate"),systemImage:"scope").instrument(13,weight:.semibold).foregroundStyle(gold)
                message("hubInstructions")
                message("hubElevated",accent)
            }
        }
    }
    private func dimensions(_ job:InterchangeDraft)->some View {
        VStack(spacing:7) {
            HStack(spacing:6) {
                Text(t("radius")).instrument(12).foregroundStyle(dim)
                Text("\(Int(job.radius)) m").instrument(15,weight:.bold)
                Spacer()
                ForEach([-20,20],id:\.self){step in
                    Button{s.editHub{$0.radius=clamp($0.radius+Float(step),120,900)}}label:{
                        Text(step>0 ? "+20":"−20").instrument(12).frame(width:39,height:27)
                    }.buttonStyle(TouchPoint())
                }
                Button{s.editHub{$0.radius=$0.site.recommended($0.main)}}label:{
                    Text(t("hubFit")).instrument(11.5).padding(.horizontal,8).frame(height:27)
                }.buttonStyle(TouchPoint())
            }
            if job.site.fixed {
                let level=job.site.legs.first{job.main?.contains($0.id)==true}?.level ?? job.site.center.y
                h.row("hubExistingDeck",h.value(level-job.site.center.y)+" m",accent)
            }else{
                h.numeric("hubRise",Int(job.height),7...24,unit:" m"){value in s.editHub{$0.height=Float(value)}}
            }
        }.padding(9).recess(10)
    }
    private func approaches(_ job:InterchangeDraft)->some View {
        let site=job.site,choices=site.mains
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(t("hubLegs")).instrument(12,weight:.semibold)
                Text("\(site.legs.count) / 8").instrument(12).foregroundStyle(dim)
                Spacer()
                if choices.count>1 {
                    Button{s.selectMain()}label:{
                        Text(t("hubSwap")).instrument(11.5).padding(.horizontal,8).frame(height:26)
                    }.buttonStyle(TouchPoint())
                }
                if site.legs.count<8 {
                    Button{s.hubAdding.toggle()}label:{
                        Label(t(s.hubAdding ? "done":"hubAdd"),systemImage:s.hubAdding ? "checkmark":"plus")
                            .instrument(11.5).padding(.horizontal,7).frame(height:26)
                    }.buttonStyle(TouchPoint(on:s.hubAdding))
                }
            }
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:5) {
                ForEach(site.legs.indices,id:\.self){i in
                    let leg=site.legs[i]
                    let on=job.main?.contains(leg.id)==true
                    Button{s.selectMain(leg.id)}label:{
                        HStack(spacing:5) {
                            Text("\(i+1)").instrument(11.5,weight:.bold)
                                .frame(width:18,height:18).background(.black.opacity(0.14),in:Circle())
                            Text(t(leg.kind.key)).instrument(11.5)
                            Text("\(leg.lanes)").instrument(11.5)
                            Spacer(minLength:0)
                            if on {Image(systemName:"star.fill").font(.system(size:9.5))}
                            else if leg.level-site.center.y>5 {Image(systemName:"square.2.layers.3d").font(.system(size:11))}
                            else if !leg.enters || !leg.leaves {Image(systemName:leg.enters ? "arrow.down":"arrow.up").font(.system(size:10))}
                        }.lineLimit(1).padding(.horizontal,7).frame(height:29)
                    }.buttonStyle(TouchPoint(on:on,hue:gold)).help(t(on ? "hubPrimary":"hubLegSelect"))
                }
            }
        }
    }
    private func layouts(_ job:InterchangeDraft)->some View {
        let choices:[CrossDesign]=[.crossTurbine,.crossFly,.crossLeaf,.crossDiamond,.crossOuter,.crossStraight]
        return VStack(alignment:.leading,spacing:6) {
            HStack{
                Text(t("crossStyle")).instrument(12,weight:.semibold)
                Spacer()
                Label(t("hubPrimary"),systemImage:"star.fill").foregroundStyle(gold)
                Label(t("hubRamps"),systemImage:"arrow.triangle.branch").foregroundStyle(accent)
            }.instrument(11)
            Button{s.editHub{$0.design = .crossSurvey}}label:{
                Label(t("crossSurvey"),systemImage:"sparkles").instrument(11.5)
                    .frame(maxWidth:.infinity,minHeight:27)
            }.buttonStyle(TouchPoint(on:job.design == .crossSurvey)).help(t("crossSurveyHint"))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:3),spacing:5) {
                ForEach(choices,id:\.self){kind in
                    Button{s.editHub{$0.design=kind}}label:{
                        Text(t(kind.rawValue)).instrument(11.5).lineLimit(1).minimumScaleFactor(0.81)
                            .frame(maxWidth:.infinity,minHeight:30)
                    }.buttonStyle(TouchPoint(on:job.design==kind)).help(t(kind.rawValue+"Hint"))
                }
            }
        }
    }
    @ViewBuilder private func summary(_ job:InterchangeDraft)->some View {
        let preview=s.draft.preview
        let ramps=preview?.candidate.roads.filter(job.shows) ?? []
        VStack(alignment:.leading,spacing:5) {
            if s.draft.awaitingPreview {
                HStack {ProgressView().controlSize(.small);Text(t("hubComputing")).instrument(12)}
            }else if let key=s.draft.problem {
                message(key,StudioPalette.coral)
            }else if let preview {
                let solver=HubRamps(job.surveys(preview.candidate),radius:job.radius,limits:job.site.limits)
                let type=CrossDesign.layout(ramps)
                let total=solver.desired(type == .crossDiamond ? type:job.design)
                HStack {
                    Text(t(ramps.first?.connector?.singlePoint==true ? "singleDiamond":type.rawValue)).foregroundStyle(accent)
                    Spacer()
                    Text(t("hubRamps")+"  \(ramps.count) / \(total)")
                }.instrument(12,weight:.semibold)
                HStack {
                    Text(t("cadPeak")+"  "+h.value(preview.survey.grade)+"%")
                    Spacer()
                    Text(t("cadBridge")+"  "+h.value(preview.survey.clearance)+" m")
                }.instrument(11.5).foregroundStyle(dim)
                if let access=preview.hubAccess {
                    let goals=job.collectorPairs.count
                    HStack(spacing:6) {
                        if goals>0 {
                            Text(t("hubArcCount")+"  \(access.streetCount) / \(goals)")
                                .foregroundStyle(access.streetCount<goals ? gold:dim)
                            Spacer()
                        }
                        if access.possible>0 {
                            Text(t("hubReachable")+"  \(access.open) / \(access.possible)")
                                .foregroundStyle(access.open==access.possible ? accent:gold)
                                .help(t("hubRouteTest"))
                        }
                    }.instrument(11.5,weight:.medium)
                    if job.design != .crossStraight && !access.unavailable.isEmpty {
                        let missing=access.unavailable.prefix(4).joined(separator:"  ")+(access.unavailable.count>4 ? "  …":"")
                        Text(t("hubMissing")+"  "+missing).instrument(11.5)
                            .foregroundStyle(gold).help(access.unavailable.joined(separator:"  "))
                    }
                }
                if ramps.count<total {message("crossFewer",gold)}
                else if job.design == .crossStraight {message("hubThrough",gold)}
            }
        }.padding(9).frame(maxWidth:.infinity,alignment:.leading).recess(10)
        Button{s.confirmHub()}label:{
            HStack {
                Text(t("stackApply"))
                if let preview,!s.draft.awaitingPreview {Text(h.money(preview.price)).monospacedDigit()}
            }.instrument(13,weight:.bold).frame(maxWidth:.infinity,minHeight:36)
        }.buttonStyle(TouchPoint(on:s.hubReady,hue:gold)).disabled(!s.hubReady).opacity(s.hubReady ? 1:0.58)
    }
}
