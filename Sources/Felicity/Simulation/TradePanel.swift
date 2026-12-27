import Foundation
import simd
import SwiftUI
import FelicityContracts

enum TradeSection:String,CaseIterable,Sendable {case quotations,cityLimits,subsidies,shipmentBook}
struct TradeSelection:Sendable {
    var section:TradeSection = .quotations
    var product:Product = .food
    var external:ExternalMode = .highwayGate
    var gateway:Int?
    var job:Int?
    var startingPoint:V2?
    var issuer=0
    var browseOrder=0
    var principal=100_000
}
extension Town {
    var creditGrade:Int {
        if unlimited{return 6}
        let ratio=Double(debt)/Double(max(1,revenue))
        let margin=Double(revenue-expenses)/Double(max(100_000,revenue))
        let liquid=Double(balance)/Double(max(100_000,expenses))
        return clamp(Int((2.7+clamp(margin,-1,1)*2+clamp(liquid/9,-2,2)-ratio/8).rounded()),0,6)
    }
    var creditTerms:Int { [1360,1060,902,732,565,449,354][creditGrade] }
    var creditLimit:Int64 {min(1_000_000_000_000,max(10_000_000,revenue*Int64(8+creditGrade*5)))}
}
extension Studio {
    func changeFiscal(_ body:(inout FiscalPolicy)->Void){
        var next=city.town.fiscalPolicy ?? FiscalPolicy();body(&next)
        guard next.valid else{return}
        city.town.fiscalPolicy=next;city.town.recordOutlook(built.streets);dirty=true;version+=1
    }
    func changeBoundary(_ body:(inout OutsideLink)->Void) {
        guard var list=city.town.gateways,let k=list.firstIndex(where:{$0.id==merchants.gateway}) else{return}
        body(&list[k]);guard list[k].valid else{return}
        city.town.gateways=list;dirty=true;version+=1
    }
    func removeTradeGate(_ id:Int) {
        if let g=city.town.gateways?.first(where:{$0.id==id}),g.railGate != nil ||
            (g.mode == .highwayGate && city.plan.roads.contains(where:{$0.id==g.road && $0.border != nil})) {
            toast("protectedGate");return
        }
        guard city.town.gateways?.first(where:{$0.id==id})?.quayManaged != true,
              !city.town.exchange.incoming.contains(where:{$0.port==id && ($0.sea != nil || $0.air != nil)}) else{toast("berthBusy");return}
        if city.town.treaties != nil {city.town.treaties=city.town.utilityContract}
        city.town.gateways?.removeAll{$0.id==id}
        if merchants.gateway==id {merchants.gateway=nil}
        dirty=true;version+=1
    }
    func selectBusiness(_ p:V2) {
        guard let i=city.town.lot(at:p,range:32) else{toast("noLot");return}
        let l=city.town.lots[i]
        siteID=l.id;trip=nil;merchants.product=l.product
        merchants.browseOrder=0;merchants.job=nil
        merchants.section = .shipmentBook
    }
    func tradePick(_ p:V2) {
        guard merchants.section == .cityLimits else{selectBusiness(p);return}
        guard city.land.territory.allows(p),let hit=city.plan.nearest(p,limit:66),
            let r=city.plan.roads.first(where:{$0.id==hit.road}),let first=r.path.first,let last=r.path.last else{toast("gateHint");return}
        let mode=merchants.external
        if (mode == .passengerRail || mode == .freightTerminal) != (r.section.kind == .rail) {
            toast("gateRail");return
        }
        let far=distance(first.plane,p)>distance(last.plane,p)
        if min(distance(first.plane,p),distance(last.plane,p))>95 && (mode == .highwayGate || mode == .passengerRail) {
            toast("gateHint");return
        }
        let relevant:[Use]
        switch mode {
        case .airCorridor:relevant=[.airport]
        case .seaLane:relevant=[.port]
        case .freightTerminal:relevant=[.port,.warehouse,.station]
        default:relevant=[]
        }
        let site=city.town.lots.filter{l in
            let suitable=mode == .airCorridor && l.wing != nil ? l.wing?.unit == .cargoTerminal || l.wing?.unit.headhouse == true:relevant.contains(l.kind)
            return suitable && distance(l.center,p)<265
        }
            .min{distance_squared($0.center,p)<distance_squared($1.center,p)}
        if !relevant.isEmpty && site==nil {toast("gateFacility");return}
        var list=city.town.gateways ?? []
        if mode == .seaLane,let existing=list.first(where:{$0.mode==mode && $0.terminal==site?.id}) {
            merchants.gateway=existing.id;return
        }
        if let similar=list.first(where:{$0.mode==mode && $0.road==r.id && $0.far==far && $0.terminal==site?.id}){
            merchants.gateway=similar.id;return
        }
        guard list.count<128 else{toast("capacity");return}
        let id=(list.map(\.id).max() ?? 0)+1
        let addition=OutsideLink(id:id,mode:mode,road:r.id,far:far,terminal:site?.id)
        if city.town.treaties != nil {city.town.treaties=city.town.utilityContract}
        list.append(addition);city.town.gateways=list
        merchants.gateway=id;roadID=r.id;dirty=true;version+=1
    }
    func highlightCargo(_ manifest:Shipment) {
        merchants.job=manifest.serial
        let graph=built.streets
        if let vehicle=manifest.vehicle,let m=city.traffic.running.first(where:{$0.driver?.id==vehicle}) {
            trip=Journey(points:m.route,roads:m.alignment,seconds:(m.length-m.distance)/max(1,m.rate))
            jumpTo(m.position.plane,range:140)
        }else if let route=manifest.journey,!route.corridors.isEmpty {
            var points=[V3]()
            func end(_ id:Int)->V3? {
                if let l=city.town.lots.first(where:{$0.id==id}),let n=graph.address(l) {return graph.nodes[n].xyz}
                guard let gate=city.town.gateways?.first(where:{$0.id==manifest.port}),let n=gate.node(graph) else{return nil}
                return graph.nodes[n].xyz
            }
            if let first=end(manifest.source){points.append(first)}
            for index in route.corridors where graph.lanes.centroids.indices.contains(Int(index)) {
                let p=graph.lanes.centroids[Int(index)]
                points.append(xyz(p,city.land.h(p)+1))
            }
            if let last=end(manifest.destination) {points.append(last)}
            trip=Journey(points:points,roads:route.roads(graph),seconds:route.seconds)
            if !points.isEmpty{jumpTo(points[points.count/2].plane,range:clamp(Float(route.metres)*0.87,180,2900))}
        }else{trip=nil;toast(manifest.item.digital ? "digitalDelivery":"noRoute")}
    }
}

