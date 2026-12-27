import SwiftUI
import simd

extension Studio {
    func inspectBusiness(_ ward:Int?=nil) {
        if city.town.business==nil {city.town.recordOutlook(built.streets)}
        if tool != .manage || page != 5 {changeManagement(5)}
        engineer.survey = .opportunity;engineer.area=ward;engineer.business=true
        panel=true
    }
    func addGovernmentFacility(_ use:Use) {
        if use.uniqueInstitution,let existing=city.town.lots.first(where:{$0.kind==use}) {
            selectFacility(existing.id)
            return
        }
        chooseCivic(.site)
        chooseAsset(BuildingAsset(use,.district))
        library.list = .family
    }
}
extension BusinessFactor {
    var tone:Color {
        switch self{case .talent:StudioPalette.lavender;case .burden:StudioPalette.amber;case .law:StudioPalette.aqua}
    }
    var icon:String {
        switch self{case .talent:"person.2.badge.plus";case .burden:"briefcase.fill";case .law:"building.columns.fill"}
    }
}
struct BusinessStrip:View {
    @ObservedObject var s:Studio
    var ward:Int?
    private var h:HUD {HUD(s:s)}
    var body:some View {
        let climate=s.city.town.business?.result(ward)
        Button{s.inspectBusiness(ward)}label:{
            VStack(alignment:.leading,spacing:11){
                HStack(spacing:8) {
                    Image(systemName:"building.2.fill").foregroundStyle(StudioPalette.lavender)
                    Text(s.text("businessClimate")).instrument(13.4,weight:.semibold)
                    Spacer()
                    Text(climate.map{h.percent($0.score)} ?? "—").instrument(15,weight:.bold)
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(dim)
                }
                HStack(spacing:5) {
                    ForEach(BusinessFactor.allCases,id:\.self){m in
                        VStack(alignment:.leading,spacing:5){
                            Text(s.text(m.key)).lineLimit(1).minimumScaleFactor(0.65)
                                .instrument(11.5).foregroundStyle(dim)
                            HStack(spacing:5){
                                Image(systemName:m.icon).foregroundStyle(m.tone).font(.system(size:12))
                                Text(climate.map{h.percent($0.scores[m.rawValue])} ?? "—").instrument(13.7,weight:.semibold)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.padding(11).recess(12).contentShape(Rectangle())
        }.buttonStyle(.plain).help(s.text("climateHelp"))
    }
}
struct GovernanceSiteReport:View {
    @ObservedObject var s:Studio
    var site:Lot
    private var h:HUD {HUD(s:s)}
    var body:some View {
        let town=s.city.town
        let suspended=site.kind == .financeBureau && !town.lots.contains {
            $0.kind == .cityHall && $0.governmentOutput(town.hour,budget:town.fiscalPolicy?.service[.cityHall] ?? town.budget)>0
        }
        let output=suspended ? 0:site.governmentOutput(town.hour,budget:town.fiscalPolicy?.service[site.kind] ?? town.budget)
        VStack(alignment:.leading,spacing:7) {
            h.title("governanceService","building.columns.fill")
            Text(s.text(site.kind.rawValue+"Brief")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            if site.kind.uniqueInstitution {h.row("landmarkQuota","1 / 1")}
            if site.drivePlan.kind == .civic {
                h.row("parkingCapacity","\(s.city.people.cars(at:site.id)) / \(site.spaces)")
            }
            h.row(site.kind.rawValue+"Capacity",h.value(output)+(site.kind == .financeBureau ? "%":""),output>0 ? accent:StudioPalette.amber)
            if site.kind == .financeBureau {
                h.row("maintenanceSavings",h.money(town.closing?.maintenanceSavings ?? 0))
                if suspended {h.caption("financeSuspended")}
            }
            if site.kind == .courthouse {
                h.row("judicialQueue",h.value(Float(town.governance?.backlog ?? 0)/1000))
            }
            h.chip("businessClimate",false){s.inspectBusiness()}
        }.padding(10).recess(11)
    }
}
struct ClimatePanel:View {
    @ObservedObject var s:Studio
    let climate:BusinessClimate
    private var section:BusinessFactor {s.engineer.climateFocus}
    private var h:HUD {HUD(s:s)}
    private func t(_ k:String)->String{s.text(k)}
    private var town:Town {s.city.town}
    private var id:Int? {s.engineer.area}
    private var v:BusinessResult {climate.result(id)}
    private var service:InstitutionalCapacity {climate.facilities}
    private func pct(_ x:Float)->String {h.value(x*100)+"%"}
    private var indicators:some View {
        HStack(spacing:5) {
            ForEach(BusinessFactor.allCases,id:\.self){item in
                let on=section==item
                Button{s.engineer.climateFocus=item}label:{
                    VStack(spacing:5) {
                        Text(t(item.key)).lineLimit(1).minimumScaleFactor(0.8).instrument(11.5,weight:.medium)
                        HStack(spacing:4){
                            Image(systemName:item.icon).font(.system(size:11))
                            Text(pct(v.scores[item.rawValue])).instrument(13.3,weight:.semibold)
                        }
                    }.frame(minWidth:0,maxWidth:.infinity,minHeight:57)
                }.buttonStyle(TouchPoint(on:on,hue:item.tone))
                    .accessibilityAddTraits(on ? [.isSelected]:[])
            }
        }
    }
    private func heading(_ item:BusinessFactor)->some View {
        HStack{
            Label(t(item.key),systemImage:item.icon).foregroundStyle(item.tone)
            Spacer()
            Text(pct(v.scores[item.rawValue])).monospacedDigit()
        }.instrument(13,weight:.semibold)
    }
    private func policy(_ index:Int){
        let target=index==1 ? nil:id
        s.chooseCivic(.paintDistrict);s.cityWide=target==nil
        if let target {s.district=target}
        s.lawTab=index
    }
    var body:some View {
        let trend=climate.trend(id)
        let queue=town.governance ?? GovernanceOffice()
        VStack(alignment:.leading,spacing:12) {
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    VStack(alignment:.leading,spacing:1){
                        Text(t("businessClimate")).instrument(12,weight:.semibold).foregroundStyle(dim)
                        Text(pct(v.score)).instrument(22,weight:.bold)
                    }
                    Spacer()
                    if trend.count>1 {PulseChart(samples:trend+[v.score],hue:StudioPalette.lavender).frame(maxWidth:137)}
                }
                h.row("activeCompanies",v.firms.formatted())
                Text(t("climateHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }.padding(11).recess(12)
            indicators
            switch section {
            case .talent:
            heading(.talent)
            h.row("talentScheme",t(town.cityPolicy.talent.label))
            h.row("registration",pct(service.registry))
            HStack {
                h.chip("talentScore",false){policy(1)}
                h.chip("civicHall",false){s.addGovernmentFacility(.civicHall)}
            }
            case .burden:
            heading(.burden)
            h.row("effectiveCorporate",pct(v.firmTax))
            h.row("insuranceLoad",pct(v.socialCost))
            Text(t("taxSocialNote")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            HStack {
                h.chip("healthFunding",false){policy(2)}
                h.chip("tax",false){s.changeManagement(0)}
            }
            HStack {
                h.chip("cityHall",false){s.addGovernmentFacility(.cityHall)}
                h.chip("financeBureau",false){s.addGovernmentFacility(.financeBureau)}
            }
            case .law:
            heading(.law)
            h.row("safetyView",pct(v.police))
            h.row("courtStrength","\(service.courts)  ·  "+pct(v.court))
            h.row("legalMediation",pct(v.assistance))
            h.row("caseReviews",h.value(service.reviews))
            h.row("reviewBonus",h.value(service.dailyHearings-service.hearings))
            HStack {
                h.chip("prosecutorGeneral",false){s.addGovernmentFacility(.prosecutorGeneral)}
                h.chip("prosecutorOffice",false){s.addGovernmentFacility(.prosecutorOffice)}
            }
            h.row("judicialQueue",h.value(Float(queue.backlog)/1000))
            h.row("verdicts",h.value(Float(queue.decided)/1000))
            h.row("settledCases",h.value(Float(queue.mediated)/1000))
            Text(t("courthouseBrief")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            HStack {
                h.chip("safetyView",false){s.pickInformation(.police)}
                h.chip("courthouse",false){s.addGovernmentFacility(.courthouse)}
                h.chip("legalAid",false){s.addGovernmentFacility(.legalAid)}
            }
            }
        }
    }
}
