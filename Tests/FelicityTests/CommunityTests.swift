import Foundation
import simd
import Testing
@testable import Felicity

struct CommunityTests {
    @Test func moneyMoodAndSafetyRespondToSeparateInputs()throws{
        var lab=try MotorLab([.apartment,.apartment,.office,.clinic])
        var lot=lab.city.town.lots[0]
        var coverage=Catchment()
        coverage.safety=0.84;coverage.care=0.79
        lot.pulse=ResidentPulse(prior:nil,sample:V3(0.72,0.7,0.88),fraction:1)
        let a=lab.city.town.experience(lot,coverage)
        lot.serviceRecord=Doorstep(crime:0.9)
        let b=lab.city.town.experience(lot,coverage)
        #expect(a.values.z>b.values.z && a.values.x==b.values.x && a.values.y==b.values.y)
        lot.pulse?.mean.x=0.1
        let c=lab.city.town.experience(lot,coverage)
        #expect(c.values.x<b.values.x && c.values.y==b.values.y && c.values.z==b.values.z)
        lot.pulse?.mean.y=0.27
        let d=lab.city.town.experience(lot,coverage)
        #expect(d.values.x==c.values.x && d.values.y<c.values.y && d.values.z==c.values.z)
        for m in CitySense.allCases{#expect(abs(simd_reduce_add(m.weights)-1)<0.0001)}
        let old=lab.city.town.experience(lot,coverage).values.x
        lab.city.town.districts[0].tax+=12
        #expect(lab.city.town.experience(lot,coverage).values.x<old)
    }
    @Test func districtScoresArePopulationWeightedAndPersisted()throws{
        let lab=try MotorLab([.apartment,.tower,.retail,.hospital])
        var c=lab.city
        c.town.lots[1].district=1;c.town.lots[0].serviceRecord=Doorstep(crime:0.95)
        for _ in 0..<25 {
            c.town.hour+=1
            let ok=c.reconcilePeople(lab.graph,advance:true)
            #expect(ok)
            c.town.recordOutlook(lab.graph)
        }
        let pulse=try #require(c.town.lots[1].pulse)
        #expect(pulse.valid && pulse.mean.x>0 && pulse.mean.z>0)
        let snap=try #require(c.town.outlook)
        #expect(snap.valid && snap.city.residents==c.people.count)
        let first=snap.districts[0],second=snap.districts[1]
        let weighted=(first.scores.values*Float(first.residents)+second.scores.values*Float(second.residents))/Float(snap.city.residents)
        #expect(simd_distance(weighted,snap.city.scores.values)<0.0001)
        for _ in 0..<37 {
            c.town.hour+=24;c.town.hour=(c.town.hour/24)*24;c.town.recordOutlook(lab.graph)
        }
        #expect(c.town.outlook?.recent.count==30)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("scores-\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        let copy=try WorldFile.read(url)
        #expect(copy.town.outlook==c.town.outlook && copy.town.lots[1].pulse==pulse)
    }
}
