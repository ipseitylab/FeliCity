import Foundation
import Testing
import simd
@testable import Felicity

@Suite(.serialized)
struct HealthFinanceTests {
    @Test func insuranceAtDistrictLimitSurvivesSaveAndReload() throws {
        let lab = try MotorLab([.apartment, .office])
        var city = lab.city
        city.town.districts = Array(repeating: District(), count: Town.districtLimit)
        let last = Town.districtLimit - 1
        _ = try city.town.adjustDistrict(last, at: city.town.lots[0].center, radius: 30, territory: city.land.territory)
        for _ in 0..<24 {
            city.town.hour += 1
            let reconciled = city.reconcilePeople(lab.graph, advance: true)
            try #require(reconciled)
        }
        let ledger = try #require(city.town.healthFund)
        #expect(ledger.lastDay(city.town.hour, ward: last).premium.insured > 0)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: url) }
        try WorldFile.write(city, to: url)
        let loaded = try WorldFile.read(url)
        #expect(loaded.town.healthFund == ledger)
        #expect(loaded.town.lots[0].district == last)

        var item = MedicalLedger.Item(hour: 1)
        for id in 0..<Town.districtLimit { item.districts[id] = HealthSpending() }
        #expect(item.valid)
        item.districts[0] = nil
        item.districts[Town.districtLimit] = HealthSpending()
        #expect(!item.valid)
    }

