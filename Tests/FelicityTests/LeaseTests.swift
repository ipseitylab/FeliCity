import Testing
import Foundation
@testable import Felicity

@Suite struct LeaseTests {
    @Test func briefOutagesDoNotCauseMassMigration()throws {
        var t=try MotorLab([.tower]).city.town
        let n=t.lots[0].housing*97/100
        t.lots[0].residents=n
        t.reconcile()
        var churn=0
        for h in 0..<96 {
            t.hour+=1
            let bad=h%6==5
            t.lots[0].reliability=bad ? 0.1:1
            t.lots[0].quality=bad ? 0.08:0.89
            let before=t.population
            var journal=CivicJournal()
            try t.occupancy(&journal)
            churn+=abs(before-t.population)
            if h<6 {#expect(t.population>=n)}
            if bad {#expect(t.population<=before)}
        }
        #expect(churn<n/4)
        let saved=try JSONEncoder().encode(t.lots[0])
        #expect(try JSONDecoder().decode(Lot.self,from:saved).marketOutlook==t.lots[0].marketOutlook)
        for _ in 0..<54 {
            t.hour+=1
            t.lots[0].reliability=0
            var journal=CivicJournal()
            try t.occupancy(&journal)
        }
        #expect(t.population==0)
    }
}
