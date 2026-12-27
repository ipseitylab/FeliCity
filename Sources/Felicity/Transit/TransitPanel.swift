import SwiftUI
import simd

struct TransitPanel:View{
    @ObservedObject var s:Studio
    var h:HUD{HUD(s:s)}
    var town:Town{s.city.town}
    var choice:TransitControl{s.transit}
    func t(_ key:String)->String{s.text(key)}
    var line:Line?{s.transitIndex.map{town.lines[$0]}}
    func fleet<T>(_ get:@escaping (LineFleet)->T,_ set:@escaping(inout LineFleet,T)->Void)->Binding<T>{
        Binding(get:{get(line?.configuration ?? LineFleet())},set:{value in
            s.transitEdit{item in
                var f=item.configuration;set(&f,value);item.fleet=f
            }
        })
    }
    func item<T>(_ property:WritableKeyPath<Line,T>,_ l:Line)->Binding<T>{
        Binding(get:{(line ?? l)[keyPath:property]},set:{v in s.transitEdit{$0[keyPath:property]=v}})
    }
    @ViewBuilder private var regionalControls:some View {
        Picker(t("railExtent"),selection:$s.transit.extent) {
            ForEach(RegionalEnd.allCases,id:\.self){Text(t($0.rawValue)).tag($0)}
        }.labelsHidden().pickerStyle(.segmented).onChange(of:choice.extent){_,_ in s.transitDesign()}
        if choice.extent != .localRail {
            if let plan=choice.proposal {
                let places=plan.route.stops.compactMap{id in
                    (town.rapid.stations[id] ?? plan.stations.first{$0.id==id})?.border.map{t($0.rawValue)}
                }
                h.row("railExtent",places.joined(separator:"  ·  "),accent)
            }else{Text(t("regionalRailHint")).font(.caption).foregroundStyle(dim)}
        }
    }
    private var metro:some View{
        VStack(alignment:.leading,spacing:9){
            HStack{
                h.chip("metroDesign",choice.edit){s.transit.edit.toggle();s.transit.anchors=[];s.transitDesign()}
                h.feature("metroView",$s.transit.draw)
            }
            if choice.edit {buildSteps}
            else {Text(t("metroHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)}
            if choice.edit {
                choices
                depotField
                if s.lineType == .subway {
                    if choice.level.underground {
                        h.slider("trackDeeper",$s.transit.depth,0...36,1)
                            .onChange(of:choice.depth){_,_ in s.transitDesign()}
                    }
                    h.intSlider("lineDesignSpeed",$s.transit.speed,25...135,5," km/h")
                        .onChange(of:choice.speed){_,_ in s.transitDesign()}
                }
                if s.lineType == .train {regionalControls}
                h.row("stops","\(choice.anchors.count) / \(s.lineType == .train ? 32-choice.extent.ends.count:32)")
                if let design=choice.proposal{
                    h.row("metroLength",h.value(design.length,0)+" m")
                    h.row("trackSlopeLabel",h.value(design.maxSlope,2)+"%")
                    if design.bend<100000 {h.row("trackMinRadius",h.value(design.bend,0)+" m")}
                    if design.cover<10000 {h.row("trackCover",h.value(design.cover)+" m")}
                    h.row("paid",h.money(design.cost),accent)
                }
                if let error=choice.problem {Text(t(error)).foregroundStyle(.orange)}
                HStack{
                    h.chip("turnBack",false){s.removeTransitPoint()}.disabled(choice.anchors.isEmpty)
                    h.chip("newLine",choice.proposal != nil){s.buildMetro()}.disabled(choice.proposal==nil)
                }
            }
        }
    }
    @ViewBuilder private var builder:some View{
        modeField
        if s.lineType.passengerRail {RailConsole(s:s)}
        if s.trackEditing {metro}
        else{
            if line==nil || !s.stops.isEmpty {buildSteps}
            if line==nil || !s.stops.isEmpty {ServiceStock(s:s,line:nil,edit:!s.lineType.passengerRail)}
            h.row("stops","\(s.stops.count) / 32")
            HStack{
                h.chip("turnBack",false){s.removeTransitPoint()}.disabled(s.stops.isEmpty && choice.relocating==nil)
                h.chip("newLine",s.stops.count>=2){s.openLine()}.disabled(s.stops.count<2 || choice.relocating != nil)
            }
        }
    }
    @ViewBuilder private func service(_ l:Line)->some View{
        ServiceStock(s:s,line:l,edit:false)
        if let key=s.city.traffic.running.first(where:{$0.line==l.id && $0.model != nil})?.driver?.id {FollowLink(s:s,id:key)}
        HStack{
            h.feature("operate",item(\.enabled,l));h.feature("express",item(\.express,l))
        }
        if let d=l.direction {Label(t(d.rawValue),systemImage:"arrow.right").font(.caption).foregroundStyle(.orange)}
        h.intSlider("units",item(\.vehicles,l),1...30,1,"")
        h.intSlider("fare",item(\.fare,l),0...2000,10," ¢")
        HStack{
            h.caption("livery");Spacer()
            ForEach([0x119983,0xd34956,0x3887d0,0xe89638,0xe4e4d5,0x9871c2],id:\.self){colour in
                Button{s.transitEdit{$0.paint=colour}}label:{
                    Circle().fill(swatch(colour)).frame(width:17,height:17)
                        .overlay(Circle().stroke(Color.white,lineWidth:l.paint==colour ? 2:0))
                }.buttonStyle(.plain)
            }
        }
        if let a=l.dispatches{
            if a.finishing==true {Label(t("finishingTrips"),systemImage:"moon.stars").foregroundStyle(.orange)}
            h.row("serviceRuns","\(a.active) / \(l.vehicles)")
            h.row("currentInterval","\(a.interval) s",accent)
            h.row("serviceLength",h.value(a.journey/60)+" min")
            h.row("trainPeak","\(a.peak) / \(l.seatCount)")
            h.row("serviceTransfers",a.changes.formatted())
            h.row("stationWait",h.value(a.meanWait)+" s")
            h.row("missedTrain",a.refused.formatted(),a.refused>0 ? .orange:.white)
        }else{Text(t("schedulePark")).foregroundStyle(.orange)}
        if let flow=l.interchange {
            h.row("railArrivals","\(flow.arrivals) / \(flow.departures)")
            h.row("regionalRevenue",h.money(flow.revenue))
            if flow.waiting>0 {h.row("railUnserved",String(flow.waiting),.orange)}
        }
        h.row("riders",l.riders.formatted())
        h.row("profit",h.money(l.profit))
    }
    @ViewBuilder private func repair(_ l:Line)->some View {
        if let i=l.firstProblem {
            Button {
                s.transit.fleetTab=1;s.transit.relocating=nil;s.selectTransitSite(i,l)
            } label:{
                Label(t("serviceInterrupted")+"  ·  "+t("stopBoard")+" \(i+1)",systemImage:"exclamationmark.triangle.fill")
                Spacer()
                Image(systemName:"location.viewfinder")
            }.buttonStyle(.plain).foregroundStyle(.orange)
        }else{
            Label(t("serviceSplit"),systemImage:"arrow.triangle.branch").foregroundStyle(.orange).font(.callout)
        }
    }
    @ViewBuilder private func station(_ l:Line)->some View{
        let sys=town.rapid
        let ix=clamp(choice.station,0,l.stops.count-1)
        let active=l.calls(sys)
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:6){
                ForEach(l.stops.indices,id:\.self){j in
                    Button{s.transit.station=j;s.transit.relocating=nil}label:{
                        Text("\(j+1)").frame(width:28,height:28)
                            .strikethrough(!active.contains(j))
                            .overlay(alignment:.topTrailing) {
                                if l.callsAt?[j].problem != nil {
                                    Image(systemName:"exclamationmark.circle.fill").font(.caption2).foregroundStyle(.orange)
                                }
                            }
                    }.buttonStyle(Press(selected:ix==j))
                }
            }
        }
        if let route=l.route,route.stops.indices.contains(ix),let station=sys.stations[route.stops[ix]] {
            if let destination=station.border {
                Label(t(destination.rawValue),systemImage:"arrow.up.right.square").foregroundStyle(accent)
                Text(t("regionalBoundaryHint")).font(.caption).foregroundStyle(dim)
            } else {
                TextField(t("stationName")+" #\(station.id)",text:Binding(get:{station.title ?? ""},set:{v in
                    s.updateMetroStation(station.id){$0.title=String(v.prefix(54))}
                })).textFieldStyle(.roundedBorder)
                h.row("trackLevel",t(station.tier.rawValue))
                h.row("platformDepth",h.value(station.center.y-station.surface)+" m")
                h.row("platformType",t(station.design.rawValue))
                if station.design == .tripleDeck {hub(station)}
                h.row("entranceCount",String(station.access.count))
                let other=town.lines.filter{r in r.id != l.id && r.route?.stops.contains{sys.stations[$0]?.concourse==station.concourse}==true}
                if !other.isEmpty{h.row("metroConnections",other.map{"#\($0.id)"}.joined(separator:"  "),accent)}
                h.feature("platformGate",Binding(get:{station.closed},set:{v in s.updateMetroStation(station.id){$0.closed=v}}))
                h.feature("stationAccessible",Binding(get:{station.elevators},set:{v in s.updateMetroStation(station.id){$0.elevators=v}}))
            }
        }
        if ix>0 && ix<l.stops.count-1 {
            h.feature("skipPlatform",fleet({$0.skipped.contains(ix)},{config,v in
                if v {config.skipped.insert(ix)}else{config.skipped.remove(ix)}
            }))
        }
        if let k=active.firstIndex(of:ix),let values=l.readings,values.indices.contains(k){
            let v=values[k]
            h.row("stopArrivals","\(v.board)  /  \(v.off)",accent)
            h.row("serviceTransfers",String(v.transfers))
            h.row("trainPeak","\(v.peak) / \(l.seatCount)")
            h.row("missedTrain",String(v.refused))
        }
        if l.mode.usesStopPost {
            if let reason=l.callsAt?[ix].problem {
                Text(t(reason.rawValue)).foregroundStyle(.orange).font(.callout)
            }
            if let post=l.callsAt?[ix],post.problem==nil,active.contains(ix) {
                let doors=post.platforms(for:l,street:s.built.streets)
                if doors.isEmpty {
                    Label(t("noStreetEntrance"),systemImage:"figure.walk").foregroundStyle(.orange).font(.callout)
                }else{
                    h.row("streetToPlatform","\(doors.count)  ·  \(Int((doors.map(\.seconds).min() ?? 0).rounded())) s")
                }
            }
            h.row("stopPosts",String(s.built.geometry.roadside.stops.filter{$0.services.contains(where:{$0.line==l.id && $0.ordinal==ix+1})}.count))
            h.chip(choice.relocating==ix ? "pickStopPost":"relocateStop",choice.relocating==ix){
                s.transit.relocating=choice.relocating==ix ? nil:ix
            }
        }
        h.chip("platformLocate",true){s.selectTransitSite(ix,l)}
        if active.contains(ix) {stationBoard(l,ix)}
    }
    private func destination(_ l:Line,_ ix:Int)->String {
        if let keys=l.route?.stops,keys.indices.contains(ix),let target=town.rapid.stations[keys[ix]] {
            if let name=target.border {return t(name.rawValue)}
            if let name=target.title,!name.isEmpty {return name}
        }
        return "#\(ix+1)"
    }
    @ViewBuilder private func stationBoard(_ l:Line,_ index:Int)->some View {
        let rows=l.board(stop:index,hour:town.hour,calendar:s.city.calendar,calls:town.calls ?? [])
        if !rows.isEmpty {
            Divider()
            HStack {h.caption("nextServices");Spacer();h.caption("nextAvailable")}
            ForEach(rows){row in
                HStack(spacing:7){
                    Text(row.time).font(.callout.monospacedDigit().weight(.semibold))
                    Image(systemName:"arrow.right").font(.caption).foregroundStyle(dim)
                    Text(destination(l,row.destination)).lineLimit(1)
                    Spacer(minLength:4)
                    Text(row.left==0 ? t("allBooked"):"\(row.left) / \(row.seats)")
                        .monospacedDigit().foregroundStyle(row.left==0 ? .orange:accent)
                }.font(.callout).help(t("stopArrivals")+"  \(row.boarded) / \(row.alighted)")
            }
        }
    }
    @ViewBuilder private func configuration(_ l:Line)->some View{
        ServiceStock(s:s,line:l)
        if l.mode.rail {
            if l.mode == .train {
                h.feature("railPeakService",fleet({$0.peakService ?? (l.body == .commuter)},{$0.peakService=$1;if $1 {$0.headway=nil}}))
                if l.configuration.peakService ?? (l.body == .commuter) {Text(t("railPeakHint")).font(.caption).foregroundStyle(dim)}
            }
            h.intSlider("trainSize",fleet({$0.consist ?? l.body.cars},{$0.consist=$1;$0.seats=nil}),1...12,1,"")
        }
        if l.ratedCapacity>0 {
            h.row("ratedCapacity","\(l.seatCount) / \(l.ratedCapacity)")
            if l.ratedCapacity>1 {
                h.intSlider("serviceCapacity",fleet({min($0.seats ?? l.ratedCapacity,l.ratedCapacity)},{$0.seats=($1>=l.ratedCapacity ? nil:$1)}),1...Float(l.ratedCapacity),1,"")
            }
            if let run=s.city.traffic.running.first(where:{$0.line==l.id && $0.driver?.departure != nil}),
               let d=run.driver,let departure=d.departure {
                h.row("onBoardNow","#\(d.id)  ·  \(d.riders) / \(departure.limit)")
            }
        }
        h.intSlider("trainMaintenance",fleet({$0.maintenance},{$0.maintenance=$1}),50...150,5)
        h.intSlider("scheduleGoal",fleet({$0.headway ?? 0},{$0.headway=$1;if $1>0 {$0.peakService=false}}),0...1200,15," s")
        h.intSlider("serviceOffset",fleet({$0.offset ?? 0},{$0.offset=$1}),0...900,5," s")
        h.intSlider("serviceDwell",fleet({$0.dwell},{$0.dwell=$1}),4...150,1," s")
        h.intSlider("openHour",fleet({$0.first ?? 0},{$0.first=$1}),0...23,1,":00")
        h.intSlider("closeHour",fleet({$0.last ?? 0},{$0.last=$1}),0...23,1,":00")
        Text(t("dailyContinuous")).font(.caption).foregroundStyle(dim)
        if let route=l.route,let yard=town.metro?.yards[route.yard]{
            h.row("trainYard","#\(yard.id)")
            h.row("depotRail","\(yard.tracks)  ·  \(yard.spaces)")
            h.feature("metroYardClosed",Binding(get:{yard.active},set:{value in
                s.city.town.metro?.yards[yard.id]?.active=value;s.city.town.prepareTransit();s.version+=1;s.dirty=true
            }))
            h.intSlider("metroDepotBudget",Binding(get:{yard.service},set:{value in
                s.city.town.metro?.yards[yard.id]?.service=value;s.city.town.prepareTransit();s.version+=1;s.dirty=true
            }),50...150,5)
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:11){
            BikeShortcut(s:s)
            builder
            if let l=line{
                Divider()
                HStack{
                    Circle().fill(swatch(l.paint)).frame(width:11,height:11)
                    ChoiceField(s,t("serviceDiagram"),selection:Binding(get:{l.id},set:{id in
                        if l.mode.passengerRail,let v=town.lines.first(where:{$0.id==id}) {
                            s.chooseRail(v.mode == .subway ? .railMetro:v.body.railFamily == .railHigh ? .railHigh:.railConventional,select:v)
                        }else{s.transit.selected=id;s.transit.station=0;s.transit.relocating=nil}
                    }),choices:self.town.lines.filter{$0.mode==l.mode}.map(\.id),card:s.lineCard)
                    h.icon("erase","trash"){s.rerouteNewLine()}
                }
                TextField(t("serviceName"),text:Binding(get:{l.name ?? ""},set:{value in
                    s.transitEdit{$0.name=value.isEmpty ? nil:String(value.prefix(54))}
                })).textFieldStyle(.roundedBorder)
                Picker("",selection:$s.transit.fleetTab){
                    Text(t("serviceStatus")).tag(0);Text(t("stopBoard")).tag(1);Text(t("trainControl")).tag(2)
                }.labelsHidden().pickerStyle(.segmented)
                if !l.intact {repair(l)}
                if choice.fleetTab==0 {service(l)}
                if choice.fleetTab==1 {station(l)}
                if choice.fleetTab==2 {configuration(l)}
            }
        }
    }
}
extension TransitPanel {
    @ViewBuilder private var choices:some View{
        let express=s.lineType == .train
        Picker(t("trackLevel"),selection:$s.transit.level){
            ForEach(RailLevel.allCases.filter{!express || !$0.underground},id:\.self){level in Text(t(level.rawValue)).tag(level)}
        }.pickerStyle(.segmented).labelsHidden()
        .onChange(of:choice.level){_,v in
            if !v.underground && choice.kind == .tripleDeck {s.transit.kind = .glassHall}
        }
        if express {
            h.row("lineDesignSpeed",String(choice.expressSpeed)+" km/h",StudioPalette.aqua)
            if let design=choice.proposal,let slowest=design.tracks.map(\.designSpeed).min(){
                h.row("railTrackLimit",String(slowest)+" km/h",slowest<choice.expressSpeed ? .orange:.white)
            }
        }else{
            ChoiceField(s,t("platformType"),selection:$s.transit.kind,choices:PlatformType.allCases.filter{$0.metro && (self.choice.level.underground || $0 != .tripleDeck)},card:platformCard)
            if choice.kind == .tripleDeck {
                Label(t("hubDesign"),systemImage:"square.3.layers.3d").font(.caption).foregroundStyle(accent)
            }
            if choice.level.underground && town.rapid.stations.values.contains(where:{$0.design == .tripleDeck}) {
                Picker(t("hubPlatform"),selection:$s.transit.pair) {
                    Text(t("hubVacant")).tag(Int?.none)
                    ForEach(0...2,id:\.self){j in Text("\(2*j+1) ⇄ \(2*j+2)").tag(Optional(j))}
                }
            }
            if let a=choice.anchors.last,a.design == .tripleDeck {
                let floor=a.station.flatMap{town.rapid.stations[$0]?.levelIndex} ?? 0
                h.row("hubTarget","\(2*floor+1) ⇄ \(2*floor+2)",accent)
            }
        }
    }
    private func hub(_ station:RailStation)->some View {
        VStack(alignment:.leading,spacing:5){
            ForEach(town.rapid.platforms(in:station),id:\.id){p in
                let index=p.levelIndex ?? 0
                let runs=town.lines.filter{$0.route?.stops.contains(p.id)==true}
                Button{
                    if let line=runs.first,let k=line.route?.stops.firstIndex(of:p.id) {
                        s.transit.selected=line.id;s.transit.station=k
                    }else{
                        s.transit.edit=true;s.transit.pair=index
                        s.metroPoint(p.center.plane)
                    }
                }label:{
                    HStack(spacing:7) {
                        RoundedRectangle(cornerRadius:2).fill(runs.first.map{swatch($0.paint)} ?? dim).frame(width:5,height:22)
                        Text("\(index*2+1) ⇄ \(index*2+2)").bold()
                        Text(h.value(p.center.y-p.surface,0)+" m").monospacedDigit()
                        Spacer()
                        Text(p.closed ? t("platformGate"):runs.isEmpty ? t("hubLink"):runs.map{"#\($0.id)"}.joined(separator:" · "))
                        Image(systemName:runs.isEmpty ? "plus":"arrow.right")
                    }.font(.system(size:11)).padding(.horizontal,8).frame(minHeight:30)
                }.buttonStyle(Press(selected:p.id==station.id))
            }
        }
    }
}
