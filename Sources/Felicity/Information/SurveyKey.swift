import SwiftUI
import simd

struct WindGuide {
    let origin,axis:V2
    let reach,width:Float
    init?(_ point:V2,weather:Environment,source:Float,scale:Float) {
        guard length(weather.wind)>0.001,weather.velocity>0.05,source>0.001 else{return nil}
        origin=point;axis=normalize(weather.wind)
        // A planning guide only. Transport itself is solved on the hourly
        // ecology grid and carries old pollution through changes of wind.
        reach=FieldDomain.pitch*(1.4+min(5,weather.velocity*0.14+sqrt(source)*1.5))
        width=max(9,scale*0.5)
    }
    func edge(_ t:Float,_ side:Float)->V2 {
        origin+axis*(reach*t)+perp(axis)*(width+t*reach*0.32)*side
    }
    func affected(_ l:Lot)->Bool {
        guard l.housing>0 || l.kind.daySchool || l.kind == .kindergarten || l.kind == .hospital || l.kind == .clinic else{return false}
        let dist=l.center-origin,run=dot(dist,axis)
        return run>0 && run<=reach && abs(dot(dist,perp(axis)))<width+run*0.32+min(l.footprint.x,l.footprint.y)*0.5
    }
}

extension Studio {
    var sitingIndustry:Bool {
        tool == .city && panel && ((action == .site && [.works,.power,.wind,.garbage,.port].contains(use)) ||
                                  (action == .zoneUpgrade && use.primary == .industrial))
    }
    var windGuide:WindGuide? {
        guard activeLayer.wind,sitingIndustry,use != .wind else{return nil}
        let site=showBuilding ? draft.building?.lot:nil
        guard let p=site?.center ?? draft.cursor else{return nil}
        let location=site?.district ?? city.town.jurisdiction(p,fallback:district)
        let factor=EnvironmentalPolicy(city.town).factors(location).x
        let impact=site.map{$0.kind == .garbage ? 0.25:$0.rawProcessImpact.x*$0.process.intensity.x}
        let plan=planning.production
        let potential=(plan.stage?.footprintFactors.x ?? planning.focus?.pollution ?? 1)*(plan.equipment?.intensity.x ?? 1)
        return WindGuide(p,weather:city.town.environment,source:(impact ?? potential)*factor,scale:site?.footprint.x ?? 20)
    }
    var inspectionPoint:V2 {mapPin ?? (sitingIndustry ? draft.building?.lot.center ?? draft.cursor:nil) ?? viewRig.camera.focus.plane}
    func inspectChain(_ lot:Lot,_ mode:ServiceLayer) {
        pickInformation(mode);mapPin=lot.center
    }
    func pollutionPolicy(){
        let at=inspectionPoint
        let zone=city.town.jurisdiction(at,fallback:district)
        chooseCivic(.paintDistrict);lawTab=8;cityWide=zone==0
        sampleMap=false
        if city.town.districts.indices.contains(zone) {district=zone}
        paintDistrict=false;showDistrict=false
    }
}

