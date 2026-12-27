import Foundation
import Testing
import simd
@testable import Felicity

private struct CourierFixture {
    var c:City
    let net:StreetGraph
    var buyer:Resident
    init(_ model:VehicleModel,parcel:Bool=false,bulk:Bool=false,carrier:Bool=false)throws {
        let seller:Use=bulk ? .department:.retail
        let lab=try MotorLab([seller,.apartment,.postHub,.apartment],step:113)
        c=lab.city;net=lab.graph
        let item:Product=bulk ? .furniture:parcel ? .medicine:.food
        c.town.lots[0].output=item
        c.town.lots[0].inventory=4;c.town.lots[0].stock=[item:4]
        c.town.exchange.changes=4
        buyer=try #require(lab.city.people.first{$0.home==2 && $0.years>=18 && $0.savings>100_000})
        let base=carrier ? 2:0
        let purpose:RequestKind=bulk ? .oversizeParcel:parcel ? .localParcel:.hotMeal
        c.town.lots[base].fleet=FleetSelection(enabled:[purpose.duty:[model]])
        var desk=DeliveryDesk()
        let provider=c.town.lots[base],home=c.town.lots[1]
        let id=desk.place(purpose,buyer:buyer,home:home,vendor:0,provider:provider,town:&c.town)
        #expect(id==1)
        c.town.orders=desk
        c.town.hour+=purpose.prep
        #expect(c.town.deliveryBalanced)
        #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
    }
    mutating func waitForFirstDelivery()throws {
        let first=try #require(c.traffic.running.first)
        let access=try #require(first.guide?.access)
        #expect(access.first?.lot==1 && access.count>=3)
        let yard=try #require(access.first(where:{$0.lot==2}))
        let stop=try #require(first.stops.min())
        let point=first.route[stop]
        let entered=Plot(c.town.lots[1]).contains(point.plane,extra:0)
        #expect(entered)
        let budget=Int(ceil(4*(22.5+(access[0].end+yard.end-yard.start)/2.7)))
        for _ in 0..<budget where c.town.couriers.balance.delivered==0 {
            #expect(c.town.couriers.balance.paid==0)
            run(1)
        }
        let van=try #require(c.traffic.running.first)
        #expect(van.driver?.stopIndex==1 && van.onSite?.lot==2)
        #expect(distance(van.position,point)<0.26)
    }
    /// The 1,020 m divided avenue has no intermediate median breaks.
    /// A curbside return to this depot has to use both turning heads.
    mutating func completeRoundTrip()throws {
        let m=try #require(c.traffic.running.first)
        let reversals=m.guide?.gates.filter{$0.turn == .turnAround}.count
        #expect(reversals==2 && m.length>2000 && m.length<2500)
        let allowance=Int(ceil(4*(145+(m.length-m.distance)/8)))
        for _ in 0..<allowance where !c.traffic.running.isEmpty {run(1)}
        #expect(c.traffic.running.isEmpty && c.traffic.meter.removed==0)
        #expect(c.traffic.arrivals==(m.driver?.emptyReturn==true ? 0:1))
    }
    mutating func run(_ ticks:Int) {
        for index in 0..<ticks {
            c.tickTraffic(0.25,net)
            if index%4==0 {c.settleOrders()}
        }
        c.settleOrders()
    }
}
@Test func deliveredMealSurvivesSaveBeforeDelayedHourlySettlement() throws {
    var fixture = try CourierFixture(.courierMoto)
    fixture.c.serveOrders(fixture.net, generate: false)
    let job = try #require(fixture.c.town.orders?.active.first)
    let started = try #require(job.dispatched)
    // Simulate only traffic. The hour has not closed when the courier arrives.
    for _ in 0..<1560 where fixture.c.traffic.handoffs?.isEmpty != false {
        fixture.c.tickTraffic(0.25, fixture.net)
    }
    let handoff = try #require(fixture.c.traffic.handoffs?.first)
    let time = try #require(handoff.deliveredAt)
    try #require(handoff.atDoor && handoff.vehicle == job.vehicle && time - started <= job.tripLimit)
    try #require(!fixture.c.traffic.running.isEmpty && fixture.c.town.couriers.balance.paid == 0)
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
    defer { try? FileManager.default.removeItem(at: url) }
    try WorldFile.write(fixture.c, to: url)
    var restored = try WorldFile.read(url)
    #expect(restored.traffic.handoffs == [handoff])
    restored.traffic.exactClock = started + 3600
    restored.traffic.time = Float(started + 3600)
    restored.town.hour += 1
    restored.settleOrders()
    restored.settleOrders()
    let balance = restored.town.couriers.balance
    #expect(balance.delivered == 1 && balance.cancelled == 0 && balance.paid == job.total)
    #expect(balance.seconds == time - started && restored.town.deliveryBalanced)
}

