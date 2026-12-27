import SwiftUI

struct EnforcementPanel:View {
    @ObservedObject var s:Studio
    var ward:Int?
    private var h:HUD {HUD(s:s)}
    private func t(_ k:String)->String{s.text(k)}
    private var town:Town{s.city.town}
    private var law:CyclePolicy{town.cyclePolicy(ward ?? -1)}
    private var budget:WatchBudget{town.watch?.local(ward) ?? WatchBudget()}
    private var tally:EnforcementCount{town.enforcement?.today(ward) ?? EnforcementCount()}
    private func device(_ key:String,_ image:String,_ path:WritableKeyPath<CyclePolicy,Bool>,
                        count:Int,cost:Int64,_ hint:String)->some View {
        let selected=law[keyPath:path],locked=ward != nil && town.cyclePolicy(-1)[keyPath:path]
        return VStack(alignment:.leading,spacing:6) {
            HStack(spacing:8) {
                Image(systemName:image).font(.system(size:15,weight:.medium))
                    .foregroundStyle(selected ? StudioPalette.aqua:dim)
                    .frame(width:23)
                Toggle(t(key),isOn:Binding(get:{selected},set:{v in s.cycleLaw(ward){$0[keyPath:path]=v}}))
                    .toggleStyle(.switch).controlSize(.small).tint(StudioPalette.aqua)
                    .font(.system(size:13,weight:.semibold)).disabled(locked)
            }
            Text(t(locked ? "lawUpper":hint)).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            if selected {
                HStack {
                    Text(t(path == \.cameras ? "lensCount":"beatCount")+"  "+count.formatted())
                    Spacer()
                    Text(h.money(cost)).monospacedDigit().foregroundStyle(StudioPalette.amber)
                }.instrument(11.8)
            }
        }.padding(10).background(.white.opacity(selected ? 0.066:0.035),in:RoundedRectangle(cornerRadius:11))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            h.title("trafficWatch","shield.lefthalf.filled")
            device("roadCameras","video.fill",\.cameras,count:budget.cameras,cost:budget.lenses,"roadLensHelp")
            device("airWatch","airplane.circle.fill",\.airWatch,count:budget.flights,cost:budget.patrol,"airWatchHelp")
            if law.airWatch && budget.flights==0 {
                Text(t("noDroneFlight")).font(.caption).foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
            }
            h.row("dailyPolicing",h.money(budget.daily),StudioPalette.amber)
            Divider()
            h.title("roadRecord","doc.text.magnifyingglass")
            h.row("kerbAbuse",tally.parking.formatted())
            h.row("shoulderAbuse",tally.shoulder.formatted())
            h.row("citations",tally.issued.formatted())
            h.row("ticketRevenue",h.money(tally.receipts),accent)
            Text(t("educationOffenses")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            HStack {
                h.chip("attainmentMap",false){s.pickInformation(.attainment)}
                h.chip("safetyView",false){s.pickInformation(.police)}
                if ward != nil {
                    h.chip("lawPull",false){s.cycleLaw(ward){$0.cameras=false;$0.airWatch=false}}
                }
            }
        }
    }
}
struct RevenuePanel:View {
    @ObservedObject var s:Studio
    private var town:Town {s.city.town}
    private var h:HUD {HUD(s:s)}
    private var account:RevenueBreakdown {town.accounts ?? RevenueBreakdown(households:0,enterprises:0,roads:0,fines:0,services:0)}
    private func stream(_ key:String,_ amount:Int64,_ tint:Color)->some View {
        HStack(spacing:7) {
            Circle().fill(tint).frame(width:6,height:6)
            Text(s.text(key)).foregroundStyle(dim)
            Spacer(minLength:8)
            Text(h.money(amount)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.instrument(11.6)
    }
    var body:some View {
        let a=account
        let items=[a.taxes,a.roads,a.services,a.fines]
        let tones=[StudioPalette.aqua,StudioPalette.sky,StudioPalette.amber,StudioPalette.coral]
        let sum=Double(max(1,items.reduce(Int64.zero){$0+max(0,$1)}))
        VStack(spacing:6) {
            h.row("income",h.money(town.revenue),accent)
            GeometryReader{proxy in
                HStack(spacing:0){
                    ForEach(items.indices,id:\.self){k in
                        tones[k].frame(width:max(0,proxy.size.width*Double(max(0,items[k]))/sum))
                    }
                }
            }.frame(height:5).background(.white.opacity(0.07)).clipShape(Capsule())
            stream("taxTake",a.taxes,tones[0])
            stream("streetTake",a.roads,tones[1])
            stream("serviceTake",a.services,tones[2])
            stream("ticketRevenue",a.fines,tones[3])
            Text(s.text("receiptRolling")+"  "+h.money(town.enforcement?.today(nil).receipts ?? 0))
                .font(.caption).foregroundStyle(dim).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(11).background(.white.opacity(0.052),in:RoundedRectangle(cornerRadius:13))
        .help(s.text("dailyRateNote"))
    }
}
