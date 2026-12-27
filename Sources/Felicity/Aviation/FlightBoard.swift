import SwiftUI
import FelicityContracts

enum AirportSection:String,CaseIterable {
    case flightControls,aircraftLibrary,terminalFlow
}
extension Studio {
    func connectAirGate(_ site:Int) {
        guard !busy,let l=city.town.lots.first(where:{$0.id==site}),l.road>0,
              let ref=l.wing,ref.unit == .cargoTerminal || ref.unit.headhouse else{return}
        var routes=city.town.gateways ?? []
        var connection:Int?
        if let index=routes.firstIndex(where:{$0.terminal==site && $0.mode == .airCorridor}) {
            routes[index].enabled=true;routes[index].road=l.road
            if routes[index].capacity==0 {routes[index].capacity=100}
            connection=routes[index].id
        }else{
            let id=(routes.map(\.id).max() ?? 0)+1
            guard routes.count<128,id<=1_000_000_000 else{toast("capacity");return}
            routes.append(.init(id:id,mode:.airCorridor,road:l.road,far:true,terminal:site))
            connection=id
        }
        city.town.gateways=routes;dirty=true;version+=1
        if let line=campus.carrier {updateFlight(line){$0.corridor=connection}}
    }
}
extension CampusPanel {
    func cargoWeight(_ units:Int)->String {h.value(Float(units)/20,2)+" t"}
    func aircraftProfile(_ type:Airliner,in hub:Airfield)->some View {
        let freight=type.cargo
        let hue=freight ? StudioPalette.amber:tone
        let allowed=hub.board.contains{hub.fits(type,$0)}
        return VStack(alignment:.leading,spacing:6){
            HStack(spacing:8){
                ModelArt(type.model,.civicTransit).frame(width:110,height:72)
                    .background{LightTable(tint:hue)}.clipShape(RoundedRectangle(cornerRadius:9))
                VStack(alignment:.leading,spacing:4){
                    Text(t(type.rawValue)).instrument(12.4,weight:.bold).lineLimit(2).minimumScaleFactor(0.85)
                    Label(freight ? cargoWeight(type.capacity):"\(type.capacity) "+t("cabinSeats"),
                          systemImage:freight ? "shippingbox.fill":"person.2.fill")
                    Text("\(Int(type.spec.range)) km · "+t("jetSpan")+" "+h.value(type.spec.span)+" m")
                        .foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.82)
                }.instrument(11.5)
                Spacer(minLength:0)
            }
            HStack(spacing:6) {
                Image(systemName:allowed ? "checkmark.seal.fill":"exclamationmark.triangle.fill")
                Text(t("airstripNeeded")+" \(Int(type.runway)) m")
                Spacer(minLength:3)
                Text(t("gateMinimum")+" \(Int(ceil(type.requiredWidth))) × \(Int(ceil(type.requiredDepth))) m")
            }.instrument(11.4).lineLimit(1).minimumScaleFactor(0.77).foregroundStyle(allowed ? tone:.orange)
        }.padding(9).recess(11)
    }

    func aircraftChooser(_ hub:Airfield)->some View {
        VStack(alignment:.leading,spacing:9){
            aircraftProfile(choice.aircraft,in:hub)
            h.chip("addFlight",true){s.newAirline(choice.aircraft)}
            ForEach([false,true],id:\.self){cargo in
                separator(cargo ? "cargoAircraft":"passengerAircraft",cargo ? "shippingbox.fill":"airplane")
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:7){
                    ForEach(Airliner.allCases.filter{$0.cargo==cargo},id:\.self){type in
                        let active=choice.aircraft==type
                        Button {s.campus.aircraft=type} label:{
                            VStack(alignment:.leading,spacing:3) {
                                ModelArt(type.model,.civicTransit,small:true)
                                    .frame(maxWidth:.infinity,minHeight:62,maxHeight:76)
                                Text(t(type.rawValue)).lineLimit(1).minimumScaleFactor(0.69)
                                    .instrument(11.5,weight:.semibold).padding(.horizontal,6).padding(.bottom,5)
                            }.background{LightTable(tint:tone,selected:active)}
                                .clipShape(RoundedRectangle(cornerRadius:9))
                                .overlay(RoundedRectangle(cornerRadius:9).stroke(active ? accent:.white.opacity(0.13),lineWidth:active ? 1.7:1))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
extension CampusPanel {
    func airportMovements(_ hub:Airfield)->some View {
        let m=hub.migration ?? AirMigration()
        let flights=hub.aircraft
        return VStack(alignment:.leading,spacing:8) {
            if let metrics=hub.counters {airportCapacity(hub,metrics)}
            separator("airportMigration","person.2.badge.gearshape.fill")
            h.row("leasesFromFlights","\(m.immigrated.formatted())",tone)
            h.row("airEmigration","\(m.emigrated.formatted())",accent)
            h.row("pendingAirLeases","\(m.waiting)  ·  \(hub.incomingReservations-m.waiting)")
            h.row("outboundDesk","\(m.queue.count)  ·  \(m.alternate)")
            h.row("continuingTravel","\(m.transferred)")
            note("arrivalPolicy")
            separator("freightDesk","shippingbox.fill")
            h.row("liftedOut",cargoWeight(hub.forwarded ?? 0),StudioPalette.amber)
            h.row("unloadedIn",cargoWeight(hub.received ?? 0),tone)
            h.row("inBond",cargoWeight(hub.loading))
            separator("flightMonitor","clock")
            if flights.isEmpty {note("idleApron")}
            ForEach(flights.indices,id:\.self){i in
                let flight=flights[i]
                let line=hub.carriers.first{$0.id==flight.carrier}
                let time=Float(s.city.traffic.simulationTime-flight.began)
                let end=flight.times.last ?? 0
                let phase=time<=end ? "flightDeparting":time<=end+flight.turn ? "airTurnaround":"flightApproaching"
                HStack{
                    ModelArt(flight.type.model,.civicTransit,small:true).frame(width:84,height:55)
                    VStack(alignment:.leading,spacing:3){
                        Text((line?.name ?? "")+"   ·   "+t(phase)).instrument(11.8,weight:.semibold)
                        if let f=flight.load {
                            Text("↗ "+cargoWeight(f.outgoing)+"    ↘ "+cargoWeight(f.incoming))
                        }else if let seats=flight.cabin {
                            Text("↗ \(seats.outbound)    ↘ \(seats.arriving) "+t("airApplicants"))
                        }
                        Text(t("standNumber")+" \(flight.ground.stand)   ·   \(Int(max(0,flight.length-time))) s")
                            .foregroundStyle(dim)
                    }.lineLimit(1).minimumScaleFactor(0.78).instrument(11.5)
                    Spacer(minLength:0)
                }.padding(7).recess(10)
            }
            airChecklist(hub)
        }
    }
    func airportCapacity(_ hub:Airfield,_ report:AirfieldCounters)->some View {
        VStack(alignment:.leading,spacing:7){
            separator("airfieldWindow","airplane.departure")
            h.row("deskThroughput","\(report.boarded) / \(report.seats)",tone)
            h.row("runwayFlow","\(report.runwayUse.count) / \(Set(hub.board.map(\.strip)).count)")
            h.row("blockedFlights","\(report.blocked)",report.blocked>0 ? StudioPalette.amber:tone)
            h.row("remoteStand","\(report.remote)")
            if !report.terminals.isEmpty {
                ForEach(report.terminals.keys.sorted(),id:\.self){key in
                    let used=report.checked[key,default:0],limit=report.terminals[key,default:0]
                    HStack(spacing:8){
                        Button("T\(key)"){
                            if let lot=town.lots.first(where:{$0.id==key}) {s.jumpTo(lot.center,range:365)}
                        }.buttonStyle(.plain).foregroundStyle(tone)
                        Image(systemName:report.transfers.contains(key) ? "bus.fill":"car.fill")
                            .foregroundStyle(report.transfers.contains(key) ? tone:dim)
                            .help(t("checkInLink"))
                        ProgressView(value:Double(used),total:Double(max(1,limit))).tint(tone)
                        Text("\(used) / \(limit)").monospacedDigit()
                    }.instrument(11.5)
                }
            }
        }.padding(9).recess(12)
    }
    @ViewBuilder func airLink(_ r:AirService,_ hub:Airfield)->some View{
        let gate=hub.assignedTerminal(r)
        if r.type.cargo,hub.cargoSites.count>1 || r.terminalID != nil {
            let held=town.exchange.incoming.contains{load in
                guard let w=load.air else{return false}
                return w.line==r.id && w.terminal==gate && w.stage != .delivered && w.stage != .arrivals
            }
            Picker(t("cargoTerminal"),selection:Binding<Int?>(get:{r.terminalID},set:{key in
                s.updateFlight(r.id){$0.terminalID=key;$0.corridor=nil}
            })){
                Text(t("autoDesk")+(gate.map{" · C\($0)"} ?? "")).tag(Int?.none)
                ForEach(hub.cargoSites.sorted(),id:\.self){id in
                    Text("C\(id)").tag(Optional(id))
                }
                if let id=r.terminalID,!hub.cargoSites.contains(id){Text("C\(id) · —").tag(Optional(id))}
            }.disabled(held)
            if held {note("cargoChangeHold",StudioPalette.amber)}
        }
        if !r.type.cargo,let desks=hub.counters?.terminals,desks.count>1 || r.terminalID != nil {
            Picker(t("checkInHall"),selection:Binding<Int?>(get:{r.terminalID},set:{key in
                s.updateFlight(r.id){$0.terminalID=key;$0.corridor=nil}
            })){
                Text(t("autoDesk")+(gate.map{" · T\($0)"} ?? "")).tag(Int?.none)
                ForEach(desks.keys.sorted(),id:\.self){id in
                    Text("T\(id) · \(hub.counters?.checked[id] ?? 0) / \(desks[id] ?? 0)").tag(Optional(id))
                }
                if let id=r.terminalID,desks[id]==nil {Text("T\(id) · —").tag(Optional(id))}
            }
        }
        let corridors=(town.gateways ?? []).filter{$0.mode == .airCorridor && $0.terminal==gate && gate != nil}
        if let site=gate,!(corridors.contains{$0.enabled && $0.limit>0}) {
            h.chip("openAirportLink",true){s.connectAirGate(site)}
        }
        if !corridors.isEmpty || r.corridor != nil {
            Picker(t("airRoute"),selection:flightValue(r,\.corridor)){
                Text(t("automaticAirway")).tag(Int?.none)
                ForEach(corridors,id:\.id){port in Text("#\(port.id)  "+t(port.mode.rawValue)).tag(Optional(port.id))}
                if let route=r.corridor,!corridors.contains(where:{$0.id==route}){
                    Text("#\(route)  "+t("unknownAirway")).tag(Optional(route))
                }
            }
        }
        if let issue=hub.issue(r) {note(issue,StudioPalette.amber)}
        if r.type.cargo && !corridors.contains(where:{$0.enabled && $0.limit>0}) {note("cargoGateway",StudioPalette.amber)}
        if let ref=r.corridor,!corridors.contains(where:{$0.id==ref && $0.enabled && $0.limit>0}) {note("unknownAirway",StudioPalette.amber)}
    }
}
