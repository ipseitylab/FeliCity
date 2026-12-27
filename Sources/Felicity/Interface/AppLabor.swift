import SwiftUI

struct AppLabor:View{
    @ObservedObject var s:Studio
    var h:HUD {HUD(s:s)}
    var rules:HailRules {s.city.town.cityPolicy.fare.network}
    private func field<T>(_ key:WritableKeyPath<HailRules,T>)->Binding<T> {
        Binding(get:{rules[keyPath:key]},set:{value in
            let old=s.city.town.cityPolicy.fare
            var next=old
            next.network[keyPath:key]=value
            if old != next && next.valid {s.adopt(.hire(old,next))}
        })
    }
    private func t(_ k:String)->String{s.text(k)}
    private func cash(_ price:Int64)->String {String(format:"₣ %.2f",Double(price)/100)}
    @State private var rates=false
    @State private var books=false
    private var pricing:some View {
        VStack(spacing:9) {
            h.feature("hailDynamic",field(\.dynamic))
            if rules.dynamic {h.intSlider("hailCeiling",field(\.priceLimit),100...250,5," %")}
            h.intSlider("ownerRate",field(\.fareFactor),70...180,5," %")
            if rules.owners {h.intSlider("driverLevy",field(\.levy),0...35,1," %")}
            h.intSlider("rideSales",field(\.salesRate),0...15,1," %")
            Text(t("dynamicNote")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }.padding(.top,6)
    }
    private func ledger(_ f:HailBooks)->some View {
        VStack(alignment:.leading,spacing:8) {
            h.row("platformGross",cash(f.paid))
            h.row("ownerDriverPay",cash(f.driverNet))
            h.row("outsideDriverPay",cash(f.exported ?? 0))
            h.row("driverIncomeTax",cash(f.withheld),accent)
            h.row("rideSales",cash(f.consumption ?? 0),accent)
            h.row("rideShareFee",cash(f.platform))
            h.row("hireOperating",cash(f.costs))
            h.row("cabMunicipal",cash(f.municipal ?? 0))
            if f.unclaimed>0 {h.row("driverReserve",cash(f.unclaimed),StudioPalette.amber)}
            Text(t("hireRevenueNote")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }.padding(.top,6)
    }
    private func market(_ pulse:HailPulse)->some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                GaugeLabel(title:t("hailAnswered"),value:"\(pulse.served) / \(pulse.requests)",icon:"checkmark.circle.fill",color:accent)
                Spacer()
                GaugeLabel(title:t("hailPrice"),value:"\(pulse.average)%",icon:"tag.fill",color:StudioPalette.amber)
            }
            h.row("hailWaitingCars","\(pulse.local) / \(pulse.visitors)")
            h.row("hailRemote","\(pulse.remoteServed) / \(pulse.remoteCalls)")
            if pulse.rush != nil {h.row("hailRush",String(pulse.events),StudioPalette.amber)}
        }.padding(10).recess(12)
    }
    var body:some View{
        let f=s.city.traffic.cabs.online
        let town=s.city.town
        VStack(alignment:.leading,spacing:9){
            h.title("rideApp","iphone.radiowaves.left.and.right")
            h.feature("hailEnabled",field(\.enabled))
            if rules.enabled {
                h.feature("visitingRides",field(\.allowOutside))
                Text(t("visitingHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                if rules.allowOutside && !(town.gateways ?? []).contains(where:{$0.mode == .highwayGate && $0.inbound && $0.limit>0}) {
                    Label(t("noHailEntry"),systemImage:"exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                }
                if let pulse=s.city.traffic.cabs.pulse {market(pulse)}
                h.feature("taxiApp",field(\.taxis))
                h.feature("autonomousApp",field(\.autonomous))
                h.feature("ownerApp",field(\.owners))
                DisclosureGroup(t("rideRates"),isExpanded:$rates){pricing}.instrument(12,weight:.semibold)
            }
            h.row("ownerOnRoad",String(town.ownerDrivers ?? 0),accent)
            h.row("ownerAndOutside","\(f.owners) / \(f.outside ?? 0)")
            h.row("publicAndPod","\(f.taxis) / \(f.pods)")
            DisclosureGroup(t("rideBooks"),isExpanded:$books){ledger(f)}.instrument(12,weight:.semibold)
        }.padding(10).recess(11)
    }
}
extension HUD {
    var workforcePanel:some View{
        let current=town
        var posts=[FieldRole:Int](),filled=[FieldRole:Int]()
        for lot in current.lots {
            if let team=lot.localTeam {
                posts[team.role,default:0]+=team.posts
                filled[team.role,default:0]+=lot.deliveryStaff
            }
        }
        return VStack(alignment:.leading,spacing:7){
            title("employmentMarket","person.2.badge.gearshape.fill")
            HStack{
                GaugeLabel(title:t("activeWorkers"),value:current.occupiedJobs.formatted(),icon:"briefcase.fill",color:accent)
                Spacer(minLength:0)
                GaugeLabel(title:t("needWork"),value:current.seekingWork.formatted(),icon:"person.fill.questionmark",color:StudioPalette.amber)
                Spacer(minLength:0)
                GaugeLabel(title:t("jobless"),value:value(current.unemployment*100,1)+"%",icon:"chart.line.uptrend.xyaxis",color:StudioPalette.sky)
            }.padding(10).recess(11)
            row("ownerOnRoad",String(current.ownerDrivers ?? 0))
            caption("recruiting")
            ForEach([FieldRole.mealRider,.mailCarrier,.haulDriver],id:\.self){role in
                row(role.rawValue,"\(filled[role,default:0]) / \(posts[role,default:0])")
            }
            Text(t("hiringRule")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
}
