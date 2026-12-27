import Foundation
import simd
import Testing
@testable import Felicity

private func freightPair()throws->(Town,StreetGraph,Land,Plan) {
    let bed=Array(repeating:Float(5),count:Land.count)
    let land=Land(bed:bed,water:Array(repeating:.zero,count:Land.count))
    var plan=Plan()
    try plan.make(.straight,[[-240,0],[240,0]],Section.preset(.street),land)
    let graph=StreetGraph(plan,try Network(plan))
    var town=Town()
    for i in 0..<2 {
        let x:Float=i==0 ? -148:160
        let k=try #require(graph.closest([x,0]))
        var l=Lot(id:i+1,kind:i==0 ? .works:.warehouse,center:[x,20],tangent:[1,0],
                  road:1,index:graph.nodes[k].index,district:0,born:-8)
        l.output = .grain;l.workers=12;l.quality=0.78;l.reliability=1
        if i==0 {l.stock=[.grain:64]}
        town.lots.append(l)
    }
    town.nextID=3;town.exchange.mined=64;town.exchange.imports=false
    return (town,graph,land,plan)
}
private func closeTrade(_ t:inout Town,_ graph:StreetGraph){
    let c=TradeConditions(graph,t,households:false)
    _=t.exchange.clear(&t.lots,graph:graph,conditions:c)
}
@Test func physicalExportRequiresAnOpenExitAndADelivery()throws {
    let (town,_,land,plan)=try freightPair()
    var city=City(land:land,plan:plan,town:town)
    let graph=try city.prepareHighways().graph
    let port=try #require(graph.highwayPorts(city.town).first)
    let from=try #require(graph.address(city.town.lots[0]))
    city.town.exchange.incoming=[Shipment(source:1,destination:0,amount:8,item:.grain,due:40,serial:1,
        journey:HaulPath(corridors:[],metres:16_000,toll:0,seconds:1050),state:.loading,port:port.link.id)]
    var flow=Traffic()
    flow.regional=RegionalFlow(nextEntry:1e8)
    city.town.gateways?[0].export=false
    flow.freight(&city.town,graph:graph,locations:[1:from],closures:[],seed:true,land:land)
    #expect(flow.running.isEmpty && city.town.exchange.incoming.first?.status == .loading)
    city.town.gateways?[0].export=true
    flow.freight(&city.town,graph:graph,locations:[1:from],closures:[],seed:true,land:land)
    let truck=try #require(flow.running.first)
    #expect(truck.driver?.cargoID==1 && truck.origin==1 && truck.destination==0)
    #expect(truck.length>15_000 && city.town.exchange.incoming.first?.status == .hauling)
    for _ in 0..<1800 {
        if flow.running.isEmpty {break}
        flow.advance(2,town:&city.town,net:graph)
    }
    flow.postFreight(&city.town)
    #expect(city.town.exchange.incoming.first?.status == .received)
}
@Test func sellerKeepsValueUntilReceiptAndReturnIsNotIncome()throws {
    var (town,graph,_,_)=try freightPair()
    closeTrade(&town,graph)
    let shipment=try #require(town.exchange.incoming.first)
    let sale=try #require(town.lots[0].enterprise)
    #expect(shipment.sellerOwned==true && sale.ledger.sales==0)
    #expect(sale.ledger.assets==Int64(sale.manufactured)*Product.grain.value)
    var legacy=town
    legacy.exchange.incoming[0].sellerOwned=nil
    town.hour+=1
    town.lots[1].workers=0
    town.exchange.incoming[0].state = .returning
    closeTrade(&town,graph)
    let returned=try #require(town.lots[0].enterprise)
    #expect(town.exchange.posted?.returned==1 && returned.ledger.sales==0)
    #expect(returned.ledger.assets==Int64(returned.manufactured)*Product.grain.value)
    // Old saves already recognized the cost. A receipt only posts its invoice.
    legacy.hour+=1
    legacy.exchange.incoming[0].state = .received
    closeTrade(&legacy,graph)
    let paid=try #require(legacy.lots[0].enterprise)
    #expect(paid.ledger.local==shipment.invoice)
    #expect(paid.ledger.assets==Int64(paid.manufactured)*Product.grain.value)
}
@Test func physicalTruckReceiptAndSave()throws {
    var (town,graph,land,plan)=try freightPair()
    closeTrade(&town,graph)
    let first=try #require(town.exchange.incoming.first)
    #expect(first.status == .loading && first.amount==48)
    var flow=Traffic()
    flow.schedule(&town,people:[],net:graph)
    #expect(town.exchange.incoming.first?.status == .hauling)
    #expect(flow.running.first?.driver?.cargoID==first.serial)
    let save=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:save)}
    try WorldFile.write(City(land:land,plan:plan,town:town,traffic:flow),to:save)
    let copy=try WorldFile.read(save)
    #expect(copy.town.exchange.incoming==town.exchange.incoming)
    #expect(copy.traffic.running.first?.driver?.cargoID==first.serial)
    town.hour+=12
    closeTrade(&town,graph)
    #expect((town.lots[1].stock[.grain] ?? 0)==0)
    #expect(town.exchange.posted?.localSales==0)
    #expect(town.exchange.balance==town.exchange.stock(town.lots))
    for _ in 0..<300 {flow.advance(0.2,town:&town,net:graph)}
    #expect(flow.arrivals==1)
    flow.postFreight(&town)
    #expect(town.exchange.incoming.first?.status == .received)
    town.hour+=1
    closeTrade(&town,graph)
    #expect(town.lots[1].stock[.grain]==48)
    #expect(town.exchange.posted?.localSales==first.invoice)
    let seller=try #require(town.lots[0].enterprise)
    #expect(seller.ledger.assets==Int64(seller.manufactured-first.amount)*Product.grain.value)
    #expect(town.exchange.posted?.domesticResidual==0 && town.exchange.posted?.residual==0)
    #expect(town.exchange.balance==town.exchange.stock(town.lots))
}
@Test func freightBansRecoveryAndRetry()throws {
    var (town,graph,_,_)=try freightPair()
    town.rules[1]=Control(allowTrucks:false)
    closeTrade(&town,graph)
    #expect(town.exchange.incoming.isEmpty)
    town.rules[1]=nil;town.hour+=1
    closeTrade(&town,graph)
    #expect(town.exchange.incoming.count==1)
    town.incidents[1]=town.hour+6;town.hour+=1
    closeTrade(&town,graph)
    #expect(town.exchange.incoming.first?.status == .held)
    #expect(town.exchange.posted?.localSales==0)
    town.incidents=[:];town.hour+=1
    closeTrade(&town,graph)
    #expect(town.exchange.posted?.rebooked==1)
    #expect(town.exchange.posted?.deliveries==1)
    #expect(town.exchange.balance==town.exchange.stock(town.lots))
}
@Test func tradeDemolitionAndUndo()throws {
    var (town,graph,land,plan)=try freightPair()
    closeTrade(&town,graph)
    let change=Edit(sites:[town.lots[0]],after:[],balanceChange:0)
    var city=City(land:land,plan:plan,town:town)
    change.apply(&city,reverse:false)
    #expect(city.town.exchange.balance==city.town.exchange.stock(city.town.lots))
    let before=city.town.exchange.incoming.reduce(0){$0+$1.amount}
    city.town.hour+=1;closeTrade(&city.town,graph)
    #expect(city.town.exchange.loss==before)
    #expect(city.town.exchange.balance==city.town.exchange.stock(city.town.lots))
    change.apply(&city,reverse:true)
    #expect(city.town.exchange.balance==city.town.exchange.stock(city.town.lots))
}
@Test func customsThroughputAndDoubleEntry()throws{
    var (town,graph,_,_)=try freightPair()
    town.lots.removeFirst();town.exchange.mined=0;town.exchange.imports=true
    town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:1,far:false,capacity:2)]
    closeTrade(&town,graph)
    let request=try #require(town.exchange.incoming.first)
    #expect(request.amount==10 && request.port==1)
    town.hour+=2;town.exchange.imports=false
    closeTrade(&town,graph)
    let exchange=try #require(town.exchange.posted)
    #expect(exchange.duty>0 && exchange.imports==request.invoice)
    #expect(exchange.residual==0 && exchange.domesticResidual==0)
    #expect(town.exchange.balance==town.exchange.stock(town.lots))
}
@Test func businessAndHouseholdPayments()throws{
    var city=try City.alder()
    let graph=StreetGraph(city.plan,try Network(city.plan))
    var transactions:Int64=0,corp:Int64=0
    for _ in 0..<32 {
        try city.advanceClock(graph,stepSeconds:1.5)
        let a=try #require(city.town.exchange.posted),f=try #require(city.census.settlement)
        #expect(f.income==a.publicPayroll+a.industryPayroll)
        #expect(f.shopping==a.shoppers)
        #expect(a.residual==0 && a.customerResidual==0 && a.domesticResidual==0)
        #expect(city.town.lots.allSatisfy{($0.enterprise?.ledger.residual ?? 0)==0})
        transactions+=a.retail;corp+=a.tax
    }
    #expect(transactions>0 && corp>0)
    #expect(city.town.exchange.demand?.byUse.count==Use.allCases.filter{$0.category != 3}.count)
}
