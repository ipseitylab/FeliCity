import SwiftUI
import simd

extension HireBay {
    var deficit:Int {
        if !online {return 10}
        if available==0 {return 8}
        if outside>0 {return 4+outside}
        return active==capacity ? 2:0
    }
    var quality:Float {deficit>=8 ? 0.064:deficit>0 ? 0.481:0.955}
}
struct BikeShortcut:View {
    @ObservedObject var s:Studio
    var body:some View {
        Button {s.chooseCivic(.bikePlanner)}label:{
            HStack(spacing:8) {
                Image(systemName:"bicycle").font(.system(size:18,weight:.semibold)).foregroundStyle(StudioPalette.aqua)
                VStack(alignment:.leading,spacing:3) {
                    Text(s.text("bikePlanner")).instrument(12.4,weight:.bold)
                    Text(s.text("bikeOpenTool")).instrument(10.7).foregroundStyle(dim)
                }
                Spacer()
                Text("\(s.city.town.cycling?.bays.count ?? 0)").instrument(14,weight:.bold)
                Image(systemName:"chevron.forward").font(.system(size:10,weight:.bold)).foregroundStyle(dim)
            }.padding(10).contentShape(Rectangle())
        }.buttonStyle(TouchPoint(on:s.onBikes,hue:StudioPalette.aqua))
    }
}
struct BikePanel:View {
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String{s.text(key)}
    private var hub:CycleService {s.city.town.cycling ?? CycleService()}
    private var focus:HireBay? {
        guard let key=s.bikeTool.selected else{return nil}
        return hub.bays.first{$0.id==key}
    }
    private func tile(_ size:BaySize)->some View {
        let on=s.bikeTool.size==size && !s.bikeTool.remove
        return Button {
            s.bikeTool.remove=false;s.bikeTool.size=size;s.refreshNeeded=true
        } label:{
            VStack(spacing:6) {
                HStack(spacing:2){
                    ForEach(0..<(size.rawValue/2),id:\.self){_ in
                        RoundedRectangle(cornerRadius:2).fill(on ? StudioPalette.aqua:Color.secondary)
                            .frame(width:4,height:14).rotationEffect(.degrees(16))
                    }
                }.padding(.horizontal,4).padding(.top,4)
                Text("\(size.rawValue) "+t("bikeSpaces")).instrument(12.2,weight:.bold)
                Text(h.money(size.price)).instrument(10.7,weight:.medium).foregroundStyle(on ? ink:dim)
            }.frame(maxWidth:.infinity,minHeight:68)
        }.buttonStyle(TouchPoint(on:on,hue:StudioPalette.aqua))
    }
    var body:some View {
        let report=s.city.town.cycleReport?.total ?? CycleCosts()
        VStack(alignment:.leading,spacing:10) {
            HStack {
                h.icon("lines","chevron.backward"){s.changeManagement(1)}
                h.title("bikePlanner","bicycle")
                Spacer()
                h.icon("bikeMap","map.fill"){s.pickInformation(.bikeHire)}
            }
            HStack(spacing:7){ForEach(BaySize.allCases,id:\.self){tile($0)}}
            HStack {
                h.chip("cycleInstall",!s.bikeTool.remove){s.bikeTool.remove=false;s.refreshNeeded=true}
                h.chip("cycleRemove",s.bikeTool.remove){s.bikeTool.remove=true;s.refreshNeeded=true}
            }
            Text(t(s.bikeTool.remove ? "cycleDeleteHint":"cyclePlaceHint"))
                .instrument(11.5).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            if let p=s.draft.bicycle {
                h.row("cycleFit","\(p.capacity)  ·  "+h.money(p.price),accent)
            }else if let key=s.draft.problem {
                Text(t(key)).instrument(11.3,weight:.medium).foregroundStyle(StudioPalette.amber)
            }
            if let b=focus {
                Divider()
                HStack {
                    Text(t("cycleSite")+" #\(b.id)").instrument(13,weight:.semibold)
                    Spacer()
                    h.icon("cycleFind","scope"){s.jumpTo(b.center,range:35)}
                }
                if b.online {
                    h.row("bikeInventory","\(b.available) / \(b.capacity)")
                    h.row("bikeStrays",String(b.outside),b.outside>0 ? StudioPalette.amber:accent)
                } else {
                    Text(t(b.closed ? "bikeBannedHere":"cycleReopen")).font(.caption).foregroundStyle(StudioPalette.amber)
                }
            }
            Divider()
            h.row("cycleNetwork","\(report.bays-report.closed) / \(report.bays)")
            if report.bays-report.closed<2 {
                Text(t("cyclePairHint")).font(.caption).foregroundStyle(StudioPalette.amber)
            }
            h.row("bikeInService","\(hub.busy) / \(hub.fleet)")
            h.row("bikeTotalRides",hub.rides.formatted(),accent)
            h.row("bikeStrays",report.outside.formatted(),report.outside>0 ? StudioPalette.amber:accent)
            h.row("cycleMoved",hub.tidied.formatted())
            h.row("cycleExpenditure",h.money(report.operations+report.fieldCost))
            HStack {
                h.chip("coverageMap",false){s.pickInformation(.primary)}
                h.chip("attainmentMap",s.activeLayer == .attainment){s.pickInformation(.attainment)}
                h.chip("cycleTab",false){s.chooseCivic(.paintDistrict);s.cityWide=true;s.lawTab=3}
            }
            ForEach(hub.bays.sorted{$0.deficit>$1.deficit}.prefix(8)){b in
                Button {s.bikeTool.selected=b.id;s.jumpTo(b.center,range:45)}label:{
                    HStack {
                        Image(systemName:b.online ? "bicycle":"pause.circle")
                        Text("#\(b.id)  "+s.districtName(b.zone))
                        Spacer()
                        Text(b.online ? "\(b.available) / \(b.capacity)":t("bikeEmpty")).monospacedDigit()
                        Image(systemName:"scope")
                    }.instrument(11.3).padding(7).foregroundStyle(b.deficit>0 ? StudioPalette.amber:.white)
                }.buttonStyle(TouchPoint(on:b.id==s.bikeTool.selected,hue:accent))
            }
        }
    }
}
struct CycleLawCard:View {
    @ObservedObject var s:Studio
    let district:Int?
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String{s.text(key)}
    private var town:Town{s.city.town}
    private var base:CyclePolicy {town.council?.cycles ?? CyclePolicy()}
    private var rule:CyclePolicy {district.map{town.cyclePolicy($0)} ?? base}
    private func choice(_ v:ShareRule)->some View {
        let locked=district != nil && v.rawValue<base.sharing.rawValue
        return Button{s.cycleLaw(district){$0.sharing=v}}label:{
            VStack(spacing:5) {
                Image(systemName:v.icon).font(.system(size:16,weight:.semibold))
                Text(t(v.label)).instrument(11.7,weight:.medium).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth:.infinity,minHeight:47)
        }.buttonStyle(TouchPoint(on:v==rule.sharing,hue:v == .suspended ? StudioPalette.coral:StudioPalette.aqua))
            .disabled(locked).help(t(locked ? "lawUpper":v.label))
    }
    var body:some View {
        let report=town.cycleReport ?? CycleReport(town)
        let costs=district.map{report.local($0)} ?? report.total
        VStack(alignment:.leading,spacing:9) {
            h.title("bikePlanner","bicycle")
            HStack(spacing:4){ForEach(ShareRule.allCases,id:\.self){choice($0)}}
            Text(t("cycleOrderHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            h.row("bikeStrays",costs.outside.formatted(),costs.outside>0 ? StudioPalette.amber:accent)
            h.row("cycleCrew",h.money(costs.fieldCost))
            Divider()
            h.title("cycleBattery","bolt.fill")
            h.feature("keepAtGround",Binding(get:{rule.groundOnly},set:{v in
                s.cycleLaw(district){$0.groundOnly=v}
            })).disabled(district != nil && base.groundOnly)
            Text(t(rule.groundOnly ? "batteryGuarded":"batteryAllowed")).font(.caption)
                .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            h.row("batteryOwners",costs.electric.formatted())
            h.row("batteryExpense",h.money(costs.storageCost))
            h.row("cycleBudget",h.money(costs.daily),accent)
            if district != nil {
                h.chip("lawPull",false){s.cycleLaw(district){$0.sharing = .open;$0.groundOnly=false}}
            }
            HStack {
                h.chip("cycleInstall",false){s.chooseCivic(.bikePlanner)}
                h.chip("bikeMap",false){s.pickInformation(.bikeHire)}
                h.chip("attainmentMap",false){s.pickInformation(.attainment)}
            }
        }
    }
}
