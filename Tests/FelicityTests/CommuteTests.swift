import Foundation
import simd
import Testing
@testable import Felicity

@Test func commuteConservation()throws {
    let test=try CityGenerator.layout(blocks:7)
    var city=test.city
    var eligible=0,drivers=0,rides=0,due=0,total=0,arrived=0,cancelled=0
    for hour in 0..<30 {
        let g=test.graph
        try city.town.step(g,land:city.land)
        let ok=city.reconcilePeople(g,advance:true)
        #expect(ok)
        let before=city.people.reduce(Int64.zero){$0+$1.savings}
        try city.allocateMobility(g)
        let after=city.people.reduce(Int64.zero){$0+$1.savings}
        let a=city.traffic.statistics
        #expect(a.err==0)
        #expect(a.requested==city.people.visits)
        #expect(a.assigned+due==a.arrived+a.active+a.cancelled)
        #expect(a.charged==a.fare+a.tolls+a.parking)
        #expect(before-after==a.charged)
        #expect(a.parked==a.drivers)
        #expect(city.roadFlow.count==g.lanes.runs.count)
        let board=city.town.lines.flatMap{$0.readings ?? []}
        #expect(board.reduce(0){$0+$1.board}==a.transit+a.transfers)
        #expect(board.reduce(0){$0+$1.off}==a.transit+a.transfers)
        #expect(board.reduce(Int64.zero){$0+$1.receipts}==a.fare)
        eligible+=a.requested;drivers+=a.driving;rides+=a.transit;due=a.active;total+=a.assigned;arrived+=a.arrived;cancelled+=a.cancelled
        if hour==0 {
            let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
            defer{try? FileManager.default.removeItem(at:url)}
            try WorldFile.write(city,to:url)
            let copy=try WorldFile.read(url)
            #expect(copy.people==city.people)
            #expect(copy.traffic.statistics==city.traffic.statistics && copy.roadFlow==city.roadFlow)
            #expect(a.active>0)
            city=copy
        }
    }
    #expect(total==due+arrived+cancelled)
    #expect(eligible>test.city.people.count)
    #expect(drivers>0 && rides>0 && arrived>0)
}
@Test func routingDisconnectionAndRecovery()throws{
    var c=try City.alder()
    let g=StreetGraph(c.plan,try Network(c.plan))
    var resolved=0
    for _ in 0..<6 {
        try c.advanceClock(g)
        c.tickTraffic(1.5,g)
        let a=c.traffic.statistics
        #expect(a.err==0)
        resolved+=a.microscopic
        #expect(c.census.net==c.people.count)
    }
    let riders=c.traffic.running.compactMap{$0.driver?.passengerID}
    c.traffic.resetFlow()
    c.ingestReceipts()
    #expect(!riders.isEmpty)
    for actor in riders {
        if let card=c.people.card(actor) {#expect(card.flags&2==0)}
    }
    #expect(resolved>0)
}