@Test func courierPaymentAndMidwayReload()throws{
    var f=try CourierFixture(.courierMoto)
    f.c.serveOrders(f.net,generate:false)
    let job=try #require(f.c.town.orders?.active.first)
    #expect(job.model == .courierMoto)
    #expect(job.courier>0)
    #expect(f.c.traffic.running.first?.look == .foodService)
    #expect(f.c.town.lots[0].pantry?.portions==11)
    #expect(f.c.town.exchange.consumed==1)
    let courier=try #require(f.c.people.find(job.courier))
    let recipient=try #require(f.c.people.find(job.buyer))
    let old=f.c.people[courier].savings
    f.run(11)
    #expect(f.c.people[recipient].savings==f.buyer.savings)
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("food-\(UUID().uuidString).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(f.c,to:url)
    let restored=try WorldFile.read(url)
    #expect(f.c.town.orders==restored.town.orders)
    f.c=restored
    try f.completeRoundTrip()
    let receipt=try #require(f.c.town.orders?.history.first)
    #expect(receipt.stage == .orderComplete)
    #expect(receipt.paid && receipt.gratuity>0)
    #expect(f.c.people[recipient].savings==f.buyer.savings-job.total)
    #expect(f.c.people[courier].savings==old+receipt.gratuity)
    #expect(f.c.people.events(job.buyer).first?.type==16)
    #expect(f.c.people.events(job.courier).first?.type==18)
    #expect(f.c.town.orders?.balance.delivered==1)
    #expect(f.c.town.lots[0].doorstepSales==job.total-receipt.gratuity)
    #expect(f.c.town.deliveryBalanced)
    var fiscal=CivicJournal()
    f.c.town.businesses(&fiscal,graph:f.net)
    #expect(f.c.town.lots[0].doorstepSales==nil)
    #expect(f.c.town.exchange.posted?.deliverySales==job.total-receipt.gratuity)
    #expect(f.c.town.exchange.posted?.residual==0 && f.c.town.exchange.posted?.customerResidual==0)
    #expect(f.c.town.exchange.balance==f.c.town.exchange.stock(f.c.town.lots))
}
@Test func droneWaitsForSafeWeatherAndCompletes()throws{
    var f=try CourierFixture(.cargoQuad)
    f.c.town.environment.lockedWeather = .thunderstorm
    f.c.serveOrders(f.net,generate:false)
    #expect(f.c.traffic.running.isEmpty)
    #expect(f.c.town.orders?.active.first?.problem == .weatherHold)
    f.c.town.environment.lockedWeather=nil
    f.c.serveOrders(f.net,generate:false)
    let v=try #require(f.c.traffic.running.first)
    #expect(v.model == .cargoQuad && v.kind==6)
    #expect(v.stops.count==1)
    f.run(540)
    #expect(f.c.town.orders?.balance.byAir==1)
    #expect(f.c.town.deliveryBalanced)
}
@Test func independentCarrierCollectsThenDelivers()throws{
    var f=try CourierFixture(.deliveryBot,parcel:true,carrier:true)
    #expect(f.c.town.exchange.inDelivery==1)
    f.c.serveOrders(f.net,generate:false)
    let v=try #require(f.c.traffic.running.first)
    #expect(v.model == .deliveryBot && v.look == .parcelService)
    #expect(v.origin==3 && v.destination==2 && v.stops.count==2)
    f.run(124)
    #expect(f.c.town.orders?.balance.paid==0)
    f.run(1360)
    #expect(f.c.town.orders?.balance.byRobot==1)
    #expect(f.c.town.exchange.inDelivery==0)
    #expect(f.c.town.exchange.stock(f.c.town.lots)==3 && f.c.town.exchange.balance==3)
    #expect(f.c.town.deliveryBalanced)
}
@Test func bulkyParcelRouteRemovedBeforeAndAfterPayment()throws{
    var f=try CourierFixture(.voltTruck,parcel:true,bulk:true)
    f.c.serveOrders(f.net,generate:false)
    var aborted=f.c
    let last=aborted.traffic.running.popLast()
    let v=try #require(last)
    #expect(v.look == .parcelService && v.model == .voltTruck)
    aborted.traffic.resolve(v,interrupted:true)
    aborted.settleOrders()
    #expect(aborted.town.orders?.balance.cancelled==1)
    #expect(aborted.town.orders?.balance.paid==0)
    #expect(aborted.town.lots[0].stock[.furniture]==4)
    #expect(aborted.town.exchange.stock(aborted.town.lots)==aborted.town.exchange.balance)
    #expect(aborted.town.deliveryBalanced)
    // Include the two measured approaches at yard speed, and verify the
    // actual handoff boundary rather than assuming a curb-to-curb journey.
    try f.waitForFirstDelivery()
    let billed=try #require(f.c.town.orders?.balance.paid)
    #expect(billed>0)
    let saved=f.c.traffic.running.popLast()
    let returning=try #require(saved)
    f.c.traffic.resolve(returning,interrupted:true)
    f.c.settleOrders();f.c.settleOrders()
    #expect(f.c.town.orders?.balance.paid==billed)
    #expect(f.c.town.orders?.balance.cancelled==0)
    #expect(f.c.town.exchange.balance==3 && f.c.town.deliveryBalanced)
}
@Test func mealDemandUsesActualStockAndRealResidents()throws {
    let lab=try MotorLab([.retail,.apartment,.apartment])
    var c=lab.city
    c.town.lots[0].output = .food
    c.town.hour=12
    c.serveOrders(lab.graph)
    #expect(c.town.couriers.active.isEmpty)
    c.town.lots[0].stock[.food]=2;c.town.exchange.changes=2
    c.serveOrders(lab.graph)
    let job=try #require(c.town.couriers.active.first)
    #expect(c.people.find(job.buyer) != nil)
    #expect(c.town.exchange.consumed==1)
    c.town.hour+=1
    c.serveOrders(lab.graph)
    #expect(c.town.orders?.active.count==2)
    #expect(c.town.lots[0].pantry?.portions==10)
    #expect(c.town.exchange.consumed==1 && c.town.deliveryBalanced)
}
@Test func consolidatedLoadPaysOncePerAddressIncludingAfterRestart()throws{
    var f=try CourierFixture(.voltTruck,bulk:true)
    let shop=f.c.town.lots[0],second=f.c.town.lots[3]
    let buyer=try #require(f.c.people.first{$0.home==second.id && $0.years>=18 && $0.savings>100_000})
    var desk=f.c.town.couriers
    let secondID=try #require(desk.place(.oversizeParcel,buyer:buyer,home:second,vendor:0,provider:shop,town:&f.c.town))
    f.c.town.orders=desk
    f.c.town.hour+=2
    f.c.serveOrders(f.net,generate:false)
    #expect(f.c.traffic.running.count==1)
    let v=try #require(f.c.traffic.running.first)
    #expect(v.model == .voltTruck && v.stops.count==2)
    let d=try #require(v.driver)
    #expect(d.validDrops && d.drop(secondID)==2)
    #expect(f.c.town.couriers.active.allSatisfy{$0.vehicle==d.id && $0.routeStops==2})
    try f.waitForFirstDelivery()
    let first=f.c.town.couriers
    #expect(first.balance.delivered==1 && first.sealed==1)
    #expect(first.active[0].paid && !first.active[1].paid)
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("batch-\(UUID().uuidString).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(f.c,to:url)
    f.c=try WorldFile.read(url)
    #expect(f.c.traffic.running.first?.driver?.consignments==d.consignments)
    let person=try #require(f.c.people.find(buyer.number))
    #expect(f.c.people[person].savings==buyer.savings)
    var stopped=f.c
    let last=stopped.traffic.running.popLast()
    let ended=try #require(last)
    stopped.traffic.resolve(ended,interrupted:true);stopped.settleOrders();stopped.settleOrders()
    #expect(stopped.town.deliveryBalanced && stopped.town.couriers.balance.cancelled==1)
    #expect(stopped.town.couriers.balance.delivered==1 && stopped.town.couriers.balance.paid==first.balance.paid)
    #expect(stopped.people[person].savings==buyer.savings)
    #expect(stopped.town.lots[0].stock[.furniture]==3)
    try f.completeRoundTrip()
    let end=f.c.town.couriers
    #expect(end.balance.delivered==2 && end.balance.cancelled==0 && end.sealed==0)
    #expect(end.history.count==2 && end.balance.difference==0)
    #expect(f.c.people[person].savings==buyer.savings-first.active[1].total)
    #expect(f.c.town.exchange.stock(f.c.town.lots)==2 && f.c.town.deliveryBalanced)
}
@Test func busyMerchantNeverBorrowsAnotherSitesVehicle()throws{
    var f=try CourierFixture(.courierMoto)
    f.c.town.lots[0].workers=0
    let operatorID=try #require(f.c.town.couriers.active.first?.base)
    f.c.serveOrders(f.net,generate:false)
    #expect(f.c.traffic.running.isEmpty && f.c.town.couriers.active.first?.base==operatorID)
    #expect(f.c.town.couriers.active.first?.problem == .noDriver)
}
@Test func cancelledOrderFinishesItsRoadJourneyWithoutBilling()throws{
    var f=try CourierFixture(.courierMoto)
    f.c.serveOrders(f.net,generate:false)
    f.run(12)
    let driver=try #require(f.c.traffic.running.first)
    f.c.town.orders?.active[0].dispatched = -400
    f.c.settleOrders()
    let returning=try #require(f.c.traffic.running.first)
    #expect(returning.driver?.emptyReturn==true && returning.stops.isEmpty)
    #expect(returning.driver?.id==driver.driver?.id && driver.position==returning.position)
    #expect(f.c.town.couriers.active.isEmpty && f.c.town.couriers.balance.cancelled==1)
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("void-\(UUID().uuidString).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(f.c,to:url)
    f.c=try WorldFile.read(url)
    #expect(f.c.traffic.running.first?.driver?.courierID==driver.driver?.courierID)
    try f.completeRoundTrip()
    #expect(f.c.traffic.running.isEmpty && f.c.town.deliveryBalanced)
    #expect(f.c.town.couriers.balance.paid==0 && f.c.traffic.arrivals==0)
}
@Test func expiredTicketsAreRemovedOnceEvenAfterBrokenDispatch()throws{
    for kind in 0..<3 {
        var f=try CourierFixture(.courierMoto)
        let before=f.buyer.savings
        if kind==0 {
            f.c.town.hour+=8
        }else{
            f.c.serveOrders(f.net,generate:false)
            let started=try #require(f.c.town.couriers.active[0].dispatched)
            if kind==1 {f.c.traffic.exactClock=started+391}
            else {f.c.town.orders?.active[0].dispatched=nil}
        }
        f.c.settleOrders();f.c.settleOrders()
        let desk=f.c.town.couriers
        #expect(desk.active.isEmpty && desk.history.isEmpty)
        #expect(desk.balance.expiredMeals==1 && desk.balance.cancelled==1 && desk.balance.paid==0)
        #expect((desk.balance.lateMeals ?? 0)==(kind==0 ? 0:1))
        #expect(f.c.town.deliveryBalanced && f.c.people[f.c.people.find(f.buyer.number)!].savings==before)
        if kind>0 {#expect(f.c.traffic.running.first?.driver?.emptyReturn==true)}
    }
}
@Test func mealBacklogCreatesLocalJobs()throws{
    var f=try CourierFixture(.courierMoto)
    f.c.town.orders?.active[0].problem = .crewBusy
    for _ in 0..<4 {f.c.town.reviewHiring([])}
    #expect((f.c.town.lots[0].localTeam?.posts ?? 0)>0)
    #expect(f.c.town.lots[2].localTeam==nil && f.c.town.couriers.active[0].base==1)
}
@Test func dispatchDistinguishesMotorAndElectricCycles()throws{
    for model:VehicleModel in [.courierMoto,.courierScooter] {
        var f=try CourierFixture(model)
        var law=TrafficLaw()
        law.motorcyclesBanned=true
        f.c.town.council=CouncilPolicy(law:law)
        f.c.serveOrders(f.net,generate:false)
        if model == .courierMoto {
            #expect(f.c.traffic.running.isEmpty)
            #expect(f.c.town.couriers.active[0].vehicle==nil)
        }else{
            let m=try #require(f.c.traffic.running.first)
            #expect(m.roadUser == .electricCycle && m.model == model)
            #expect(m.cruise<=7 && m.power == .batteryDrive)
        }
    }
}
