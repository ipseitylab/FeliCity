import SwiftUI

struct HireBoard:View {
    @ObservedObject var s:Studio
    private var town:Town {s.city.town}
    private var site:Lot? {s.customFleetSite}
    private var fares:TaxiTariff {town.cityPolicy.fare}
    private var stats:CabMeter {s.city.traffic.cabs}
    private var hue:Color {FleetDuty.taxiDuty.color}
    private func t(_ label:String)->String {s.text(label)}
    private func cash(_ cents:Int64)->String {String(format:"₣ %.2f",Double(cents)/100)}
    private func change<T>(_ key:WritableKeyPath<TaxiTariff,T>,_ value:T) {
        var next=fares;next[keyPath:key]=value
        if next.valid && next != fares {s.adopt(.hire(fares,next))}
    }
    private var active:[DriverState] {
        s.city.traffic.running.compactMap{m in
            guard let d=m.driver,let trip=d.cab,site==nil || trip.stand==site!.id else{return nil}
            return d
        }
    }
    private func line(_ key:String,_ property:WritableKeyPath<TaxiTariff,Int>,_ step:Int,_ limit:Int)->some View {
        let price=fares[keyPath:property]
        return HStack(spacing:7){
            Text(t(key)).instrument(12).foregroundStyle(dim)
            Spacer()
            BadgeButton(symbol:"minus",title:t(key)+" −",extent:27){change(property,max(0,price-step))}.disabled(price<=0)
            Text(cash(Int64(price))).instrument(13,weight:.semibold).frame(minWidth:69)
            BadgeButton(symbol:"plus",title:t(key)+" +",extent:27){change(property,min(limit,price+step))}.disabled(price>=limit)
        }
    }
    private var tariff:some View {
        VStack(alignment:.leading,spacing:7){
            HUD(s:s).feature("cabAccept",Binding(get:{fares.accepting},set:{change(\.accepting,$0)}))
            line("cabFall",\.flagFall,20,2400)
            line("cabPerKm",\.perKm,10,1500)
            Text(t("cabTip")).font(.system(size:11.5,weight:.medium)).foregroundStyle(dim)
                .fixedSize(horizontal:false,vertical:true)
        }.padding(10).recess(11)
    }
    private func vehicle(_ job:CabBooking,_ label:String,stamp:Int)->some View {
        HStack(spacing:6){
            ModelArt(job.model,job.paint,small:true).equatable().frame(width:67,height:47)
            VStack(alignment:.leading,spacing:3){
                Text(t(label)).instrument(12,weight:.bold).foregroundStyle(hue)
                Text(t(job.channel.rawValue)+(job.proprietor.map{"  #\($0)"} ?? ""))
                    .instrument(10).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.7)
                if let p=job.pricing,p.factor != 100 {
                    let key=p.event>0 ? "venueHail":p.remote>0 ? "remoteHail":p.shortage>0 ? "shortHail":p.peak>0 ? "peakHail":"supplyHail"
                    Text("\(t(key))  \(p.factor)%").instrument(10.5,weight:.semibold).foregroundStyle(p.factor>100 ? StudioPalette.amber:accent)
                        .help("\(t("peakHail")) +\(p.peak) · \(t("remoteHail")) +\(p.remote) · \(t("venueHail")) +\(p.event) · \(t("shortHail")) +\(p.shortage) · \(t("priorityHail")) +\(p.priority) · \(t("supplyHail")) −\(p.competition)")
                }
                Text("#\(job.from) → #\(job.to)  ·  \(job.metres) m")
                    .instrument(10.5).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.71)
            }
            Spacer(minLength:0)
            Text(cash(Int64(stamp))).instrument(11.5)
        }
    }
    @ViewBuilder private func rides(_ list:[DriverState])->some View {
        ForEach(list.prefix(5),id:\.id){d in
            if let ride=d.cab {
                Button{s.followVehicle(ride.job)}label:{
                    HStack(spacing:6){
                        vehicle(ride,d.cabPhase,stamp:ride.quote)
                        Image(systemName:"video.fill").font(.system(size:12)).foregroundStyle(hue)
                    }.padding(.horizontal,8).contentShape(Rectangle()).recess(10)
                }.buttonStyle(.plain).help(t("followVehicle"))
            }
        }
        let history=stats.recent.filter{site==nil || $0.trip.stand==site!.id}
        if !history.isEmpty {
            Text(t("cabRecent")).instrument(12,weight:.bold).foregroundStyle(dim)
            ForEach(history.prefix(5),id:\.trip.job){r in
                vehicle(r.trip,r.cancelled ? "cabDeclined":"cabServed",stamp:r.paid).padding(.horizontal,7).recess(9)
            }
        }
    }
    var body:some View {
        let list=active
        let expanded=s.cabDetails
        let stations=site==nil ? town.lots.lazy.filter{$0.kind == .taxiStand}.count:1
        VStack(alignment:.leading,spacing:9) {
            Button{s.cabDetails.toggle()}label:{
                HStack(spacing:7){
                    Image(systemName:"car.top.radiowaves.front.fill").font(.system(size:15))
                    Text(t("cabHailing")).instrument(12.5,weight:.semibold)
                    Spacer(minLength:1)
                    Text(t("cabCalls")+" \(list.count)").instrument(11.5)
                    Image(systemName:expanded ? "chevron.up":"chevron.down").font(.system(size:11,weight:.semibold))
                }.padding(.horizontal,10).frame(height:33)
            }.buttonStyle(TouchPoint(on:expanded,hue:hue)).help(t("cabSettings"))
            if expanded {
                if let site {
                    GaugeLabel(title:t("cabLocal"),value:"\(list.count) / \(site.cabCapacity)",icon:"parkingsign.circle.fill",color:hue)
                    Button{s.showGarage(task:.taxiDuty);s.cabDetails=true}label:{
                        Label(t("cabOverview"),systemImage:"globe").instrument(12).frame(maxWidth:.infinity,minHeight:29)
                    }.buttonStyle(TouchPoint())
                }else{
                    HStack{
                        GaugeLabel(title:t("cabRanks"),value:stations.formatted(),icon:"parkingsign.circle.fill",color:hue)
                        Spacer()
                        GaugeLabel(title:t("cabServed"),value:stats.arrived.formatted(),icon:"flag.checkered",color:accent)
                        Spacer()
                        GaugeLabel(title:t("cabBalance"),value:cash(stats.earnings),icon:"banknote.fill",color:hue)
                    }.padding(.horizontal,6)
                    AppLabor(s:s)
                    tariff
                    HStack{
                        Text(t("cabCosts")).foregroundStyle(dim)
                        Spacer()
                        Text(cash(stats.operating))
                    }.instrument(11.5)
                }
                if stations==0 {
                    Button{s.chooseCivic(.site);s.chooseAsset(BuildingAsset(.taxiStand,.district))}label:{
                        Label(t("cabBuild"),systemImage:"plus.circle.fill").instrument(12).frame(maxWidth:.infinity,minHeight:35)
                    }.buttonStyle(TouchPoint(on:true,hue:hue))
                }else if list.isEmpty && fares.accepting {
                    Text(t("cabIdle")).instrument(12).foregroundStyle(dim)
                }
                rides(list)
            }
        }
    }
}