    @Test func exactRebalancingAndDistrictInheritance()throws {
        let original=InsuranceShares()
        for payer in CarePayer.allCases {
            for amount in -1...101 {
                let v=original.setting(payer,to:amount)
                #expect(v.valid && v[payer]==clamp(amount,0,100))
                for lock in CarePayer.allCases where lock != payer {
                    let q=original.setting(payer,to:amount,locking:lock)
                    #expect(q.valid && q[lock]==original[lock] && q[payer]==clamp(amount,0,100-original[lock]))
                }
            }
        }
        var t=Town()
        let city=InsuranceShares(patient:19,employer:44,government:37)
        let local=InsuranceShares(patient:7,employer:63,government:30)
        let a=OrdinanceEdit.shares(nil,nil,city),b=OrdinanceEdit.medicine(2,nil,.publicInsurance)
        let c=OrdinanceEdit.shares(2,nil,local)
        a.apply(to:&t);b.apply(to:&t);c.apply(to:&t)
        #expect(t.insurance(2)==local && t.insurance(1)==city && t.insurance()==city)
        b.apply(to:&t,reverse:true)
        #expect(t.insurance(2)==city)
        b.apply(to:&t)
        #expect(t.insurance(2)==local)
        let invalid=InsuranceShares(patient:90,employer:32,government:1)
        OrdinanceEdit.shares(2,local,invalid).apply(to:&t)
        #expect(t.insurance(2)==local)
        c.apply(to:&t,reverse:true);b.apply(to:&t,reverse:true);a.apply(to:&t,reverse:true)
        #expect(t.council==nil && t.districts[2].insurance==nil)
    }
    @Test func noEmployerHasNoPublicTopUp()throws {
        let mix=InsuranceShares(patient:28,employer:32,government:40)
        let full=CoverageTerms(subscriber:.employed,policy:.publicInsurance,shares:mix)
        let reduced=CoverageTerms(subscriber:.individual,policy:.publicInsurance,shares:mix)
        let official=CoverageTerms(subscriber:.civilService,policy:.publicInsurance,shares:mix)
        #expect(full.covered==72 && reduced.covered==40 && official.covered==72)
        #expect(full.premium.resident==28 && reduced.premium.resident==19)
        #expect(full.premium.total==100 && reduced.premium.total==59)
        #expect(reduced.premium.publicCost==40 && full.premium.publicCost==40)
        #expect(full.premium.employer==32 && official.premium.employer==0)
        #expect(official.premium.publicCost==72 && official.premium.civil==32)
        let lab=try MotorLab([.tower,.office,.police,.clinic,.school])
        var t=lab.city.town
        t.lots[0].district=2;t.districts[2].health = .publicInsurance
        t.districts[2].insurance=mix
        t.council=CouncilPolicy(health:.marketCare)
        var people:Population=[Resident(1,1,0,37*365,200000,2,29,1),
            Resident(2,1,2,42*365,200000,2,29,1),Resident(3,1,3,29*365,200000,2,29,1),
            Resident(4,1,5,41*365,200000,2,29,1),Resident(5,1,5,10*365,200000,2,29,1)]
        let fee=Specialty.emergencyCare.tariff
        var bill:Int64=0,pool:Int64=0
        let opening=t.lots[3].cash
        for (i,expected) in [reduced,full,official,full,reduced].enumerated(){
            let p=people[i]
            #expect(t.healthCover(p)==expected)
            t.clinicalResponse(p.number,base:3,home:3,people:&people,defaultGain:14,expense:&bill)
            let v=try #require(t.healthFund?.latest)
            #expect(v.valid && v.contract==expected && v.subsidy==expected.refund(fee))
            #expect(v.patient==fee-v.subsidy && v.patient==p.savings-people[i].savings)
            pool+=v.subsidy
        }
        #expect(bill==0 && t.lots[3].cash-opening==5*fee)
        #expect(t.healthFund?.outlays==pool && t.healthFund?.balance == -pool)
        #expect(t.healthFund?.lastDay(t.hour,ward:2).cases==5 && t.healthFund?.lastDay(t.hour,ward:0).cases==0)
        t.districts[2].health = .universalCare
        t.clinicalResponse(1,base:3,home:0,people:&people,defaultGain:1,expense:&bill)
        #expect(bill==fee && t.healthFund?.latest?.subsidy==fee && t.healthFund?.balance == -pool)
        t.districts[2].health = .marketCare
        t.clinicalResponse(1,base:3,home:0,people:&people,defaultGain:1,expense:&bill)
        #expect(bill==fee && t.healthFund?.latest?.subsidy==0 && t.healthFund?.valid==true)
    }
    @Test func residentPayrollCityAndInsuranceFundReconcile()throws {
        let lab=try MotorLab([.tower,.apartment,.office,.police,.courthouse,.school])
        var city=lab.city
        let ratio=InsuranceShares(patient:21,employer:57,government:22)
        city.town.council=CouncilPolicy(insurance:ratio)
        var totals=HealthPremium()
        var funds:Int64=0
        for _ in 0..<24 {
            city.town.hour+=1
            let ok=city.reconcilePeople(lab.graph,advance:true)
            try #require(ok)
            let a=try #require(city.census.settlement)
            let ledger=try #require(city.town.healthFund)
            let p=try #require(ledger.recent.last?.all.premium)
            #expect(a.residual==0 && a.premiums ?? 0 == p.resident)
            #expect(p.valid && ledger.valid)
            #expect(p.resident==Int64(p.independent*9+(p.insured-p.independent)*21))
            #expect(p.government==Int64(p.insured*22))
            #expect(p.civil==Int64(p.officials*57))
            #expect(p.employer==Int64((p.insured-p.independent-p.officials)*57))
            #expect(city.town.lots.reduce(Int64.zero){$0+($1.settlement?.insurance ?? 0)}==p.employer)
            var book=CivicJournal()
            city.town.businesses(&book,graph:lab.graph,individuals:true)
            for site in city.town.lots where site.trading {
                let v=try #require(site.enterprise?.ledger)
                #expect(v.insurance==site.settlement?.insurance && v.residual==0)
            }
            var noPlan=city.town;noPlan.healthFund=nil
            try city.town.close(book,households:a,land:city.land)
            try noPlan.close(book,households:a,land:city.land)
            #expect(city.town.expenses-noPlan.expenses==p.publicCost*24)
            #expect(city.town.closing?.residual==0)
            totals.merge(p);funds+=p.total
        }
        #expect(totals.employer>0 && totals.civil>0 && totals.independent>0 && totals.resident>0)
        #expect(city.town.healthFund?.balance==funds)
        #expect(city.town.healthFund?.lastDay(city.town.hour).premium==totals)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let restored=try WorldFile.read(url)
        #expect(restored.town.healthFund==city.town.healthFund && restored.town.insurance()==ratio)
    }
}
