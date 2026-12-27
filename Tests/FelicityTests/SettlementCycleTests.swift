import Foundation
import simd
import Testing
import SwiftUI
@testable import Felicity

struct SettlementCycleTests {
    @Test func fibreAndHandsetsHaveIndependentMeters()throws{
        let a=try RadioTests().service([])
        let supplied=try #require(a.lots[0].delivery)
        #expect(supplied.signal==0 && supplied.businessAccess>0.99)
        #expect((supplied.fixedKbps ?? 0)>0 && (a.reports?[.telemetry].used ?? 0)>0)
        let dark=try RadioTests().service([],fibre:false)
        #expect(dark.lots[0].delivery?.businessAccess==0)
        #expect(dark.reports?[.telemetry].used==0)
        let backup=try RadioTests().service([.satelliteEarth],fibre:false)
        let link=try #require(backup.lots[0].delivery)
        #expect(link.fixedKbps==0 && link.businessAccess>0.1 && link.network?.speech==0)
        #expect(backup.reports?[.telemetry].used==0)
    }
    @Test func loopCanMeterSeparateFibreCabinets()throws {
        let land=flatLab()
        var p=Plan()
        let s=Section()
        for z:Float in [-460,0,460] {try p.make(.straight,[[-960,z],[960,z]],s,land)}
        for x:Float in [-890,-620,610,890] {try p.make(.straight,[[x,-520],[x,520]],s,land)}
        let g=StreetGraph(p,try Network(p))
        let distribution=g.routing
        #expect(distribution.peers.count>distribution.exits.count)
        var meter=UtilityPass(distribution)
        for (k,supply) in distribution.peers {meter.values[k].local=supply}
        for i in meter.values.indices where distribution.hasFibre(i) {meter.values[i].ordinary=300000}
        try meter.execute(distribution,.telemetry)
        #expect(meter.audit.requested==meter.audit.used && meter.audit.residual==0)
        for i in meter.edges.indices {#expect(abs(meter.edges[i])<=distribution.ducts[i].data)}
    }
    @Test func taxAppliesToNetReceiptsAndCapitalBalances()throws{
        let m=try MotorLab([.tech])
        var site=m.city.town.lots[0],e=Enterprise()
        var terms=TradeConditions(hour:13,graph:m.graph,lots:[site])
        terms.tax=15;terms.actual=true
        e.ledger=CompanyStatement(opening:site.cash,materials:100_000)
        e.settle(&site,conditions:terms,skill:1,closingAssets:0)
        #expect(e.lossCarry==100_000 && e.ledger.tax==0)
        terms.hour+=1
        e.ledger=CompanyStatement(opening:site.cash,outside:132_000)
        e.settle(&site,conditions:terms,skill:1,closingAssets:0)
        #expect(e.ledger.tax==4800 && e.lossCarry==0)
        #expect(e.ledger.residual==0 && site.cash==e.ledger.closing)
        terms.hour=24*20+site.id%24
        e.ledger=CompanyStatement(opening:1_000_000_000,outside:50_000)
        e.settle(&site,conditions:terms,skill:1,closingAssets:0)
        #expect(e.ledger.investment<0 && e.ledger.residual==0)
        #expect(e.ledger.profit==42_500)
        #expect(e.valid)
    }
    @Test func handlingRequiresRealReceiptsAndStaff()throws{
        let m=try MotorLab([.warehouse,.warehouse,.retail])
        var pool=Fulfilment(),firms=Array(repeating:Enterprise(),count:3)
        var local=m.city.town.lots[0],remote=m.city.town.lots[1]
        local.workers=3;remote.workers=0
        local.reliability=1;remote.reliability=1
        pool.register(0,local);pool.register(1,remote)
        pool.handle(district:local.district,client:2,units:40,value:1_000_000,accounts:&firms)
        pool.handle(district:local.district,client:2,units:40,value:1_000_000,accounts:&firms)
        pool.distribute(&firms)
        #expect(firms[0].ledger.local==18*25_000*24/1000)
        #expect(firms[1].ledger.local==0)
        #expect(firms[0].ledger.local==firms[2].ledger.materials)
    }
}

@MainActor struct ChoiceBookTests {
    @Test func filteringCancelAndCommit() {
        var hits=[Int]()
        let values=[GameOption("Pear","leaf","short",group:"Tools"),GameOption("Quay","ferry","long",group:"Port"),
                    GameOption("Terminal","ferry","wide",group:"Port",enabled:false)]
        let b=ChoiceBook("Shelf",items:values,current:1){hits.append($0)}
        #expect(b.groups==["Tools","Port"] && b.cursor==1)
        b.group="Port";b.query="LONG qu"
        #expect(b.visible==[1])
        b.select(0);b.select(2)
        #expect(hits.isEmpty)
        b.query="";b.move(1)
        #expect(b.cursor==2)
        b.move(-1);b.select(1);b.select(1)
        #expect(hits==[1])
        let other=ChoiceBook("Shelf",items:values,current:nil){hits.append($0)}
        other.close();other.select(0)
        #expect(hits==[1])
    }
}
