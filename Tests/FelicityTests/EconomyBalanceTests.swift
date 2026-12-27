import CivicCore
import FelicityContracts
import Foundation
import Testing
@testable import Felicity

struct EconomyBalanceTests {
    @Test func workingCapitalUsesAnnualBasisPointsAndKeepsSubcentInterest() throws {
        let lab=try MotorLab([.retail])
        var site=lab.city.town.lots[0]
        var terms=TradeConditions(hour:0,graph:lab.graph,lots:[site])
        terms.actual=true;terms.referenceRate=500;terms.legalCertainty=1
        #expect(terms.loanRate==800)
        var firm=Enterprise()
        var paid:Int64=0
        site.cash = -10_001
        for h in 1...8760 {
            terms.hour=h
            firm.begin(site,terms)
            paid+=firm.ledger.interest
            if h==77 {
                firm.ledger.closing=firm.ledger.opening-firm.ledger.expense
                let data=try PropertyListEncoder().encode(firm)
                firm=try PropertyListDecoder().decode(Enterprise.self,from:data)
                #expect((firm.interestCarry ?? 0)>0 && firm.valid)
            }
        }
        #expect(paid==800 && firm.interestCarry==800*8760)
        site.cash=0
        firm.begin(site,terms)
        #expect(firm.ledger.interest==0)
        site.cash = -100_000_000_000_000_000
        terms.legalCertainty=0;terms.referenceRate=1360
        firm.begin(site,terms)
        let amount=Int128(100_000_000_000_000_000)*2160+800*8760
        #expect(firm.ledger.interest==Int64(amount/87_600_000))
        firm.interestCarry=Enterprise.interestScale
        #expect(!firm.valid)
    }

    @Test func shareholderFundCannotPayTwiceOrFinanceShoppingOnCredit() throws {
        func cycle(cash:Int32,pot:Int64,replay:Bool=false)throws->(FelCycle,FelCycle) {
            var people:Population=[Resident(1,1,0,35*365,cash,1,100,0),
                                   Resident(2,1,0,35*365,cash,1,100,0)]
            func run(_ h:Int32,_ balance:Int64)throws->FelCycle {
                var home=FelPlace()
                home.id=1;home.rent=2200;home.utility=540;home.target=2;home.capacity=2
                home.component=1;home.warmth=1
                var sites=[home],s=FelCycle()
                s.hour=h;s.advance=1;s.serial=2;s.maxTrips=100;s.populationCap=100
                s.dividendFund=balance
                let ok=people.step(&s,&sites)
                try #require(ok)
                #expect(s.dividends>=0 && s.dividends<=balance)
                #expect(Accounts(s).residual==0 && sites[0].consumption==s.shopping)
                return s
            }
            let a=try run(25,pot)
            return (a,try run(replay ? 25:26,pot-a.dividends))
        }
        let (a,b)=try cycle(cash:0,pot:1001,replay:true)
        #expect(a.dividends==500 && b.dividends==0)
        #expect(a.shopping<=a.dividends && b.shopping==0)
        let (low,_)=try cycle(cash:0,pot:0)
        let (rich,_)=try cycle(cash:250_000,pot:0)
        #expect(low.shopping==0 && rich.shopping>low.shopping)
        let (odd,second)=try cycle(cash:0,pot:999)
        #expect(odd.dividends==499 && second.dividends==250)
    }

