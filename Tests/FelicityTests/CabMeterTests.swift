import Foundation
import Testing
import simd
@testable import Felicity

private struct CabLab {
    var city:City
    var graph:StreetGraph
    var rider:Resident
    let from:Int,to:Int
    var address:[Int:Int]
    init()throws{
        let motor=try MotorLab([.taxiStand,.apartment,.office],step:119)
        graph=motor.graph;city=motor.city
        city.town.lots[0].fleet=FleetSelection(enabled:[.taxiDuty:[.swiftback]])
        city.town.lots[2].district=1
        let table=Dictionary(uniqueKeysWithValues:city.town.lots.map{($0.id,motor.graph.address($0)!)})
        address=table;from=table[2]!;to=table[3]!
        rider=try #require(motor.city.people.first{$0.years>=20 && $0.savings>1000})
    }
    mutating func call()->Bool {
        let t=city.town
        var office=CabDispatch(town:t,addresses:address,traffic:city.traffic,limit:2)
        let success=office.send(rider,from:t.lots[1],to:t.lots[2],pickup:from,drop:to,
                                t:t,graph:graph,traffic:&city.traffic,closed:[])
        if success {city.holdPassengers(since:0)}
        return success
    }
}

@Test func cabMeterStartsAtPickupPaysAtDropAndReturnsEmpty()throws {
    var l=try CabLab()
    let didHire=l.call()
    try #require(didHire)
    let initial=try #require(l.city.traffic.running.first)
    let offer=try #require(initial.driver?.cab)
    #expect(offer.model == .swiftback && initial.look == .cityTaxi && initial.roadUser == .taxiCab)
    #expect(offer.metres<offer.loop && initial.stops.count==2)
    #expect(offer.quote==TaxiTariff().fare(offer.metres))
    #expect(initial.driver?.cabPhase=="cabFetch")
    #expect(l.city.traffic.cabBalanced)
    let cash=l.rider.savings,treasury=l.city.town.roadIncome
    for _ in 0..<120 where l.city.traffic.running.first?.driver?.stopIndex==0 {l.city.tickTraffic(0.5,l.graph)}
    #expect(l.city.traffic.running.first?.driver?.riders==1)
    #expect(l.city.traffic.running.first?.driver?.cabPhase=="cabLoaded")
    #expect(l.city.people[l.city.people.find(l.rider.number)!].savings==cash)
    var c=l.city.town.cityPolicy
    c.cab=TaxiTariff(accepting:false,flagFall:1100,perKm:310)
    l.city.town.council=c
    for _ in 0..<160 where l.city.traffic.running.first?.driver?.stopIndex==1 {l.city.tickTraffic(0.5,l.graph)}
    #expect(l.city.traffic.running.first?.driver?.cabPhase=="cabDeadhead")
    #expect(l.city.traffic.running.first?.driver?.passengerID==nil)
    #expect(l.city.traffic.transfers?.first?.cab==offer)
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("hail-\(UUID()).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(l.city,to:url)
    var city=try WorldFile.read(url)
    #expect(city.town.cityPolicy.fare.accepting==false)
    city.ingestReceipts()
    let index=try #require(city.people.find(l.rider.number))
    #expect(city.people[index].savings==cash-Int64(offer.quote))
    #expect(city.people.card(l.rider.number)?.location==3)
    #expect(city.town.roadIncome==treasury+Int64(offer.quote-offer.cost))
    let total=city.traffic.cabs
    #expect(total.arrived==1 && total.passengerMetres==Int64(offer.metres))
    #expect(city.traffic.cabBalanced)
    let deadhead=try #require(city.traffic.running.first)
    #expect(deadhead.guide?.gates.filter{$0.turn == .turnAround}.count==2)
    #expect(deadhead.length>2000 && deadhead.length<2500)
    let allowance=Int(ceil(2*(85+(deadhead.length-deadhead.distance)/8)))
    for _ in 0..<allowance where !city.traffic.running.isEmpty {city.tickTraffic(0.5,l.graph)}
    #expect(city.traffic.running.isEmpty && city.traffic.arrivals==1 && city.traffic.meter.removed==0)
    city.ingestReceipts();city.ingestReceipts()
    #expect(city.traffic.cabs==total && city.traffic.cabBalanced)
    #expect(city.people[index].savings==cash-Int64(offer.quote))
}
@Test func cabRespectsLocalFuelRulesSuspensionAndRefundOnClosure()throws{
    var l=try CabLab()
    l.city.town.lots[0].fleet=FleetSelection(enabled:[.taxiDuty:[.citrine]])
    var area=TrafficLaw()
    area[.taxi] = .electricOnly
    l.city.town.districts[1].traffic=area
    let denied=l.call()
    #expect(!denied)
    l.city.town.lots[0].fleet=FleetSelection(enabled:[.taxiDuty:[.citrine,.cabrioletPod]])
    let authorised=l.call()
    try #require(authorised)
    #expect(l.city.traffic.running.first?.model == .cabrioletPod)
    var c=l.city.town.cityPolicy;c.cab=TaxiTariff(accepting:false);l.city.town.council=c
    var pool=CabDispatch(town:l.city.town,addresses:l.address,traffic:l.city.traffic,limit:2)
    #expect(pool.stations.isEmpty)
    pool.limit=0
    l.city.town.lift[1]=true
    l.city.validateTrips(l.graph)
    #expect(l.city.traffic.running.isEmpty)
    l.city.ingestReceipts()
    let meter=l.city.traffic.cabs
    #expect(meter.cancelled==1 && meter.earnings==0 && meter.arrived==0)
    #expect(l.city.traffic.cabBalanced)
    let index=try #require(l.city.people.find(l.rider.number))
    #expect(l.city.people[index].savings==l.rider.savings)
    #expect(l.city.people.card(l.rider.number)?.location==2)
}
