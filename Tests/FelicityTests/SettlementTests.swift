import Foundation
import Testing
import FelicityContracts
@testable import Felicity

@Test func citizenPageAndCashProof()throws {
    var c=try City.alder()
    let graph=StreetGraph(c.plan,try Network(c.plan))
    let day0=c.people,serial=c.census.serial
    let sample=try #require(day0.first(where:{$0.employer>0}))
    let wealth=sample.savings
    let days=sample[3]
    var visits=0,reviews=0
    for _ in 0..<26 {
        try c.town.step(graph,land:c.land)
        #expect(c.reconcilePeople(graph,advance:true) == true)
        let book=try #require(c.census.settlement)
        #expect(book.residual==0)
        #expect(c.town.employed==c.town.lots.reduce(0){$0+$1.workers})
        #expect(c.people.reduce(Int64.zero){$0+$1.savings}==book.closing)
        visits+=c.people.plannedVisits().count;reviews+=book.updated
    }
    #expect(day0.audit(serial:serial))
    #expect(c.people.audit(serial:c.census.serial))
    #expect(day0[try #require(day0.find(sample.number))].savings==wealth)
    #expect(visits>0 && reviews>0)
    let row=try #require(c.people.find(sample.number))
    let citizen=c.people[row]
    let a=try #require(c.people.card(sample.number))
    #expect(citizen[3]>=days+1 && a.income>0)
    #expect(a.household>0 && a.residence==sample.home && a.happiness<=1000)
    #expect(c.people.events(sample.number).count>=2)
    let day=c.town.day
    c.people.arrive(citizen.number,at:citizen.employer,day:day,fare:70)
    #expect(c.people.card(citizen.number)?.location==Int32(citizen.employer))
    #expect(c.people[row].savings==citizen.savings-70)
    #expect(day0[try #require(day0.find(sample.number))].savings==wealth)
}
@Test func largeRollDeterminismAndArchive()throws {
    let a=try CityGenerator.layout(blocks:8)
    var p=a.city,q=a.city
    #expect(p.people.count>32768 && p.people.residentBytes<32<<20)
    #expect(p.town.lots.filter{$0.residents>0}.count>160)
    #expect(p.people.accountPages>4)
    for _ in 0..<4 {
        try p.town.step(a.graph,land:p.land);try q.town.step(a.graph,land:q.land)
        #expect(p.reconcilePeople(a.graph,advance:true) == true)
        #expect(q.reconcilePeople(a.graph,advance:true) == true)
        #expect(p.census==q.census)
    }
    #expect(p.people==q.people)
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(p,to:url)
    var restored=try WorldFile.read(url)
    #expect(p.people==restored.people)
    #expect(restored.town.lots==p.town.lots)
    for _ in 0..<2 {
        try p.town.step(a.graph,land:p.land)
        try restored.town.step(a.graph,land:restored.land)
        #expect(p.reconcilePeople(a.graph,advance:true) == true)
        #expect(restored.reconcilePeople(a.graph,advance:true) == true)
    }
    #expect(p.census==restored.census)
    #expect(p.people==restored.people)
}