    @Test func onlySettledDistributionsEnterTheFundAndSurviveReload() throws {
        var lab=try MotorLab([.tech,.apartment])
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:file)}
        lab.city.town.lots[0].cash=1_000_000_000
        lab.city.town.hour=lab.city.town.lots[0].id%24+24
        var terms=TradeConditions(lab.graph,lab.city.town,households:true)
        var t=lab.city.town
        t.exchange.clear(&t.lots,graph:lab.graph,conditions:terms)
        let pot=try #require(t.exchange.dividendFund)
        #expect(pot>0 && t.exchange.posted?.dividends==pot)
        #expect(t.lots[0].enterprise?.ledger.investment == -pot)
        lab.city.town=t
        try WorldFile.write(lab.city,to:file,mode:.dense)
        var restored=try WorldFile.read(file)
        #expect(restored.town.exchange.dividendFund==pot)
        let ok=restored.reconcilePeople(lab.graph)
        #expect(ok && restored.town.exchange.dividendFund==pot)
        terms.actual=false
        t.exchange.clear(&t.lots,graph:lab.graph,conditions:terms)
        #expect(t.exchange.dividendFund==pot)
        var audit=BusinessAudit()
        audit.add(CompanyStatement(closing:1_000_000,investment:1_000_000))
        #expect(audit.dividends==nil && audit.residual==0)
        var bad=Census()
        bad.settlement=Accounts();bad.settlement?.dividends=Int64.max
        #expect(!bad.validCounters)
        t.exchange.dividendFund = -1
        #expect(!t.exchange.validArchive)
        audit.repairBudget=10;audit.repairs=11
        #expect(!audit.validArchive)
    }

    @Test func marketBidsOnlyForConnectedStockAndDoesNotOverspend() throws {
        let lab=try MotorLab([.apartment,.retail,.retail])
        var home=lab.city.town.lots[0],store=lab.city.town.lots[1],other=lab.city.town.lots[2]
        var source=FelPlace()
        source.consumption=10_000;home.settlement=PlaceLedger(source)
        store.workers=10;store.output = .food;other.workers=15;other.output = .food
        var market=HouseholdMarket()
        market.network=[home.road:1]
        market.enroll(home,actual:true,includeSeller:false)
        market.offer(store,price:500,quantity:0)
        #expect(market.clearingPrice(store,ask:500)==500)
        market.offer(store,price:500,quantity:1)
        market.offer(other,price:500,quantity:2)
        let bid=market.clearingPrice(store,ask:500)
        #expect(bid==1400)
        let first=market.allocate(store,price:bid,stock:1,capacity:1)
        #expect(market.clearingPrice(other,ask:500)==bid)
        let next=market.allocate(other,price:bid,stock:3,capacity:2)
        #expect(first.sold==1 && next.sold==2)
        #expect(market.sales[0]?.groceries==4200 && market.leakage==5800)
        var alone=HouseholdMarket()
        alone.enroll(home,actual:true,includeSeller:false)
        other.road=home.road+1
        alone.offer(other,price:100,quantity:1)
        #expect(alone.allocate(other,price:100,stock:1,capacity:1).sold==0)
        #expect(alone.funding==alone.leakage)
    }

    @Test func packingAndReceivingShareLaborAndReconcileToTheCent() throws {
        let lab=try MotorLab([.warehouse,.warehouse,.retail])
        var local=lab.city.town.lots[0],remote=lab.city.town.lots[1]
        local.workers=2;remote.workers=500
        var pool=Fulfilment(),firms=Array(repeating:Enterprise(),count:3)
        pool.register(0,local,network:7);pool.register(1,remote,network:8)
        pool.handle(district:0,network:7,client:2,units:6,value:60_000,accounts:&firms)
        pool.pack(district:0,network:7,client:2,units:10,value:100_000,accounts:&firms)
        pool.pack(district:0,network:7,client:2,units:10,value:100_000,accounts:&firms)
        pool.distribute(&firms)
        #expect(firms[0].ledger.local==1440+600)
        #expect(firms[1].ledger.local==0)
        #expect(firms[2].ledger.materials==firms[0].ledger.local)
    }

    @Test func maintenanceUsesRentAndOnlyConsumesUnusedStock() throws {
        let lab=try MotorLab([.works,.apartment])
        var t=lab.city.town
        t.lots[0].output = .concrete;t.lots[0].workers=100
        t.lots[0].stock=[.concrete:8];t.exchange.mined=8;t.exchange.imports=false
        var home=FelPlace()
        home.leases=Product.concrete.value*4+3
        t.lots[1].settlement=PlaceLedger(home)
        let terms=TradeConditions(lab.graph,t,households:true)
        t.exchange.clear(&t.lots,graph:lab.graph,conditions:terms)
        let audit=try #require(t.exchange.posted)
        #expect(audit.repairBudget==Product.concrete.value && audit.repairs==audit.repairBudget)
        #expect(audit.retail==0 && audit.shoppers==0 && audit.publicContracts==nil)
        #expect(t.lots[0].stock[.concrete]==7 && t.exchange.consumed==1)
        #expect(audit.validArchive && t.exchange.balance==t.exchange.stock(t.lots))
        t.lots[1].settlement=nil
        t.exchange.clear(&t.lots,graph:lab.graph,conditions:terms)
        #expect(t.exchange.posted?.repairs==nil && t.lots[0].stock[.concrete]==7)
    }

    @Test func continuedDeficitsUseCurrentPayrollNotOriginalHeadcount() throws {
        let lab=try MotorLab([.warehouse])
        var l=lab.city.town.lots[0]
        l.id=24;l.customization=PropertyRules(jobs:100);l.workers=50
        var w=StaffingReview(lastHour:0),hiring:Float=0.5
        for h in 1...480 {
            let daily=h%48<24 ? Int64(-300_000):Int64(10_000)
            if w.record(l,hour:h,profit:h%24==0 ? daily:0,hiring:hiring,overdrawn:true) {
                w.adjust(&hiring,jobs:100,dailyCost:1_150_000)
            }
            if h<336 {#expect(hiring==0.5 && !w.shortShift)}
            if h==336 {#expect(hiring==0.5 && w.shortShift)}
        }
        #expect(w.lossDays==1 && w.workout && hiring<0.5 && hiring>=0.01)
        #expect(w.valid)
    }
}
