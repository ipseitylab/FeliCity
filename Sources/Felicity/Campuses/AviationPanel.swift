import SwiftUI

extension CampusPanel {
    @ViewBuilder func pavement(_ c:Campus)->some View {
        if let field=c.flights {
            separator("airsidePlan","point.topleft.down.to.point.bottomright.curvepath")
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:2),spacing:5){
                ForEach(AirsideKind.allCases,id:\.self){type in
                    h.chip(type.rawValue,!choice.removeStrip && choice.strip==type){
                        s.campus.strip=type;s.campus.removeStrip=false;s.campus.outline=[]
                        s.draft=Draft();s.message=""
                    }
                }
            }
            note(choice.strip.stand ? "standTip":"stripTip")
            let bounds=choice.strip.length
            h.row("airsideLength","\(Int(bounds.lowerBound)) – \(Int(bounds.upperBound)) m")
            if !choice.outline.isEmpty {h.chip("turnBack",true){s.undoCampusPoint()}}
            else {h.chip("liftStrip",choice.removeStrip){s.campus.removeStrip.toggle();s.message=""}}
            h.row("longestStrip",h.value(field.longest,0)+" m")
            h.row("connectedStands","\(field.board.count) / \(field.stands.count)",field.board.isEmpty ? .orange:tone)
            h.row("serviceRunways","\(Set(field.board.map(\.strip)).count) / \(field.pavements.filter{$0.kind == .runwayStrip}.count)")
            airportApproach(c)
            note("taxiTip")
            airChecklist(field)
        }
    }
    func airChecklist(_ hub:Airfield)->some View {
        let items:[(String,Bool)]=[("airControl",hub.tower),("hangarBay",hub.hangar),("passengerTerminal",hub.passenger != nil),
                                   ("cargoTerminal",hub.cargo != nil),("railLink",hub.integrated),("layoverHotel",hub.hotel)]
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:2),alignment:.leading,spacing:7) {
            ForEach(items,id:\.0){item in
                Label(t(item.0),systemImage:item.1 ? "checkmark.circle.fill":"circle.dashed")
                    .instrument(11.6).lineLimit(1).minimumScaleFactor(0.73).foregroundStyle(item.1 ? tone:dim)
            }
        }.padding(11).recess(12)
    }
    func flightValue<T>(_ route:AirService,_ key:WritableKeyPath<AirService,T>)->Binding<T>{
        Binding(get:{route[keyPath:key]},set:{value in s.updateFlight(route.id){$0[keyPath:key]=value}})
    }
    @ViewBuilder func airline(_ c:Campus,_ hub:Airfield)->some View {
        HStack{
            GaugeLabel(title:t("airPassengers"),value:hub.passengers.formatted(),icon:"person.2",color:tone)
            Spacer()
            GaugeLabel(title:t("loadedFreight"),value:cargoWeight(hub.freight),icon:"shippingbox",color:StudioPalette.amber)
            Spacer()
            GaugeLabel(title:t("departures"),value:hub.movements.formatted(),icon:"airplane.departure",color:accent)
        }.padding(10).recess(12)
        Picker(t("airlineBoard"),selection:$s.campus.airPage) {
            ForEach(AirportSection.allCases,id:\.self){page in Text(t(page.rawValue)).tag(page)}
        }.pickerStyle(.segmented).labelsHidden()
        switch choice.airPage {
        case .flightControls:serviceControls(hub)
        case .aircraftLibrary:aircraftChooser(hub)
        case .terminalFlow:airportMovements(hub)
        }
    }
    @ViewBuilder private func serviceControls(_ hub:Airfield)->some View {
        if let r=hub.carriers.first(where:{$0.id==choice.carrier}) ?? hub.carriers.first {
            Picker(t("serviceDiagram"),selection:Binding(get:{r.id},set:{s.campus.carrier=$0})){
                ForEach(hub.carriers){u in Text("#\(u.id)   "+u.name).tag(u.id)}
            }
            aircraftProfile(r.type,in:hub)
            TextField(t("routeTitle"),text:Binding(get:{r.name},set:{v in
                s.updateFlight(r.id){$0.name=String(v.prefix(35))}
            })).textFieldStyle(.roundedBorder)
            HStack{
                h.feature("operate",flightValue(r,\.enabled))
                Spacer()
                ForEach([0x15887e,0xd66a28,0x214e94,0xc94550,0x735691,0x468fbd],id:\.self){color in
                    Button{s.updateFlight(r.id){$0.paint=color}}label:{
                        Circle().fill(swatch(color)).frame(width:17,height:17)
                            .overlay(Circle().stroke(Color.white,lineWidth:r.paint==color ? 2:0))
                    }.buttonStyle(.plain)
                }
            }
            airLink(r,hub)
            h.intSlider("flightDistance",flightValue(r,\.sector),80...10500,10," km")
            h.intSlider("units",flightValue(r,\.fleet),1...24,1,"")
            h.intSlider("airRotation",flightValue(r,\.interval),2...48,1," h")
            h.intSlider(r.type.cargo ? "cargoFare":"fare",flightValue(r,\.price),0...95000,25," ¢")
            if r.type.cargo {
                let n=town.exchange.incoming.reduce(0){total,f in
                    guard let w=f.air,w.line==r.id,w.terminal==hub.assignedTerminal(r),w.stage == .overseas || w.stage == .exportShed else{return total}
                    return total+f.amount
                }
                h.row("inBond",cargoWeight(n))
                h.row("lastDeparture","↗ "+cargoWeight(r.lastOut ?? 0)+"   ↘ "+cargoWeight(r.lastIn ?? 0))
            }else{
                h.row("boardingNow","\(r.queued) + \(r.reserved)")
                h.row("lastDeparture","↗ \(r.lastOut ?? r.mostRecent) / \(r.type.capacity)   ↘ \(r.lastIn ?? 0)")
            }
            h.row("airSales",h.money(r.sales));h.row("airCost",h.money(r.expenses))
            h.row("profit",h.money(r.profit),r.profit>=0 ? accent:.orange)
            h.row("flightDisruption","\(r.missed)  ·  \(hub.cancelled)")
        }else{note("airlineIntro");h.chip("aircraftLibrary",true){s.campus.airPage = .aircraftLibrary};airChecklist(hub)}
    }
}
