import SwiftUI
import simd

struct HarborPanel:View {
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private var panel:HarborControl {s.marine}
    private var fleet:Harbor {s.city.town.waterfront}
    private var tone:Color {StudioPalette.aqua}
    private var art:String {"marine-"+panel.module.rawValue}
    private func t(_ key:String)->String{s.text(key)}
    private var docks:[Wharf] {fleet.parts.filter{$0.port==panel.port && $0.kind.hull != nil}}
    private func note(_ name:String,_ color:Color=dim)->some View {
        Text(t(name)).font(.system(size:11.6,weight:.medium)).foregroundStyle(color).fixedSize(horizontal:false,vertical:true)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:4) {
                ForEach(HarborPage.allCases,id:\.self){page in
                    Button{s.harborMode(page)}label:{
                        VStack(spacing:5){
                            Image(systemName:page.icon).font(.system(size:15))
                            Text(t(page.rawValue)).font(.system(size:11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.68)
                        }.frame(maxWidth:.infinity,minHeight:47)
                    }.buttonStyle(TouchPoint(on:page==panel.page,hue:tone))
                }
            }
            if panel.page != .portSpans {portPicker}
            if let issue=s.draft.marine?.issue {note(issue,StudioPalette.coral)}
            switch panel.page {
            case .portYard:yard
            case .portRoutes:routes
            case .portAccounts:accounts
            case .portSpans:spans
            }
            if panel.active && panel.tracking==nil {
                h.chip("cancel",false){s.abortPort()}
            }
        }
    }
    private var portPicker:some View {
        let sites=s.city.town.lots.filter{$0.kind == .port}
        return HStack(spacing:7){
            ModelArt("port-regional",small:true).frame(width:45,height:35)
            if let site=s.portDistrict {
                Menu {
                    ForEach(sites,id:\.id){p in Button(t("port")+" #\(p.id)"){s.selectPort(p.id)}}
                } label:{Text(t("port")+" #\(site.id)").instrument(12)}
                .menuStyle(.borderlessButton)
                BadgeButton(symbol:"scope",title:t("inspect"),extent:29){s.harborFocus(site.center,range:367)}
            }else{note("harborPickPort",.white)}
            Spacer(minLength:1)
            BadgeButton(symbol:"plus",title:t("portAdd"),extent:29){s.chooseCivic(.site);s.chooseAsset(BuildingAsset(.port,.regional))}
        }.padding(8).recess(12)
    }
    @ViewBuilder private var yard:some View {
        if s.portDistrict==nil {
            note("startHarbor",tone)
            h.chip("portAdd",true){s.chooseCivic(.site);s.chooseAsset(BuildingAsset(.port,.regional))}
        }
        if panel.module == .oceanTerminal {
            hero("oceanTerminal",art:art,metric:"2,350 m  ·  7 × 335.7 m")
            note("automationHint",tone)
        }
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6){
            ForEach([WharfKind.oceanTerminal]+WharfKind.allCases.filter{$0 != .oceanTerminal},id:\.self){kind in
                let selected=kind==panel.module && !panel.erasing
                Button{
                    s.harborMode(.portYard,placing:true)
                    s.marine.module=kind;s.marine.bearing=0
                }label:{
                    VStack(spacing:3){
                        ZStack{
                            LightTable(tint:tone,selected:selected)
                            ModelArt("marine-"+kind.rawValue,small:true,symbol:kind.icon).equatable().padding(2).scaleEffect(1.09)
                        }.frame(height:48).clipShape(RoundedRectangle(cornerRadius:9))
                        Text(t(kind.rawValue)).font(.system(size:11.2,weight:.semibold)).foregroundStyle(selected ? swatch(0x102737):Color.white)
                            .minimumScaleFactor(0.63).lineLimit(1)
                    }.padding(3).contentShape(Rectangle())
                }.buttonStyle(TouchPoint(on:selected,hue:tone)).help(t(kind.rawValue)+"  "+h.money(kind.cost))
            }
        }
        let spec=panel.module
        HStack{Text(t(spec.rawValue)).instrument(13);Spacer();Text(h.money(spec.cost)).instrument(13).foregroundStyle(StudioPalette.amber)}
        h.row("wharfUpkeep",h.money(spec.maintenance))
        h.row("portSize",String(format:"%.1f × %.1f m",spec.size.x,spec.size.y))
        if let vessel=spec.hull {h.row("minimumSounding",h.value(vessel.minimumDepth,2)+" m",tone)}
        h.check("autoShore",panel.automatic){v in s.marine.automatic=v;s.refreshNeeded=true}
        h.numeric("portBearing",panel.bearing,-180...360,step:5,unit:"°"){v in s.marine.bearing=v;s.refreshNeeded=true}
        HStack{
            h.chip("portBuild",panel.placing){s.harborMode(.portYard,placing:!panel.placing)}
            h.chip("demolish",panel.erasing){s.harborMode(.portYard);s.marine.erasing=true}
        }
        if let dock=s.pier,dock.kind.hull != nil {h.chip("assignSailing",true){s.harborMode(.portRoutes)}}
        h.title("portTrade","fish.fill")
        note("seafoodHint")
        ForEach(SeafoodRole.allCases.filter{$0 != .fishLanding},id:\.self){role in
            h.chip(role.rawValue,panel.address==role){s.harborMode(.portYard);s.marine.address=role}
        }
    }
    private func hero(_ title:String,art:String,metric:String)->some View {
        HStack(spacing:8) {
            ZStack{LightTable(tint:tone);ModelArt(art,symbol:"ferry.fill").scaleEffect(1.12)}
                .frame(width:121,height:85).clipShape(RoundedRectangle(cornerRadius:11))
            VStack(alignment:.leading,spacing:6) {
                Text(t(title)).font(.system(size:15,weight:.bold)).lineLimit(2).minimumScaleFactor(0.76)
                Text(metric).instrument(11).foregroundStyle(tone).minimumScaleFactor(0.72)
            }
            Spacer(minLength:2)
        }.padding(7).recess(13)
    }
    @ViewBuilder private var routes:some View {
        if s.portDistrict != nil && !docks.isEmpty {
            Picker(t("portBerth"),selection:Binding(get:{s.pier?.id ?? -1},set:{id in
                s.abortPort();s.marine.berth=id;s.marine.bay=0
                if let p=s.pier {s.harborFocus(p.apron(0),range:p.slots>1 ? 1030:295)}
            })){
                ForEach(docks){item in Text(t(item.kind.rawValue)+" #\(item.id)").tag(item.id)}
            }
        }
        if let w=s.pier,let hull=w.kind.hull {
            if w.slots>1 {
                HStack(spacing:4){ForEach(0..<w.slots,id:\.self){i in
                    Button{ s.abortPort();s.marine.bay=i;s.harborFocus(w.apron(i),range:548) } label:{
                        VStack(spacing:2){
                            Text("\(i+1)").instrument(13)
                            Circle().fill(fleet.services.contains{$0.berth==w.id && $0.bay==i} ? tone:dim.opacity(0.33)).frame(width:4,height:4)
                        }.frame(maxWidth:.infinity,minHeight:32)
                    }.buttonStyle(TouchPoint(on:s.selectedDock==i,hue:tone))
                }}
            }
            let vacant=w.slots-fleet.services.filter{$0.berth==w.id}.count
            if w.slots>1 && vacant>0 && !panel.active {
                HStack{
                    h.chip("allFairways",false){s.directPortLines(w)}
                    Spacer(minLength:2)
                    Text(h.money(HarborWork.directPrice(vacant))).instrument(12).foregroundStyle(StudioPalette.amber)
                }.help(t("fairwayParallel"))
            }
            hero(hull.rawValue,art:"marine-"+hull.rawValue,metric:h.value(hull.length)+" m × "+h.value(hull.beam)+" m")
            if panel.drawing {
                note("channelHint",tone)
                h.row("routePins","\(panel.points.count) / 64")
                if let quote=s.draft.marine,quote.price>0 {h.row("sailingQuote",h.money(quote.price),StudioPalette.amber)}
                HStack{
                    h.chip("sailingDone",true){s.finishSailing()}
                    h.chip("routeBack",false){if !s.marine.points.isEmpty {s.marine.points.removeLast();s.refreshNeeded=true}}
                }
            }else if let quote=panel.proposal {
                note("reviewFairway",tone)
                h.row("sailingQuote",h.money(quote.price),StudioPalette.amber)
                if !s.city.town.unlimited && s.city.town.balance<quote.price {note("funds",StudioPalette.coral)}
                h.chip("sailingDone",true){s.finishSailing()}
            }else if let ship=s.chosenShip,let site=s.portDistrict {
                service(ship,w,site)
            }else{
                h.row("requiredDepth",h.value(hull.minimumDepth,2)+" m")
                h.row("mastHeight",h.value(hull.mast)+" m")
                note(hull.freight ? "freightRouteHelp":"fishRouteHelp")
                routeActions
            }
            if let lane=panel.proposal?.course ?? s.draft.marine?.course ?? s.chosenShip?.course {
                h.row("fairwayLength",h.value(lane.length/1000,2)+" km")
                h.row("minimumSounding",lane.depth>0 && lane.depth<999 ? h.value(lane.depth,2)+" m":"—")
                h.row("mastGap",lane.clearance<999 ? h.value(lane.clearance,1)+" m":"∞")
                h.row("portSpans",String(lane.passages.count))
            }
        }else {note("pickBerth");h.chip("portYard",true){s.harborMode(.portYard)}}
    }
    private var routeActions:some View {
        HStack{
            h.chip("surveyFairway",true){s.surveySailing()}
            h.chip(s.chosenShip==nil ? "routeStart":"routeReplace",false){s.abortPort();s.marine.drawing=true}
        }
    }
    @ViewBuilder private func service(_ ship:Sailing,_ dock:Wharf,_ site:Lot)->some View {
        let traffic=PortTraffic(port:site.id,harbor:fleet,orders:s.city.town.exchange.incoming)
        let orders=traffic.byShip[ship.id] ?? .init()
        let tracking=panel.tracking==ship.id
        let editable = !ship.atSea && ship.payload==0 && orders.bills==0
        VStack(alignment:.leading,spacing:8){
            HStack{
                Text("#\(ship.id)").instrument(13).foregroundStyle(tone)
                Text(t(ship.statusKey(orders:orders))).font(.system(size:13,weight:.semibold)).lineLimit(2)
                Spacer(minLength:3)
                Text(h.value(ship.speed*1.94384)+" "+t("seaKnots")).instrument(12)
            }
            ProgressView(value:ship.legProgress).tint(tone)
            if ship.stage == .sailingIn || ship.stage == .sailingOut {
                let left=ship.stage == .sailingIn ? ship.distance:ship.course.length-ship.distance
                h.row("seaRemaining",h.value(left,0)+" m")
            }else if ship.stage == .alongside && ship.enabled && Harbor.output(site)>0 {
                let wait=ship.departureDelay(Harbor.output(site))+(ship.hold == .gatheringCargo ? Sailing.consolidationWindow:0)-ship.elapsed
                if wait>0 {h.row(ship.hold == .gatheringCargo ? "cargoWait":"berthTimeLeft","\(Int(ceil(wait))) s")}
            }
            h.row("portPayload","\(ship.payload) / \(ship.hull.load)",tone)
            if let tip=ship.guidance(port:site,harbor:fleet,orders:orders){note(tip,StudioPalette.amber)}
            HStack{
                h.chip("locateShip",false){s.harborFocus(ship.pose(dock).point,range:max(90,ship.hull.length*1.65))}
                h.chip(tracking ? "stopShipWatch":"followShip",true){s.toggleShipWatch()}
            }
            if tracking {note("trackingHint")}
        }.padding(10).recess()
        if ship.course.blocked != nil || ship.hold == .shallowChannel {
            h.chip("resurveyFairway",true){s.resurveySailing()}
        }
        if ship.hold == .spanHold,let span=fleet.bridges.first(where:{ship.request($0,land:s.city.land).call && !$0.clear}){
            h.chip("portSpans",true){s.harborMode(.portSpans);s.marine.bridge=span.id;s.harborFocus(span.center.plane,range:183)}
        }
        h.check(ship.hull.freight ? "seaAcceptOrders":"portEnabled",ship.enabled){v in s.configureShip{$0.enabled=v}}
        if ship.hull.freight {
            h.check("backhaul",ship.backhaul){v in s.configureShip{$0.backhaul=v}}
            h.numeric("seaTarget",ship.targetPercent,0...100,step:10,unit:"%"){v in s.configureShip{$0.loadTarget=v==0 ? nil:v}}
            if ship.targetPercent>0 {note("seaTargetHelp")}
        }else{
            h.row("fishStorage","\(site.stock[.fish,default:0]) / \(fleet.coldSpace(site.id))")
            if let p=ship.course.waypoints.last {
                h.row("fishHabitat",h.percent(Harbor.habitat(p,land:s.city.land,weather:s.city.town.environment)))
                if let ground=fleet.grounds.min(by:{distance_squared($0.center,p)<distance_squared($1.center,p)}),distance(ground.center,p)<=310 {
                    h.row("fishStock","\(Int(ground.biomass))",ground.biomass<52 ? StudioPalette.amber:tone)
                }
            }
        }
        h.numeric("sailInterval",ship.interval,10...600,step:5,unit:" s"){v in s.configureShip{$0.interval=v}}
        h.row("portVoyages","\(ship.voyages)")
        h.row("hullService",h.percent(ship.condition),ship.condition<0.26 ? StudioPalette.coral:tone)
        if let tasks=ship.lifts {
            ForEach(tasks,id:\.order){task in
                HStack {
                    Text(t(task.gear)+"  #\(task.order)").instrument(11)
                    ProgressView(value:task.travel,total:ContainerLift.cycle).tint(tone).frame(width:104)
                }
            }
        }
        if orders.bills>0 {CargoBreakdown(s:s,orders:orders)}
        if editable {
            routeActions
            h.chip("removeRoute",false){s.removeSailing()}
        }else{note("routeEditHelp")}
    }
    @ViewBuilder private var spans:some View {
        note("spanHint")
        Picker(t("bridgeType"),selection:$s.marine.design) {
            ForEach(SpanDesign.allCases,id:\.self){d in Text(t(d.rawValue)).tag(d)}
        }.onChange(of:panel.design){s.refreshNeeded=true}
        h.numeric("spanLength",panel.span,20...132,step:2,unit:" m"){v in s.marine.span=v;s.refreshNeeded=true}
        if let preview=s.draft.marine,preview.price>0 {h.row("portBuild",h.money(preview.price),StudioPalette.amber)}
        HStack{
            h.chip("portConvert",panel.placing){s.harborMode(.portSpans,placing:!panel.placing)}
            h.chip("demolish",panel.erasing){s.harborMode(.portSpans);s.marine.erasing=true}
        }
        ForEach(fleet.bridges){b in
            Button{s.marine.bridge=b.id;s.harborFocus(b.center.plane,range:183)}label:{
                HStack{Text(t(b.design.rawValue)+"  #\(b.id)");Spacer();Text(t(b.state.rawValue)).foregroundStyle(tone)}.padding(9)
            }.buttonStyle(TouchPoint(on:b.id==panel.bridge,hue:tone))
            if b.id==panel.bridge {
                Picker(t("spanOrder"),selection:Binding(get:{b.order},set:{s.requestSpan($0)})){
                    ForEach(SpanRequest.allCases,id:\.self){r in Text(t(r.rawValue)).tag(r)}
                }
                ProgressView(value:b.progress).tint(tone)
                h.row("spanShips","\(b.requests)");h.row("spanRoad","\(b.waiting)");h.row("spanCycles","\(b.cycles)")
            }
        }
    }
    @ViewBuilder private var accounts:some View {
        let book=fleet.records
        if let site=s.portDistrict {HarborBoard(s:s,site:site)}
        Divider()
        h.title("allPorts","chart.bar.xaxis")
        h.row("portIncome",h.money(book.lastFees),tone)
        h.row("portCosts",h.money(book.lastUpkeep),StudioPalette.amber)
        h.row("portIncomeNet",h.money(book.fees-book.upkeep))
        h.row("landings",book.landings.formatted())
        h.row("farmHarvest",book.farmHarvest.formatted())
        h.row("spoilage",book.spoilage.formatted())
        h.row("shipsIn",book.imported.formatted())
        h.row("shipsOut",book.exported.formatted())
        h.row("railFreight",book.railFreight.formatted())
        h.row("autoBoxes",book.autoBoxes.formatted())
        h.row("hullRepairs",String(book.repairs))
    }
}
