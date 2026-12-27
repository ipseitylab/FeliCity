import SwiftUI

extension Studio {
    func competitionPolicy(group:Int) {
        chooseCivic(.paintDistrict)
        cityWide=true;lawTab=9;panel=true;inspectedHolding=group
    }
}
struct CompetitionPanel:View {
    @ObservedObject var s:Studio
    @State private var confirmation:CompetitionAction?
    @State private var confirmedParent:Int?
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private func title(_ id:Int)->String {t("holding\(id)")}
    private func action(_ kind:CompetitionAction,_ group:CompetitionReview.Group)->some View {
        h.chip(kind.rawValue,confirmation == kind){
            confirmedParent=group.id;confirmation=kind
        }.disabled(s.busy || !(kind == .corporateFine ? group.canFine:group.canDivide))
    }
    @ViewBuilder private func card(_ group:CompetitionReview.Group) -> some View {
        h.row("subsidiaries","\(group.members.count)  ·  \(group.workers) "+t("deckJobs"))
        h.row("localTurnover",h.money(Int64(min(group.turnover,1e17))))
        h.row("clientExposure","\(group.exposed)")
        ForEach(group.markets,id:\.product){line in
            VStack(spacing:4) {
                HStack {
                    Text(t(line.product.rawValue))
                    Spacer()
                    Text("HHI \(line.hhi)   ·   "+h.percent(Float(line.share))).monospacedDigit()
                }.instrument(12)
                ProgressView(value:line.share).tint(line.share>=0.6 ? StudioPalette.amber:accent)
            }
        }
        DisclosureGroup(t("subsidiaries")) {
            ForEach(group.members.prefix(60),id:\.self){i in
                let site=s.city.town.lots[i]
                Button{s.jumpTo(site.center,range:156)}label:{
                    HStack{
                        Text("#\(site.id)  "+t(site.industry?.label ?? site.kind.rawValue))
                        Spacer()
                        Text(t(site.product.rawValue))
                        Image(systemName:"scope")
                    }.instrument(11.5)
                }.buttonStyle(.plain)
            }
        }
        if group.pending>0 {h.row("finePending",h.money(group.pending),StudioPalette.amber)}
        else if group.cooldown>0 {h.row("fineCooldown","\(group.cooldown) h")}
        else {h.row("fineEstimate",h.money(group.assessment))}
        HStack {
            action(.corporateFine,group)
            action(.breakUp,group)
        }
        if let confirm=confirmation,confirmedParent==group.id {
            Text(t(confirm == .breakUp ? "splitEffect":"fineEffect")).font(.caption).foregroundStyle(StudioPalette.amber)
                .fixedSize(horizontal:false,vertical:true)
            HStack {
                h.chip("confirmAction",true){
                    if s.city.town.enforceCompetition(confirm,group:group.id) {
                        s.version+=1;s.dirty=true;s.refreshNeeded=true
                    }
                    confirmation=nil
                }.disabled(s.busy || !(confirm == .corporateFine ? group.canFine:group.canDivide))
                h.chip("cancel",false){confirmation=nil}
            }
        }
    }
    var body:some View {
        let report=CompetitionReview(s.city.town)
        let shown=report.groups.first{$0.id==s.inspectedHolding} ?? report.groups.first
        VStack(alignment:.leading,spacing:10) {
            h.title("antitrust","scale.3d")
            h.row("cityEfficiency",h.percent(report.cityEfficiency),accent)
            if let group=shown {
                Picker(t("holding"),selection:Binding(get:{group.id},set:{s.inspectedHolding=$0;confirmation=nil})){
                    ForEach(report.groups,id:\.id){item in Text(title(item.id)).tag(item.id)}
                }
                card(group)
            }else{Text(t("noHolding")).font(.caption)}
            Text(t("antitrustHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            Text(t("splitEffect")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
}
