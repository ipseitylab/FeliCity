import SwiftUI

struct DoorPanel:View {
    @ObservedObject var s:Studio
    @State private var tab=0
    @State private var page=0
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private var desk:DeliveryDesk {s.city.town.couriers}
    private var stats:DeliveryAccount {desk.balance}
    private var selection:HomeOrder? {
        guard let key=s.orderID else{return nil}
        return desk.active.first{$0.id==key} ?? desk.history.last{$0.id==key}
    }
    private func pref<T>(_ kp:WritableKeyPath<DeliveryDesk,T>)->Binding<T> {
        Binding(get:{s.city.town.couriers[keyPath:kp]},set:{value in
            var config=s.city.town.couriers;config[keyPath:kp]=value
            if config.valid {s.city.town.orders=config;s.dirty=true;s.version+=1}
        })
    }
    private func price(_ cents:Int64)->String {
        "₣ "+String(format:"%.2f",Double(cents)/100)
    }
    private func serviceTile(_ kind:RequestKind,_ model:VehicleModel,_ n:Int)->some View {
        let hue=kind.duty.color
        return Button{s.showGarage(task:kind.duty)}label:{
            VStack(spacing:1){
                ModelArt(model,kind.duty.paint).equatable().frame(height:56).scaleEffect(1.19)
                Text(t(kind.rawValue)).instrument(11).foregroundStyle(dim)
                Text(n.formatted()).foregroundStyle(hue).instrument(15,weight:.bold)
            }.frame(maxWidth:.infinity,minHeight:101).padding(.bottom,4)
                .background{LinearGradient(colors:[hue.opacity(0.173),.clear],startPoint:.top,endPoint:.bottom)
                    .clipShape(RoundedRectangle(cornerRadius:12))}
                .recess(12)
        }.buttonStyle(.plain).help(t("garageOpen")+" · "+t(kind.duty.rawValue))
    }
    private var headline:some View {
        VStack(alignment:.leading,spacing:8){
            HStack{
                Text(t("doorByType")).instrument(12.5).foregroundStyle(dim)
                Spacer()
                Text(t("doorToday")+"  \(desk.daily)").instrument(12.5).foregroundStyle(accent)
            }
            HStack(spacing:6){
                serviceTile(.hotMeal,.courierMoto,stats.meals)
                serviceTile(.localParcel,.deliveryBot,stats.parcels)
                serviceTile(.oversizeParcel,.tractorTrailer,stats.large)
            }
            HStack(spacing:6) {
                GaugeLabel(title:t("doorRiders"),value:stats.byRider.formatted(),icon:"figure.outdoor.cycle",color:StudioPalette.amber)
                    .frame(maxWidth:.infinity)
                GaugeLabel(title:t("doorDrones"),value:stats.byAir.formatted(),icon:"paperplane.fill",color:StudioPalette.sky)
                    .frame(maxWidth:.infinity)
                GaugeLabel(title:t("doorBots"),value:stats.byRobot.formatted(),icon:"cpu",color:accent)
                    .frame(maxWidth:.infinity)
            }.padding(.vertical,5)
        }
    }
    private var config:some View {
        VStack(alignment:.leading,spacing:11){
            h.feature("doorMeals",pref(\.meals))
            h.feature("doorParcels",pref(\.parcels))
            h.feature("doorAuto",pref(\.autonomous))
            Divider()
            h.intSlider("doorMealFee",pref(\.mealFee),0...2500,25," ¢")
            h.intSlider("doorParcelFee",pref(\.parcelFee),0...3500,25," ¢")
            Text(t("doorFeesTip")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            Divider()
            h.workforcePanel
            Divider()
            h.title("doorSales","banknote.fill")
            PanelRows {
                h.row("doorAccepted",stats.accepted.formatted())
                h.row("doorDelivered",stats.delivered.formatted(),accent)
                h.row("doorTravel",h.value(Float(stats.mean),1)+" s")
                h.row("doorFailed",stats.cancelled.formatted())
                h.row("doorExpiry",(stats.expiredMeals ?? 0).formatted())
                h.row("doorLate",(stats.lateMeals ?? 0).formatted())
                h.row("doorDiscarded",stats.discarded.formatted())
            }
            PanelRows {
                h.row("doorRevenue",price(stats.merchants))
                h.row("doorCompany",price(stats.carriers))
                h.row("doorTips",price(stats.earnings))
                h.row("doorSummary",price(stats.paid),accent)
            }
        }
    }
    private func entry(_ job:HomeOrder)->some View {
        let role=job.purpose.duty
        let selected=s.orderID==job.id
        return Button{s.chooseOrder(job)}label:{
            HStack(spacing:7) {
                if let model=job.model {
                    ModelArt(model,role.paint,small:true).equatable().frame(width:53,height:40)
                }else{Image(systemName:role.symbol).foregroundStyle(role.color).frame(width:53,height:40)}
                VStack(alignment:.leading,spacing:3) {
                    Text("#\(job.id)  "+t(job.purpose.rawValue)).instrument(12.5)
                    Text(t(job.item.rawValue)+"  ·  "+price(job.total)).instrument(11,weight:.medium).foregroundStyle(dim)
                }
                Spacer(minLength:1)
                Text(t(job.stage.rawValue)).instrument(11.5)
                    .foregroundStyle(job.problem != nil ? StudioPalette.coral:job.paid ? accent:StudioPalette.amber)
                Image(systemName:"location.fill").font(.caption).foregroundStyle(dim)
            }.padding(.horizontal,9).padding(.vertical,5).recess(11,selected:selected,color:role.color)
        }.buttonStyle(.plain).help(t("doorPick"))
    }
private func contact(_ title:String,_ number:Int)->some View {
        Button{s.selectFacility(number)}label:{
            HStack{
                Text(t(title)).foregroundStyle(dim).instrument(12,weight:.medium)
                Spacer()
                Text("#\(number)").instrument(12)
                Image(systemName:"scope").font(.caption).foregroundStyle(accent)
            }.frame(minHeight:20).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func receipt(_ job:HomeOrder)->some View {
        let role=job.purpose.duty
        return VStack(alignment:.leading,spacing:8){
            HStack(spacing:7){
                Image(systemName:role.symbol).foregroundStyle(role.color)
                Text("#\(job.id)   "+t(job.stage.rawValue)).instrument(14)
                Spacer(minLength:1)
                BadgeButton(symbol:"location.fill",title:t("doorTrack"),extent:25){s.chooseOrder(job)}
                BadgeButton(symbol:"xmark",title:t("deckClose"),extent:25){s.orderID=nil;s.trip=nil}
            }
            if let problem=job.problem {
                Text(t(problem.rawValue)).font(.caption).foregroundStyle(StudioPalette.coral)
            }
            if let m=job.model {
                HStack(spacing:8) {
                    Button {s.exhibit = .vehicle(m,role.paint)}label:{
                        ModelArt(m,role.paint).equatable().frame(width:86,height:65)
                    }.buttonStyle(.plain)
                    VStack(alignment:.leading,spacing:5){
                        Text(t(m.label)).instrument(12.5)
                        Text(job.courier==0 ? t("doorAutonomous"):t("doorRider")+"  #\(job.courier)")
                            .foregroundStyle(dim).instrument(11,weight:.medium)
                        ProgressView(value:Double(job.fraction),total:1).tint(role.color)
                        Text(t("doorTrip")+"   "+h.percent(job.fraction)).foregroundStyle(dim).instrument(10.5)
                    }
                }
            }
            if let at=job.dropNumber,let stops=job.routeStops,stops>1 {
                h.row("doorStop","\(at) / \(stops)",role.color)
            }
            if let key=job.vehicle,job.closed==nil,job.stage != .orderVoid {FollowLink(s:s,id:key)}
            contact("doorMerchant",job.shop)
            if job.base != job.shop {contact("doorProvider",job.base)}
            contact("doorClient",job.address)
            Divider()
            h.row("doorGoods",t(job.item.rawValue)+"   "+price(job.price))
            h.row("doorFee",price(job.fee))
            if job.gratuity>0 {h.row("doorTips",price(job.gratuity))}
            if job.stage != .orderVoid {h.row(job.paid ? "doorPaid":"doorDue",price(job.total),job.paid ? accent:StudioPalette.amber)}
        }.padding(12).recess(13,selected:true,color:role.color)
    }
    @ViewBuilder private var orders:some View {
        let source=tab==0 ? desk.active:desk.history
        let n=10,upper=max(0,(source.count-1)/n),index=min(upper,page)
        if let item=selection {receipt(item)}
        if source.isEmpty {
            Text(t(tab==0 ? "doorEmpty":"doorHistoryHint")).font(.system(size:12.5))
                .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true).padding(11).recess()
        }else{
            if upper>0 {
                HStack(spacing:10) {
                    Text(t(tab==0 ? "doorMovement":"doorHistory")+"   \(source.count)").instrument(12).foregroundStyle(dim)
                    Spacer(minLength:0)
                    BadgeButton(symbol:"chevron.backward",title:t("deckLeft"),extent:25){page=max(0,index-1)}.disabled(index==0)
                    Text("\(index+1) / \(upper+1)").instrument(12)
                    BadgeButton(symbol:"chevron.forward",title:t("deckRight"),extent:25){page=min(upper,index+1)}.disabled(index==upper)
                }
            }
            ForEach(Array(source.reversed().dropFirst(index*n).prefix(n))){job in entry(job)}
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11){
            headline
            Picker("",selection:$tab) {
                Text(t("doorCurrent")+" \(desk.active.count)").tag(0)
                Text(t("doorHistory")).tag(1)
                Text(t("doorSetup")).tag(2)
            }.labelsHidden().pickerStyle(.segmented).onChange(of:tab){_,_ in page=0;s.orderID=nil;s.trip=nil}
            if tab==2 {config} else {orders}
        }
    }
}