extension HUD {
    func customs<T>(_ path:WritableKeyPath<FreightPolicy,T>)->Binding<T>{
        Binding(get:{town.exchange.customs[keyPath:path]},set:{v in
            var c=town.exchange.customs;c[keyPath:path]=v
            if c.valid {s.city.town.exchange.ramp=c;s.version+=1;s.dirty=true}
        })
    }
    @ViewBuilder func accountDetail(_ l:Lot,_ e:Enterprise)->some View {
        let a=e.ledger
        let credit=max(5_000,Int64(l.jobs)*11_500)*4
        Divider()
        title("companyBooks","doc.text.magnifyingglass")
        PanelRows {
            row("tradingStatus",t(e.solvent ? "operating":"inAdministration"),e.solvent ? accent:.orange)
            row("staffUtilization",percent(e.hiring))
            row("companyCredit",money(credit))
            if l.cash < -credit {
                row("creditOverrun",preciseMoney(-l.cash-credit),.orange)
                if let w=e.staffing,e.solvent {
                    row("hoursOverLimit",String(w.overdueHours),.orange)
                }
            }
            if e.solvent,let window=e.staffing {
                row("scheduledHours",percent(Float(100-l.hoursCut)/100))
                row("consecutiveLossDays",String(window.lossDays))
            }
            row("skillMatch",percent(e.skills))
            row("ordersFilled","\(e.fulfilled) / \(e.orders)")
            row("receivedStock",String(e.received ?? 0));row("production",String(e.manufactured))
            row("sentWholesale",String(e.dispatched ?? 0))
            row("counterVolume","\(e.counter ?? 0) / \(e.missed ?? 0)")
        }
        PanelRows {
            row("officeSales",money(a.local));row("outsideSales",money(a.outside))
            row("shopSales",money(a.retail));row("inputCosts",money(a.materials+a.imports))
            if let amount=a.repairs {row("housingMaintenance",preciseMoney(amount))}
            row("salaryRoll",money(a.payroll));row("careEmployerPaid",money(a.insurance ?? 0))
            row("freightCost",money(a.shipping))
            if let charge=a.processExpense,charge>0 {row("processCost",money(charge))}
            row("rentAndBills",money(a.rent+a.utilities));row("interest",money(a.interest))
        }
        PanelRows {
            row("inventoryChange",money(a.assets));row("netTaxes",money(a.tax))
            if let carry=e.lossCarry,carry>0 {row("taxLossCarry",money(carry))}
            if a.investment != 0 {row(a.investment>0 ? "equityPaid":"ownerPayout",money(abs(a.investment)))}
            row("earnedNow",money(a.profit),a.profit>=0 ? accent:.orange)
            row("residual","\(a.residual) ¢",a.residual==0 ? accent:.orange)
        }
        chip("shipmentBook",s.page==6 && s.tool == .manage) {
            s.changeTool(.manage);s.page=6;s.merchants.section = .shipmentBook
            s.siteID=l.id;s.merchants.browseOrder=0
        }
    }
    @ViewBuilder var economyOverview:some View {
        let market=town.exchange
        BusinessStrip(s:s)
        title("rci","chart.bar.xaxis")
        if let d=market.demand {
            ForEach([Use.tower,.retail,.works],id:\.self){k in
                let n=k == .tower ? d.housing:k == .retail ? d.retail:d.employment
                let color:Color=k == .tower ? accent:k == .retail ? .cyan:.orange
                VStack(alignment:.leading,spacing:4) {
                    row(k == .tower ? "housing":k == .retail ? "shops":"jobsZone",percent(n),color)
                    ProgressView(value:Double(n)).tint(color)
                }
            }
        }
        Divider()
        choice("quarters",Product.allCases,binding:$s.merchants.product)
        let good=s.merchants.product
        if let q=market.quotes?[good] {
            PanelRows {
                row("unitPrice",money(q.price),q.price>good.value ? .orange:accent)
                row("production",q.produced.formatted())
                row("bids",q.wanted.formatted());row("offered",q.offered.formatted())
                row("fulfilled",q.sold.formatted());row("unfilled",q.shortage.formatted())
                row("inbound",q.inbound.formatted());row("outbound",q.outbound.formatted())
            }
        }
        if let books=market.posted {
            Divider();title("companyBooks","list.clipboard")
            PanelRows {
                row("activeFirms",String(books.lines-books.insolvent))
                row("inAdministration",String(books.insolvent))
                row("privateSalary",money(books.industryPayroll));row("publicSalary",money(books.publicPayroll))
                row("crossTrade",money(books.localSales));row("shopSales",money(books.retail))
                row("nonlocalShopping",money(books.outsideShopping))
                if let amount=books.repairs {row("housingMaintenance",money(amount))}
                if let payout=books.dividends {row("ownerPayout",money(payout))}
                if let balance=market.dividendFund {row("pendingDividends",preciseMoney(balance))}
                row("customsTotal",money(books.duty))
                row("deliveries",String(books.deliveries));row("canceledOrders",String(books.returned))
                row("residual","\(books.residual) ¢",books.residual==0 ? accent:.orange)
            }
        }
    }
    @ViewBuilder var shippingView:some View {
        Label(t("pickBusiness"),systemImage:"shippingbox")
            .font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        let manifests=town.exchange.incoming.filter{item in
            guard let id=s.siteID else{return true}
            return item.destination==id || item.source==id
        }
        if let i=s.siteIndex {
            let place=town.lots[i]
            row("address",t(place.kind.rawValue)+"  #\(place.id)")
            HStack{
                chip("inspect",false){s.changeTool(.city);s.action = .inspect;s.siteID=place.id}
                chip("clearFilter",false){s.siteID=nil;s.merchants.browseOrder=0}
            }
        }
        if !manifests.isEmpty {
            let ordinal=clamp(s.merchants.browseOrder,0,manifests.count-1)
            numeric("consignment",ordinal+1,1...manifests.count){n in s.merchants.browseOrder=n-1}
            let selection=manifests[ordinal]
            PanelRows {
                row("manifestID","#\(selection.serial ?? 0)")
                row("quarters",t(selection.item.rawValue)+" × \(selection.amount)")
                row("fromBuyer",selection.source==0 ? t("cityLimits"):"#\(selection.source)")
                row("toBuyer",selection.destination==0 ? t("cityLimits"):"#\(selection.destination)")
                row("receipt",money(selection.invoice ?? 0));row("tradingStatus",t(selection.status.rawValue),accent)
            }
            if let leg=selection.journey {
                PanelRows {
                    row("tripLength",value(Float(leg.metres),0)+" m")
                    row("travelTime",value(leg.seconds,0)+" s")
                    row("toll",money(Int64(leg.toll)))
                }
                Text(leg.roads(s.built.streets).map{"#\($0)"}.joined(separator:" → ")).foregroundStyle(dim).font(.caption)
            }
            if let vehicle=selection.vehicle {row("assignedTruck","#\(vehicle)")}
            ProgressView(value:Double(selection.progress ?? 0)).tint(accent)
            chip("inspectRoute",selection.serial==s.merchants.job){s.highlightCargo(selection)}
        }else{caption("noCargo")}
        if s.trip != nil {chip("clearRoute",false){s.trip=nil;s.merchants.job=nil}}
    }
    @ViewBuilder var tradePolicy:some View {
        let fiscal=town.fiscalPolicy ?? FiscalPolicy()
        title("householdRates","person.2")
        Text(t("householdRatesInfo")).font(.caption).foregroundStyle(dim)
        ForEach(0..<5,id:\.self){i in
            numeric(["noDiploma","fundamentals","highSchool","associate","degreeHolder"][i],fiscal.education[i],-20...30,unit:"%"){v in
                s.changeFiscal{$0.education[i]=v}
            }
        }
        Divider()
        let product=s.merchants.product,service=s.engineer.service
        choice("quarters",Product.allCases,binding:$s.merchants.product)
        numeric("companyRate",fiscal.corporate[product] ?? town.tax,-20...40,unit:"%"){v in s.changeFiscal{$0.corporate[product]=v}}
        ChoiceField(s,t("serviceEnvelope"),hint:t("serviceBudgetHelp"),selection:$s.engineer.service,
                    choices:Use.allCases.filter{$0.category==3}){kind in
            var card=s.useCard(kind)
            card.badge="\(fiscal.service[kind] ?? town.budget)%"
            return card
        }
        numeric("serviceBudget",fiscal.service[service] ?? town.budget,50...150,step:5,unit:"%"){v in s.changeFiscal{$0.service[service]=v}}
        chip("restoreDefault",false){s.changeFiscal{$0.service[service]=nil;$0.corporate[product]=nil}}
        if !town.unlimited {
            Divider()
            title("capitalCost","banknote")
            PanelRows {
                row("rating",["CCC","B","BB","BBB","A","AA","AAA"][town.creditGrade])
                row("interest",value(Float(town.creditTerms)*0.01,2)+"%")
                row("loan",money(town.debt));row("loanCeiling",money(town.creditLimit))
            }
            numeric("principal",s.merchants.principal,10000...10000000,step:10000){v in s.merchants.principal=v}
            HStack{
                chip("credit",false){s.credit(Int64(s.merchants.principal)*100)}
                chip("repay",false){s.credit(-min(town.debt,Int64(s.merchants.principal)*100))}
            }
        }
    }
    @ViewBuilder var highwayView:some View {
        if let flow=s.city.traffic.regional {
            let journeys=s.city.traffic.running.filter{$0.highway != nil}
            let passing=journeys.filter{$0.highway?.through==true}
            PanelRows {
                row("throughStats","\(passing.count) / \(flow.crossed)",StudioPalette.aqua)
                row("visitStats","\(flow.departed) / \(flow.returned)")
                if !flow.visiting.isEmpty {row("awayByCar",String(flow.visiting.count))}
            }
            HStack {
                if let id=passing.max(by:{min($0.distance,$0.length-$0.distance)<min($1.distance,$1.length-$1.distance)})?.driver?.id {
                    chip("followThrough",false){s.followVehicle(id)}
                }
                if let id=journeys.first(where:{$0.highway?.through==false})?.driver?.id {
                    chip("followVisit",false){s.followVehicle(id)}
                }
            }
            Divider()
        }
    }
    @ViewBuilder var borderView:some View {
        highwayView
        PanelRows {
            feature("imports",municipal(\.exchange.imports))
            feature("salesAbroad",customs(\.exports));feature("localFirst",customs(\.localFirst))
        }
        intSlider("importTariff",customs(\.tariff),0...35)
        intSlider("exportTariff",customs(\.exportDuty),0...35)
        intSlider("safetyStock",customs(\.protectedStock),8...160,2,"")
        intSlider("haulRate",customs(\.transportRate),0...120,2," ¢")
        Divider()
        choice("gateType",ExternalMode.allCases,binding:$s.merchants.external)
        Text(t("gateHint")).font(.caption).foregroundStyle(dim)
        let gates=town.gateways ?? []
        if !gates.isEmpty {
            ChoiceField(s,t("cityLimits"),selection:Binding(get:{s.merchants.gateway ?? 0},set:{n in s.merchants.gateway=n>0 ? n:nil}),
                        choices:[0]+gates.map(\.id)){id in
                guard let gate=gates.first(where:{$0.id==id}) else{return GameOption(t("chooseLink"),"globe")}
                var tile=cityOption(gate.mode)
                tile.name="#\(id)  "+tile.name;tile.detail=t("address")+" #\(gate.road)"
                return tile
            }
        }
        if let found=gates.first(where:{$0.id==s.merchants.gateway}) {
            PanelRows {
                row("address","#\(found.road)")
                if let id=found.terminal {row("portSite","#\(id)")}
            }
            check("enabled",found.enabled){v in s.changeBoundary{$0.enabled=v}}
            check(found.mode == .highwayGate ? "incomingRoad":"imports",found.inbound){v in s.changeBoundary{$0.inbound=v}}
            check(found.mode == .highwayGate ? "outgoingRoad":"salesAbroad",found.export){v in s.changeBoundary{$0.export=v}}
            numeric("throughput",found.capacity,0...300,step:5,unit:"%"){v in s.changeBoundary{$0.capacity=v}}
            PanelRows {
                row("inbound","\(found.lastIn) / \(found.limit)");row("outbound","\(found.lastOut) / \(found.limit)")
            }
            HStack{
                chip("locate",false){if let n=found.node(s.built.streets){s.jumpTo(s.built.streets.nodes[n].xyz.plane,range:350)}}
                chip("demolish",false){s.removeTradeGate(found.id)}
            }
        }
    }
    var tradePanel:some View{
        let selected=s.merchants.section
        return VStack(alignment:.leading,spacing:11) {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:2),spacing:5){
                optionChips(TradeSection.allCases,selected:selected){s.merchants.section=$0;s.trip=nil}
            }
            switch selected {
            case .quotations:economyOverview
            case .cityLimits:borderView
            case .subsidies:tradePolicy
            case .shipmentBook:shippingView
            }
        }
    }
}
