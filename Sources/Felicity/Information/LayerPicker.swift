import SwiftUI
import simd

extension Studio {
    /// Explicit choices stay pinned when the player changes building
    /// category. A contextual preview ends when the asset tool closes.
    var activeLayer:ServiceLayer {
        if information != .normal {return information}
        if !hiddenSuggestion && sitingIndustry {return .windField}
        guard !hiddenSuggestion,tool == .city,action == .site,panel,movingSite==nil else{return .normal}
        if use.daySchool {return .forSchool(use)}
        switch use {
        case .fire,.fireBase:return .fire
        case .police,.policeHQ:return .police
        case .telecom:return transmitter == .voiceGSM ? .calls:.internet
        default:return .normal
        }
    }
    func dismissInformation() {
        showInformation=false;hiddenSuggestion=true;information = .normal;mapPin=nil;sampleMap=false
    }
    func pickInformation(_ layer:ServiceLayer){
        if layer == .normal {dismissInformation();return}
        if !(layer.economic && information.economic || layer.survey && information.survey) {mapPin=nil}
        if layer.chain,mapPin==nil,let i=siteIndex {mapPin=city.town.lots[i].center}
        sampleMap=layer.economic || layer.chain
        if sampleMap {discardPreview();draft=Draft();draftID &+= 1}
        information=layer;showInformation=true
    }
    func findShortfall() {
        let layer=activeLayer
        if layer.economic {locateEconomicSite();return}
        if layer == .bikeHire {
            if let b=city.town.cycling?.bays.max(by:{$0.deficit<$1.deficit}),b.deficit>0 {jumpTo(b.center,range:43)}
            else {toast("bikeNoShortage")}
            return
        }
        if layer == .congestion {
            if let jam=city.traffic.running.filter({$0.kind<=2 && $0.onSite==nil && $0.driver?.dwell==0})
                .max(by:{$0.wait<$1.wait}),jam.wait>1 {
                jumpTo(jam.position.plane,range:183)
            }else{toast("freeFlowNow")}
            return
        }
        let values=city.town.services?.values ?? []
        var worst:V2?,severity:Float=0
        for (i,l) in city.town.lots.enumerated() where l.inService && l.residents>0 {
            if layer == .attainment && (l.settlement?.schooling?.adults ?? 0)==0 {continue}
            if let stage=layer.stage,(l.settlement?.schooling?.eligible[stage.rawValue] ?? 0)==0 {continue}
            let score=layer.quality(l,values.indices.contains(i) ? values[i]:Catchment())
            guard score<0.68 else{continue}
            let affected=layer.stage.map{Int(l.settlement?.schooling?.eligible[$0.rawValue] ?? 0)} ?? l.residents
            let need=(1-score)*sqrt(Float(affected))
            if need>severity {severity=need;worst=l.center}
        }
        if let worst {jumpTo(worst,range:450)}else{toast("servedAcrossCity")}
    }
}
struct LayerPicker:View {
    @ObservedObject var s:Studio
    @State private var group=0
    private var selected:ServiceLayer {s.activeLayer}
    private var town:Town {s.city.town}
    private func t(_ key:String)->String{s.text(key)}
    private var metric:String{
        if let stage=selected.stage,let stats=town.schoolReport {
            let i=stage.rawValue
            guard stats.eligible[i]>0 else{return "—"}
            return HUD(s:s).percent(Float(stats.admitted[i])/Float(stats.eligible[i]))
        }
        if selected == .attainment,let stats=town.schoolReport,stats.adults>0 {
            return HUD(s:s).percent(Float(stats.attained)/Float(stats.adults))
        }
        let meter=town.reports
        switch selected {
        case .bikeHire:
            let v=town.cycleReport?.total
            return "\(v?.available ?? 0) / \(v?.slots ?? 0)"
        case .internet,.calls:
            guard let r=meter?.connectivity,r.devices>0 else{return "—"}
            return HUD(s:s).percent(selected == .calls ? r.callFraction:r.dataFraction)
        case .smartDevices:
            guard let m=meter?.connectivity?.equipment,m.installed>0 else{return "—"}
            return HUD(s:s).percent(Float(m.online)/Float(m.installed))
        case .congestion:
            return "\(s.city.traffic.queues?.over30 ?? 0)  ·  > 30 s"
        case .police,.fire:
            let active=selected == .fire ? meter?.fireProtected:meter?.policeProtected
            guard let active,town.population>0 else{return "—"}
            return HUD(s:s).percent(min(1,Float(active)/Float(town.population)))
        default:return ""
        }
    }
    private func selector(_ layer:ServiceLayer)->some View {
        let chosen=layer==selected || layer == .primary && selected.stage != nil
        return Button{s.pickInformation(layer)}label:{
            VStack(spacing:5) {
                Image(systemName:layer.icon).font(.system(size:15,weight:.semibold)).frame(height:17)
                Text(t(layer.title)).instrument(11.2,weight:.medium)
                    .lineLimit(1).minimumScaleFactor(0.76)
            }.frame(width:59,height:43)
        }.buttonStyle(TouchPoint(on:chosen,hue:accent)).help(t(layer.title))
            .accessibilityLabel(t(layer.title)).accessibilityAddTraits(chosen ? .isSelected:[])
    }
    private func bin(_ id:String,_ hue:Color,_ shape:String)->some View{
        HStack(spacing:4){
            Image(systemName:shape).font(.system(size:9,weight:.bold)).foregroundStyle(hue)
            Text(t(id)).instrument(11.4,weight:.medium).lineLimit(1).minimumScaleFactor(0.78)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:s.showInformation ? 9:5) {
            if selected != .normal {
                HStack(spacing:5) {
                    Label(t(selected.title),systemImage:selected.icon).instrument(12.5,weight:.bold)
                    Spacer(minLength:1)
                    Text(metric).instrument(12.2,weight:.semibold).foregroundStyle(accent)
                    if !selected.survey {BadgeButton(symbol:"scope",title:t(selected == .parcelPrice ? "mostValuable":selected == .geology ? "locateResource":"inspectShortfall"),extent:24){s.findShortfall()}}
                    BadgeButton(symbol:"xmark",title:t("normalDistrict"),extent:24){s.dismissInformation()}
                }
                if !selected.survey && (!selected.economic || selected == .cleanliness || selected == .provision) {
                    HStack {
                        let traffic=selected == .congestion
                        let adults=selected == .attainment
                        let grade=selected.economic
                        bin(grade ? "lensGood":traffic ? "flowClear":selected == .bikeHire ? "bikePlenty":adults ? "qualificationHigh":"strongCoverage",swatch(0x46e990),"circle.fill")
                        Spacer()
                        bin(grade ? "lensMid":traffic ? "flowSlow":selected == .bikeHire ? "bikeAttention":adults ? "qualificationMid":"partialCoverage",swatch(0xffcc32),"triangle.fill")
                        Spacer()
                        bin(grade ? "lensPoor":traffic ? "flowBlocked":selected == .bikeHire ? "bikeEmpty":adults ? "qualificationLow":"poorCoverage",swatch(0xff5757),"diamond.fill")
                    }
                }
                if selected == .bikeHire {
                    BikeShortcut(s:s)
                }
                if selected.stage != nil || selected == .attainment {
                    SchoolKey(s:s,layer:selected)
                }
                if selected.economic {ParcelKey(s:s)}
                if selected.survey {SurveyKey(s:s,layer:selected)}
                if let net=town.reports?.connectivity,selected.radio {
                    if let live=net.mobile {
                        HUD(s:s).mobileRows(live,net.sampledSecond)
                    }
                    if net.saturated>0,let site=town.busyStation {
                        HUD(s:s).stationLink(site,"cellTrouble")
                    }
                    HStack {
                        Text(t("cellsAtLimit"));Spacer()
                        Text("\(net.saturated) / \(net.stations)").monospacedDigit().foregroundStyle(net.saturated>0 ? StudioPalette.amber:accent)
                    }.instrument(11.5).foregroundStyle(dim)
                }
            }
            if s.showInformation && selected != .normal {Divider()}
            if s.showInformation {
                HStack(spacing:5) {
                    ForEach(ServiceLayer.groups.indices,id:\.self){i in
                        let section=ServiceLayer.groups[i]
                        Button{group=i}label:{
                            Image(systemName:section.1).frame(maxWidth:.infinity,minHeight:27)
                        }.buttonStyle(TouchPoint(on:group==i,hue:accent)).help(t(section.0)).accessibilityLabel(t(section.0))
                    }
                }
                Text(t(ServiceLayer.groups[group].0)).instrument(11.5,weight:.semibold).foregroundStyle(dim)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:4),spacing:5) {
                    ForEach(ServiceLayer.groups[group].2,id:\.self){selector($0)}
                }
            }
            if selected == .normal {
                Text(t("layerIntro")).font(.system(size:11.2,weight:.semibold,design:.rounded))
                    .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(width:256).padding(.horizontal,10).padding(.vertical,s.showInformation ? 10:8)
        .cockpit(15,color:accent)
        .onAppear {selectPage(selected)}
        .onChange(of:selected){_,mode in selectPage(mode)}
    }
    private func selectPage(_ mode:ServiceLayer){
        guard mode != .normal,!ServiceLayer.groups[group].2.contains(mode) else{return}
        group=ServiceLayer.groups.firstIndex{$0.2.contains(mode)} ?? 0
    }
}
