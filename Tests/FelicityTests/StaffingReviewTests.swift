import FelicityContracts
import Foundation
import Testing
@testable import Felicity

struct StaffingReviewTests {
    private struct Shop {
        var site:Lot
        var firm=Enterprise()
        var terms:TradeConditions

        init(_ use:Use = .retail)throws {
            let lab=try MotorLab([use])
            site=lab.city.town.lots[0]
            site.id=24;site.customization=PropertyRules(jobs:100)
            site.workers=100;site.cash=2_000_000
            terms=TradeConditions(hour:0,graph:lab.graph,lots:[site])
            terms.actual=true;terms.tax=0
        }
        mutating func run(_ hours:Int,profit:Int64) {
            for _ in 0..<hours {
                terms.hour+=1
                firm.ledger=CompanyStatement(opening:site.cash,outside:max(0,profit),payroll:max(0,-profit))
                firm.settle(&site,conditions:terms,skill:1,closingAssets:0)
                site.enterprise=firm
            }
        }
    }

    @Test func procurementIsNotLaborDemand()throws {
        for kind in [Use.retail,.warehouse] {
            var shop=try Shop(kind)
            shop.firm.orders=800;shop.firm.throughput=0
            shop.run(24*7,profit:15_000)
            #expect(shop.site.availableJobs==100 && shop.firm.hiring==1)
            #expect(shop.firm.valid)
        }
        var plan=try Shop()
        plan.terms.actual=false
        plan.run(24*30,profit:-45_000)
        #expect(plan.firm.staffing==nil && plan.firm.solvent && plan.firm.hiring==1)
    }

    @Test func lossStreakShortensBeforeCuttingAndRecoversOnFullDays()throws {
        var shop=try Shop()
        shop.run(24*13,profit:-45_000)
        #expect(shop.site.availableJobs==100 && shop.site.hoursCut==0)
        shop.run(24,profit:-45_000)
        #expect(shop.site.availableJobs==100 && shop.site.hoursCut==20)
        #expect(shop.site.staffedCapacity==80 && shop.site.workers==100)
        shop.run(23,profit:-45_000)
        #expect(shop.site.availableJobs==100 && shop.firm.solvent)
        shop.run(1,profit:-45_000)
        let reduced=shop.firm.hiring
        #expect(reduced>0 && reduced<1 && shop.firm.valid)
        shop.run(24,profit:-1)
        #expect(shop.firm.hiring==reduced)
        shop.site.cash=3_000_000
        shop.run(24*6,profit:10_000)
        #expect(shop.firm.hiring==reduced && shop.site.hoursCut==20)
        shop.run(24,profit:10_000)
        #expect(shop.firm.hiring==reduced && shop.site.hoursCut==0)
        shop.run(24*7,profit:10_000)
        #expect(shop.firm.hiring>reduced && shop.firm.valid)
    }

    @Test func legacyAndIncompleteDaysNeedNewEvidence()throws {
        var shop=try Shop()
        shop.firm.struggles=20;shop.firm.hiring=0.5
        shop.terms.hour=1
        shop.run(23,profit:-10_000)
        #expect(shop.firm.staffing?.earnings.isEmpty==true && shop.firm.hiring==0.5)
        shop.run(24*13,profit:-10_000)
        // A single late receipt exactly covers all prior hourly losses.
        shop.run(23,profit:-10_000)
        shop.run(1,profit:230_000)
        #expect(shop.firm.restructuringDays==0 && shop.site.hoursCut==0)
        shop.site.workers=39
        shop.run(24*7,profit:10_000)
        #expect(shop.firm.hiring==0.5)
        shop.site.workers=40
        shop.run(24*6,profit:10_000)
        #expect(shop.firm.hiring==0.5)
        shop.run(24,profit:10_000)
        #expect(shop.firm.hiring>0.5)
        shop.site.customization?.jobs=1
        #expect(shop.site.availableJobs==1)
    }