struct SurveyKey:View {
    @ObservedObject var s:Studio
    let layer:ServiceLayer
    private var h:HUD {HUD(s:s)}
    private var town:Town {s.city.town}
    private func t(_ key:String)->String{s.text(key)}
    private var wind:String {
        let air=town.environment
        let headings=t("windAbbr").split(separator:" ")
        if air.velocity<0.05 || length(air.wind)<0.001 {return t("weatherStill")}
        let i=(Int(round(atan2(air.wind.x,-air.wind.y)*4/Float.pi))+8)%8
        let name=headings.indices.contains(i) ? String(headings[i]):""
        return "→ "+name+"   "+h.value(air.velocity,1)+" m/s"
    }
    @ViewBuilder private func key(_ strength:Bool,_ hazard:Bool)->some View {
        let palette=strength ? [0x548cef,0x28dacd,0xffcf51]:[0x48dc92,0xffc745,0xff655e]
        let titles=strength ? ["lowIndex","midIndex","highIndex"]:hazard ? ["pollutionLow","midIndex","pollutionHigh"]:["lensGood","lensMid","lensPoor"]
        HStack{
            ForEach(0..<3,id:\.self){i in
                if i>0 {Spacer()}
                HStack(spacing:4){
                    Circle().fill(swatch(palette[i])).frame(width:8,height:8)
                    Text(t(titles[i]))
                }
            }
        }
    }
    @ViewBuilder private func selectedChain(_ lot:Lot)->some View {
        let links=ChainLinks(lot,in:town,inbound:layer == .supplier)
        let parts=lot.ingredientsToBuy.map{t($0.rawValue)}.joined(separator:" + ")
        Text("#\(lot.id)  "+(parts.isEmpty || lot.storefront && !lot.makesOnSite ? "":parts+" → ")+t(lot.product.rawValue))
            .foregroundStyle(.white).fixedSize(horizontal:false,vertical:true)
        if let option=lot.supportService {h.row("supportInput",t(option.rawValue))}
        h.row("pairedFirms",String(links.peers.count),StudioPalette.amber)
        h.row("movingOrders",String(links.shipments.count),accent)
        if links.external>0 {h.row("outsideOrders",String(links.external))}
        if !links.missing.isEmpty {
            Text(t("chainAbsent")+"  "+links.missing.map{t($0.rawValue)}.joined(separator:" · ")).foregroundStyle(StudioPalette.coral)
        }
        HStack {
            h.chip("supplierMap",layer == .supplier){s.inspectChain(lot,.supplier)}
            h.chip("customerMap",layer == .customer){s.inspectChain(lot,.customer)}
        }
    }
    @ViewBuilder private func reading(_ p:V2)->some View {
        let cell=town.environment.local(p)
        switch layer {
        case .airQuality,.windField:
            h.row("windFieldMap",wind,accent)
            h.row("airPollutants",h.value(cell.pollution.x,3))
            if let preview=s.windGuide {
                let affected=town.lots.lazy.filter{preview.affected($0)}.count
                h.row("industryWind",String(affected),affected>0 ? StudioPalette.coral:accent)
            }
            Text(t("windTip")).fixedSize(horizontal:false,vertical:true)
        case .noiseLevel:h.row("soundPressure",h.value(cell.soundLevel,1)+" dB")
        case .soilQuality:h.row("groundPollution",h.value(cell.pollution.y,3))
        case .waterFlow,.waterQuality:
            let v=s.city.land.fluid(p)
            h.row("waterQualityMap",v.x>0.025 ? h.value(v.w/v.x,3):t("fieldMissing"))
            h.row("waterFlowMap",v.x>0.025 ? h.value(length(V2(v.y,v.z))/v.x,2)+" m/s":t("fieldMissing"))
            Text(t("flowTip")).fixedSize(horizontal:false,vertical:true)
        case .groundwater:
            h.row("groundTaint",h.value(cell.pollution.z,3))
            h.row("groundwaterMap",layer.fieldValue(p,city:s.city).map{h.percent($0)} ?? "—")
        case .relief:h.row("reliefMap",h.value(s.city.land.h(p),1)+" m")
        case .smartDevices:
            if let i=town.lot(at:p,range:10),let net=town.lots[i].delivery?.network,let m=net.equipment {
                Text("#\(town.lots[i].id)  "+t(town.lots[i].kind.rawValue)).foregroundStyle(.white)
                h.equipmentRows(m)
                if let site=net.gatewaySite {h.stationLink(site,"smartGateway")}
            }else if let m=town.reports?.connectivity?.equipment {
                h.equipmentRows(m)
            }
            Text(t("smartHint")).fixedSize(horizontal:false,vertical:true)
        case .freight:h.row("movingOrders",String(town.exchange.incoming.count))
        case .outside:h.row("outsideMap",String(town.gateways?.filter{$0.enabled}.count ?? 0))
        case .trafficLoad:
            let graph=s.built.streets
            if let run=graph.routing.address(graph.closest(p,limit:36)),
               s.city.roadFlow.count==graph.lanes.runs.count,s.city.roadFlow.indices.contains(run) {
                let counts=s.city.roadFlow[run].counts
                h.row("trafficVolumeHour",String(counts.x),accent)
                h.row("trafficCarryQueue",String(counts.y))
            }else{h.row("trafficLoadMap",t("fieldMissing"))}
            Text(t("trafficVolumeHint")).fixedSize(horizontal:false,vertical:true)
        case .transit:
            let stops=PassengerAccess.displayed(town,s.built.streets)
            h.row("boardingLines",String(Set(stops.map(\.line)).count))
            if let i=town.lot(at:p,range:10),let component=s.built.streets.component[town.lots[i].road] {
                let score=stops.lazy.filter{$0.component==component}.map{$0.score(at:town.lots[i].center)}.max() ?? 0
                h.row("coveragePoint",h.percent(score))
            }
            Text(t("boardingHint")).fixedSize(horizontal:false,vertical:true)
        default:
            if let i=town.lot(at:p,range:10) {
                let site=town.lots[i]
                let cover=town.services.flatMap{$0.values.indices.contains(i) ? $0.values[i]:nil} ?? Catchment()
                if layer == .profit {h.row("profitMap",h.money(Int64(site.enterprise?.hourlyProfit ?? 0)))}
                else if layer == .levels {h.row("levelsMap",String(site.license?.grade ?? site.level))}
                else if layer == .population {h.row("residents",String(site.residents))}
                else if layer == .vacancies {h.row("vacanciesMap",String(max(0,site.availableJobs-site.workers)))}
                else if let v=layer.value(site,cover) {h.row("coveragePoint",h.percent(clamp(v,0,1)))}
            }
            Text(t("gradingTip")).fixedSize(horizontal:false,vertical:true)
        }
    }
    var body:some View {
        let p=s.inspectionPoint
        VStack(alignment:.leading,spacing:7) {
            HStack {
                h.chip(s.samplingMap ? "sampleActive":"pickSample",s.samplingMap){s.sampleMap.toggle()}
                Spacer()
                if s.mapPin != nil {BadgeButton(symbol:"arrow.uturn.backward",title:t("releaseSample"),extent:23){s.mapPin=nil}}
            }
            if layer.chain {
                if let i=town.lot(at:p,range:16),town.lots[i].trading {selectedChain(town.lots[i])}
                Text(t("supplyTip")).fixedSize(horizontal:false,vertical:true)
            }else{
                reading(p)
                key(layer.intensity,layer.pollution || layer == .fireRisk || layer == .crime)
                if layer.pollution || layer == .groundwater {
                    h.chip("treatNow",false){s.pollutionPolicy()}
                }
            }
        }.font(.caption).foregroundStyle(dim)
    }
}
