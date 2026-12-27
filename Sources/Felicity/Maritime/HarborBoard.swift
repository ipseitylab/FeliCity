import SwiftUI

struct HarborBoard:View {
    @ObservedObject var s:Studio
    let site:Lot
    private var h:HUD {HUD(s:s)}
    private var fleet:Harbor {s.city.town.waterfront}
    private var tone:Color {StudioPalette.aqua}

    var body:some View {
        let traffic=PortTraffic(port:site.id,harbor:fleet,orders:s.city.town.exchange.incoming)
        let slots=fleet.parts.filter{$0.port==site.id && $0.kind.hull != nil}.reduce(0){$0+$1.slots}
        let efficiency=Harbor.output(site)
        VStack(spacing:7) {
            h.row("portCrew","\(site.workers) / \(site.jobs)")
            h.row("portEfficiency",h.percent(efficiency),efficiency>0 ? tone:StudioPalette.coral)
            h.row("activeBerths","\(traffic.ships.count) / \(slots)")
            if site.seafood == .fishLanding {
                h.row("fishStorage","\(site.stock[.fish,default:0]) / \(fleet.coldSpace(site.id))")
            }
            if let gate=s.city.town.gateways?.first(where:{$0.mode == .seaLane && $0.terminal==site.id}) {
                h.row("seaBookings","\(gate.lastIn) / \(gate.lastOut)")
                if gate.limit==0 || (!gate.inbound && !gate.export) {
                    h.chip("seaGateClosed",false){s.changeManagement(6)}
                }
            }
        }.padding(10).recess()
        if !traffic.ships.isEmpty {
            HStack {
                h.title("portFleet","ferry.fill")
                Text(s.text("shipsAtSea")+"  \(traffic.ships.filter(\.atSea).count)").instrument(11).foregroundStyle(tone)
            }
            VStack(spacing:5) {
                ForEach(traffic.ships){ship in
                    vesselRow(ship,orders:traffic.byShip[ship.id] ?? .init())
                }
            }
            if traffic.total.bills>0 {CargoBreakdown(s:s,orders:traffic.total)}
        }
        if traffic.ships.count<slots {
            h.chip("assignVacancy",true){
                guard let dock=fleet.parts.first(where:{w in
                    w.port==site.id && w.kind.hull != nil && traffic.ships.filter{$0.berth==w.id}.count<w.slots
                }) else{return}
                let bay=(0..<dock.slots).first{i in !traffic.ships.contains{$0.berth==dock.id && $0.bay==i}} ?? 0
                s.marine.berth=dock.id;s.marine.bay=bay;s.harborMode(.portRoutes)
                s.harborFocus(dock.start(bay),range:dock.slots>1 ? 980:355)
            }
        }else if slots==0 {h.chip("portYard",true){s.harborMode(.portYard)}}
    }

    private func vesselRow(_ ship:Sailing,orders:PortTraffic.Manifest)->some View {
        let state=ship.statusKey(orders:orders)
        let color=ship.hold==nil || ship.hold == .terminalWorking ? tone:StudioPalette.amber
        return Button{s.inspectShip(ship,locate:true)}label:{
            HStack(spacing:9){
                ModelArt("marine-"+ship.hull.rawValue,small:true,symbol:"ferry.fill").frame(width:48,height:36)
                VStack(alignment:.leading,spacing:3){
                    HStack{
                        Text("#\(ship.id)  "+s.text(ship.hull.rawValue)).instrument(11.5)
                        Spacer(minLength:2)
                        Text("\(ship.payload) / \(ship.hull.load)").instrument(11)
                    }
                    HStack{
                        Text(s.text(state)).instrument(11).foregroundStyle(color)
                        Spacer(minLength:2)
                        if orders.bills>0 {Text(s.text("seaBills")+" \(orders.bills)").instrument(10.5).foregroundStyle(dim)}
                    }
                }
                Image(systemName:"chevron.right").font(.system(size:10)).foregroundStyle(dim)
            }.padding(.horizontal,8).padding(.vertical,5).contentShape(Rectangle())
        }.buttonStyle(TouchPoint()).help(s.text("locateShip"))
    }
}

struct CargoBreakdown:View {
    @ObservedObject var s:Studio
    let orders:PortTraffic.Manifest
    private var h:HUD {HUD(s:s)}
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            HStack{
                h.title("shipmentBook","shippingbox.fill")
                Text("\(orders.bills)").instrument(13).foregroundStyle(StudioPalette.aqua)
            }
            ForEach(SeaCustody.allCases,id:\.self){stage in
                if let units=orders.units[stage] {h.row(stage.rawValue,units.formatted())}
            }
            DisclosureGroup(s.text("seaProducts")){
                ForEach(Product.allCases,id:\.self){item in
                    if let units=orders.products[item] {h.row(item.rawValue,units.formatted())}
                }
            }.font(.system(size:12))
        }.padding(10).recess()
    }
}