    @Test func creditClockRequiresAnUninterruptedMonth()throws {
        var shop=try Shop()
        shop.site.cash = -5_000_000
        shop.run(719,profit:-1)
        #expect(shop.firm.solvent && shop.firm.staffing?.overdueHours==719)
        shop.site.cash = -4_600_000
        shop.run(1,profit:0)
        #expect(shop.firm.solvent && shop.firm.staffing?.overdueHours==0)
        shop.run(719,profit:-1)
        var protected=shop
        protected.site.customization?.protectedLease=true
        protected.run(1,profit:-1)
        #expect(protected.firm.solvent)
        shop.run(1,profit:-1)
        #expect(shop.firm.insolventSince==1440 && shop.site.availableJobs==0)
        shop.terms.hour+=360
        shop.firm.begin(shop.site,shop.terms)
        #expect(shop.firm.solvent && shop.firm.tenants==2 && shop.firm.staffing==nil)
        #expect(shop.firm.struggles==0 && shop.firm.hiring==0.35)
    }

    @Test func partialReviewSurvivesDenseArchiveAndInvalidHoursAreRejected()throws {
        var lab=try MotorLab([.retail,.apartment])
        var shop=try Shop()
        shop.site=lab.city.town.lots[0]
        shop.terms.hour=shop.site.id%24
        shop.run(24*13+23,profit:-100)
        lab.city.town.lots[0]=shop.site
        lab.city.town.hour=shop.terms.hour
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(lab.city,to:file,mode:.dense)
        let copy=try WorldFile.read(file)
        var resumed=shop
        resumed.site=copy.town.lots[0]
        resumed.firm=try #require(resumed.site.enterprise)
        #expect(resumed.firm==shop.firm)
        shop.run(1,profit:-100);resumed.run(1,profit:-100)
        #expect(shop.firm==resumed.firm && resumed.site.hoursCut==20)
        let data=try JSONEncoder().encode(shop.firm)
        var object=try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
        var review=try #require(object["staffing"] as? [String:Any])
        review["hours"]=24;object["staffing"]=review
        let bad=try JSONDecoder().decode(Enterprise.self,from:JSONSerialization.data(withJSONObject:object))
        #expect(!bad.valid)
        lab.city.town.lots[0].enterprise=bad
        #expect(throws:Violation.self){try lab.city.town.validate()}
        // A valid-looking future clock would otherwise suppress all reviews
        // until that hour, even if a loaded company kept losing money.
        lab.city.town.lots[0].enterprise=shop.firm
        #expect(shop.firm.staffing?.lastHour==lab.city.town.hour+1)
        #expect(throws:Violation.self){try lab.city.town.validate()}
        lab.city.town.hour+=1
        try lab.city.town.validate()
        object["staffing"]=nil
        let legacy=try JSONDecoder().decode(Enterprise.self,from:JSONSerialization.data(withJSONObject:object))
        #expect(legacy.valid && legacy.staffing==nil && legacy.hiring==shop.firm.hiring)
    }

    @Test func staleAndOverflowingSamplesDoNotInventProfit()throws {
        var shop=try Shop()
        shop.run(24*13,profit:-1)
        var w=try #require(shop.firm.staffing)
        let day=w
        _=w.record(shop.site,hour:312,profit:100,hiring:1,overdrawn:true)
        #expect(w==day)
        _=w.record(shop.site,hour:314,profit:Int64.max,hiring:1,overdrawn:false)
        #expect(w.lossDays==0)
        _=w.record(shop.site,hour:315,profit:1,hiring:1,overdrawn:false)
        #expect(w.valid && w.earnings.isEmpty && w.hours==0)
        shop.run(24*17,profit:1)
        #expect(shop.firm.staffing?.monthInSurplus==true)
        shop.run(24*2,profit:-100)
        #expect(shop.firm.staffing?.monthInSurplus==false && shop.firm.staffing?.earnings.count==30)
    }
}
