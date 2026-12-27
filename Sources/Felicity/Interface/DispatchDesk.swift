import SwiftUI

struct DispatchDesk:View {
    @ObservedObject var s:Studio
    @State private var page=0
    private var h:HUD{HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private var town:Town{s.city.town}
    private var works:PublicWorks {town.publicWorks ?? PublicWorks()}
    private var task:CallKind{s.dispatcher.kind}
    private var role:FleetDuty{task.duty}
    private var hue:Color{role.color}
    private var scope:Lot?{s.siteIndex.map{town.lots[$0]}}
    private var units:[ServiceRun]{
        works.operations.filter{job in
            job.kind==task && (s.siteID==nil || s.siteID==job.destination || s.siteID==job.provider)
        }
    }
    private var active:ServiceRun? {
        let items=units
        return items.isEmpty ? nil:items[clamp(s.dispatcher.index,0,items.count-1)]
    }
    private func dispatch(_ kind:CallKind){
        s.dispatcher.kind=kind;s.dispatcher.index=0;page=0
    }
    private func shortcuts(_ list:[CallKind])->some View {
        HStack(spacing:5) {
            ForEach(list,id:\.self){k in
                Button{dispatch(k)}label:{
                    let d=k.duty
                    VStack(spacing:0){
                        if let car=town.models(d).first {
                            ModelArt(car,d.paint,small:true).equatable().frame(height:34).scaleEffect(1.14)
                        }
                        RoundedRectangle(cornerRadius:2).fill(k==task ? d.color:.clear)
                            .frame(width:18,height:2).padding(.bottom,3)
                    }.frame(maxWidth:.infinity,minHeight:40)
                        .recess(8,selected:task==k,color:d.color)
                }.buttonStyle(.plain).help(t(k.rawValue)).accessibilityLabel(t(k.rawValue))
            }
        }
    }
    @ViewBuilder private var summary:some View {
        let a=works.statistics
        HStack(spacing:5){
            GaugeLabel(title:t("dispatchBusyShort"),value:a.active.formatted(),icon:"location.north.line.fill")
                .frame(maxWidth:.infinity)
            GaugeLabel(title:t("dispatchDoneShort"),value:works.serviceCount.formatted(),icon:"checkmark.circle.fill",color:StudioPalette.sky)
                .frame(maxWidth:.infinity)
            GaugeLabel(title:t("dispatchPendingShort"),value:a.declined.formatted(),icon:"clock.fill",color:a.declined>0 ? StudioPalette.amber:dim)
                .frame(maxWidth:.infinity)
        }
        if let l=scope {
            HStack{
                Button{s.selectFacility(l.id)}label:{
                    Label(s.vehicleName(l),systemImage:"building.2.fill").instrument(12.5)
                }.buttonStyle(.plain)
                Spacer()
                BadgeButton(symbol:"xmark",title:t("dispatchClear"),extent:22){s.siteID=nil;s.dispatcher.index=0}
            }.padding(7).recess(9)
        }
        shortcuts([.paramedic,.airMedic,.fireEngine,.beatCar,.patrolFlight,.mailRoute])
        ChoiceField(s,t("selectService"),hint:t("chooseServiceHelp"),
                    selection:Binding(get:{task},set:dispatch),choices:CallKind.allCases,card:s.callCard)
    }
    @ViewBuilder private var vehicle:some View {
        let run=active
        let provider=run.flatMap{key in town.lots.first{$0.id==key.provider}}
        let depot=provider ?? scope.flatMap{$0.duties.contains(role) ? $0:nil}
        let options=town.models(role,at:depot)
        let model=run?.vehicle ?? options.first
        VStack(alignment:.leading,spacing:7) {
            if let model {
                HStack(spacing:9) {
                    Button{s.exhibit = .vehicle(model,role.paint)}label:{
                        ZStack{
                            LightTable(tint:hue,selected:true)
                            ModelArt(model,role.paint).equatable().scaleEffect(1.13)
                        }.frame(width:132,height:97).clipShape(RoundedRectangle(cornerRadius:11))
                    }.buttonStyle(.plain).help(t("exteriorList"))
                    VStack(alignment:.leading,spacing:7){
                        Label(t(run?.vehicle != nil ? "dispatchNow":"dispatchOptions"),systemImage:role.symbol)
                            .instrument(11).foregroundStyle(hue)
                        Text(t(model.label)).instrument(12.7,weight:.bold)
                        if let origin=provider {
                            Button{s.selectFacility(origin.id)}label:{
                                Text(s.vehicleName(origin)).instrument(11).foregroundStyle(dim)
                            }.buttonStyle(.plain).help(t("doorProvider"))
                        }else{
                            Text(t(model.power.rawValue)+"  ·  \(Int(model.topSpeed)) km/h").instrument(11).foregroundStyle(dim)
                        }
                        if model.aerial && !model.canDepart(town.environment,span:0) {
                            Text(t("garageWeather")).instrument(11).foregroundStyle(StudioPalette.amber)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }else{
                Text(t("serviceNoOverlap")).font(.caption).foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
            }
            Button{s.showGarage(depot,task:role)}label:{
                HStack {
                    Image(systemName:"car.2.fill")
                    Text(t("garageOpen")).instrument(12)
                    Spacer()
                    Text("\(options.count) / \(role.choices.count)").instrument(12)
                    Image(systemName:"chevron.right").font(.caption2)
                }.padding(.horizontal,10).frame(height:29)
            }.buttonStyle(TouchPoint(hue:hue))
        }.padding(7).recess(12)
    }
    @ViewBuilder private var assignments:some View {
        let a=works.statistics
        if task.handler == .fireEngine {FireDesk(s:s)}
        vehicle
        if let run=active {
            let n=units.count
            if n>1 {h.numeric("orderNo",clamp(s.dispatcher.index+1,1,n),1...n){v in s.dispatcher.index=v-1}}
            h.activeService(run)
        }else{
            Text(t("dispatchIdle")).font(.system(size:11.5,weight:.medium)).foregroundStyle(dim)
                .fixedSize(horizontal:false,vertical:true)
        }
        HStack(spacing:12){
            GaugeLabel(title:t("jobsServed"),value:String(a.answered[task] ?? 0),icon:"checkmark.circle")
                .frame(maxWidth:.infinity)
            GaugeLabel(title:t("missingService"),value:String(a.missing[task] ?? 0),icon:"clock",color:StudioPalette.amber)
                .frame(maxWidth:.infinity)
        }.padding(9).recess(10)
        let quota=works.shifts[task] ?? 100
        h.numeric("shiftQuota",quota,0...100,step:5,unit:"%"){v in s.manageDispatch{$0.shifts[task]=v}}
        if let l=scope {Divider();h.localService(l)}else{h.caption("dispatchPick")}
        h.incidents(town.accidents ?? [])
    }
    @ViewBuilder private var controls:some View {
        let a=works.statistics
        h.check("dispatchVehicles",works.enabled){v in s.manageDispatch{$0.enabled=v}}
        h.feature("showJobs",$s.dispatcher.showRuns)
        h.numeric("fieldLimit",works.detailed,0...240,step:8){v in s.manageDispatch{$0.detailed=v}}
        Divider()
        PanelRows {
            h.row("dispatchDemand","\(a.dispatched) / \(a.waiting)")
            h.row("residual","\(a.residual) g",a.residual==0 ? accent:.orange)
            h.row("refusePicked",h.value(Float(a.picked)/1e6,2)+" t")
            h.row("materialsRecovered",h.value(Float(a.recycled)/1e6,2)+" t")
            h.row("lettersDelivered",a.letters.formatted())
            h.row("rescuedPerson",a.saved.formatted())
            if let count=a.regionalResponses,count>0 {
                h.row("regionalRoadAid",h.money(Int64(count)*RoadIncident.aidFee))
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            summary
            Picker("",selection:$page) {
                Text(t("dispatchRuns")).tag(0)
                Text(t("dispatchReport")).tag(1)
            }.pickerStyle(.segmented).labelsHidden()
            if page==0 {assignments}else{controls}
        }.onChange(of:task){_,_ in page=0}
    }
}
