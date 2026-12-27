import SwiftUI

private struct PolicyGroup:Identifiable {
    let id:Int,title:String,symbol:String
    init(_ id:Int,_ title:String,_ symbol:String){self.id=id;self.title=title;self.symbol=symbol}
}
struct PolicyGroups:View {
    @ObservedObject var s:Studio
    var hue:Color
    private var active:Int {[3,4].contains(s.lawTab) ? 0:s.lawTab}
    private var choices:[PolicyGroup] {
        let shared=[PolicyGroup(0,"lawRoadRules","road.lanes"),PolicyGroup(7,"lawLocalTab","building.columns.fill"),
                    PolicyGroup(2,"lawInsurance","heart.text.square.fill"),PolicyGroup(8,"environmentLaw","leaf.fill")]
        return shared+(s.cityWide ? [PolicyGroup(5,"rideApp","car.side.fill"),PolicyGroup(6,"metroScreening","shield.lefthalf.filled"),
                                    PolicyGroup(1,"lawTalent","graduationcap.fill"),PolicyGroup(9,"antitrust","scale.3d")]:[])
    }
    private func options(_ items:[PolicyGroup],columns:Int)->some View {
        Grid(horizontalSpacing:5,verticalSpacing:5) {
            ForEach(Array(stride(from:0,to:items.count,by:columns)),id:\.self){start in
                GridRow {
                    ForEach(items[start...].prefix(columns)){item in
                        let selected=active==item.id
                        Button{s.lawTab=item.id} label:{
                            HStack(spacing:4){
                                Image(systemName:item.symbol).font(.system(size:12,weight:.semibold))
                                    .foregroundStyle(selected ? ink:dim)
                                Text(s.text(item.title))
                                    .font(.system(size:12,weight:.semibold,design:.rounded))
                                    .multilineTextAlignment(.center)
                            }.padding(.horizontal,3).frame(maxWidth:.infinity,minHeight:32)
                        }.buttonStyle(TouchPoint(on:selected,hue:hue)).help(s.text(item.title))
                    }
                }
            }
        }
    }
    var body:some View {
        let items=choices
        ViewThatFits(in:.horizontal) {
            options(items,columns:4)
            options(items,columns:2)
        }
        if active==0 {
            Picker(s.text("lawRoadRules"),selection:$s.lawTab){
                Text(s.text("lawEmission")).tag(0)
                Text(s.text("cycleTab")).tag(3)
                Text(s.text("streetEnforcement")).tag(4)
            }.labelsHidden().pickerStyle(.segmented)
        }
    }
}
struct StationSecurityPanel:View {
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String{s.text(key)}
    var body:some View {
        let town=s.city.town
        let check=town.cityPolicy.checkBags
        let policy=town.metroWatch(enabled:true)
        let enrolled=town.screeners?.filled ?? 0
        VStack(alignment:.leading,spacing:11) {
            h.feature("metroScreening",Binding(get:{check},set:{s.adopt(.security(check,$0))}))
            Text(t("metroScreeningTip")).font(.callout).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            HStack {
                GaugeLabel(title:t("screenHalls"),value:policy.teams.count.formatted(),icon:"building.2.fill",color:StudioPalette.sky)
                    .frame(maxWidth:.infinity,alignment:.leading)
                GaugeLabel(title:t("screenJobs"),value:"\(enrolled) / \(policy.posts)",icon:"person.2.fill",color:accent)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.padding(12).recess(12)
            PanelRows {
                h.row("screenEquipment",h.money(policy.equipment),StudioPalette.amber)
                h.row("screenWages",h.money((town.screeners?.payroll ?? 0)*24))
                h.row("screenPolice",policy.teams.isEmpty ? "—":"≤ \(policy.policeCars)")
                h.row("screenWait",policy.teams.isEmpty ? "—":"14 – 46 s")
            }
            Text(t(policy.teams.isEmpty ? "screenEmpty":check ? "screenActive":"screenPreview")).font(.caption)
                .foregroundStyle(check ? accent:dim).fixedSize(horizontal:false,vertical:true)
            if !policy.teams.isEmpty {
                ForEach(policy.teams.prefix(12),id:\.key){hall in
                    Button{s.jumpTo(hall.point,range:235)}label:{
                        HStack {
                            Image(systemName:"scope").foregroundStyle(StudioPalette.sky)
                            Text(town.rapid.stations[hall.key]?.title ?? "\(t("stationName")) #\(hall.key)")
                            Spacer()
                            Text("+\(hall.posts)").monospacedDigit()
                        }.instrument(12).frame(minHeight:26).padding(.horizontal,7)
                    }.buttonStyle(TouchPoint())
                }
            }
        }
    }
}

