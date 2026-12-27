import Foundation
import Testing
import simd
@testable import Felicity

@Suite(.serialized)
struct TravelPolicyTests {
    @Test func shortageScarcityEventAndPriceCompetition()throws {
        var t=Town(sandbox:true)
        t.hour=12
        var rules=HailRules()
        let p=V2(1840,40)
        var market=HailCatchment(t,Traffic())
        market.spread=1000
        market.supply[HailPulse.zone(p)]=3
        market.ask(p)
        let low=market.quote(.ownerApp,rules:rules,pickup:p,driverDistance:520,priority:false)
        #expect(low.remote==12 && low.peak==0 && low.shortage==0)
        for _ in 0..<4 {market.ask(p)}
        let high=market.quote(.ownerApp,rules:rules,pickup:p,driverDistance:2000,priority:true)
        #expect(high.factor>low.factor && high.priority>0 && high.shortage>0)
        market.current.visitors=15
        market.supply[HailPulse.zone(p)]=13
        let relief=market.quote(.ownerApp,rules:rules,pickup:p,driverDistance:2000,priority:true)
        #expect(relief.factor<high.factor)
        let lab=try MotorLab([.stadium,.apartment,.office])
        t=lab.city.town;t.hour=18
        t.market.festival=15
        t.market.performance=TicketOffice(kind:.stadiumGame,venue:1,capacity:420,price:32,visitors:360,receipts:1_152_000)
        let event=HailCatchment(t,Traffic())
        let venue=t.lots[0].center
        rules.priceLimit=135
        let surge=event.quote(.visitorApp,rules:rules,pickup:venue,driverDistance:1600,priority:true)
        #expect(surge.factor==135 && surge.peak>0 && surge.event>0)
        let meter=event.quote(.taxiApp,rules:rules,pickup:venue,driverDistance:2000,priority:true)
        #expect(meter.factor==100)
        rules.dynamic=false
        #expect(event.quote(.visitorApp,rules:rules,pickup:venue,driverDistance:6000,priority:true).factor==rules.fareFactor)
    }
    @Test func visitingDriverNeedsRoadAndSettlesNoLocalIncome()throws {
        let lab=try MotorLab([.apartment,.apartment,.apartment,.office],step:154)
        var c=lab.city
        let g=lab.graph
        let addresses=Dictionary(uniqueKeysWithValues:c.town.lots.map{($0.id,g.address($0)!)})
        let r=try #require(c.people.first{$0.home==2 && $0.years>=20 && $0.savings>3000})
        var tariff=TaxiTariff()
        tariff.network.owners=false
        tariff.network.salesRate=6
        tariff.network.allowOutside=true
        let edit=OrdinanceEdit.hire(TaxiTariff(),tariff)
        edit.apply(to:&c.town)
        let closed=CabDispatch(town:c.town,addresses:addresses,traffic:c.traffic,limit:6,people:c.people)
        #expect(closed.stations.isEmpty)
        c.town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:1,far:false)]
        c.town.hour=8
        let t=c.town,treasury=t.roadIncome
        var pool=CabDispatch(town:t,addresses:addresses,traffic:c.traffic,limit:6,people:c.people)
        #expect(pool.market.current.visitors>0)
        let booked=pool.send(r,from:t.lots[1],to:t.lots[3],pickup:addresses[2]!,drop:addresses[4]!,
                             t:t,graph:g,traffic:&c.traffic,closed:[],land:c.land)
        try #require(booked)
        let job=try #require(c.traffic.running.first?.driver?.cab)
        #expect(job.channel == .visitorApp && job.pricing?.consumption==6 && job.valid)
        #expect(c.traffic.running.first?.roadUser == .rideHail)
        c.holdPassengers(since:0);c.syncShifts()
        #expect(c.town.ownerDrivers==nil && c.traffic.cabBalanced)
        edit.apply(to:&c.town,reverse:true)
        let after=CabDispatch(town:c.town,addresses:addresses,traffic:c.traffic,limit:6,people:c.people)
        #expect(after.market.current.visitors==0)
        for _ in 0..<2400 where c.traffic.transfers==nil {c.tickTraffic(0.25,g)}
        c.ingestReceipts();c.ingestReceipts()
        let book=c.traffic.cabs.online
        let tax=Int64(job.quote*6/100)
        #expect(book.outside==1 && book.consumption==tax && tax>0)
        #expect(book.withheld==0 && (book.exported ?? 0)>0 && book.residual==0)
        #expect(c.traffic.cabBalanced && c.town.roadIncome==treasury+tax)
    }
    @Test func sharedMetroHallsUseRealCivilServicePositions()throws {
        var c=try StationInspection.junction()
        let g=StreetGraph(c.plan,try Network(c.plan,land:c.land))
        let open=c.town.metroWatch(enabled:true)
        #expect(open.teams.count==Set(open.teams.map(\.key)).count)
        #expect(open.teams.count<c.town.rapid.stations.count && open.posts>0)
        let baseline=MobilityIndex.services(c.town,g)
        let off=c.town.metroWatch()
        #expect(off.teams.isEmpty)
        let ordinance=OrdinanceEdit.security(false,true)
        ordinance.apply(to:&c.town)
        let after=MobilityIndex.services(c.town,g)
        #expect(zip(baseline,after).contains{$0.access<$1.access})
        #expect(c.town.metroWatch().policeCars>=1 && c.town.metroWatch().equipment>0)
        ordinance.apply(to:&c.town,reverse:true)
        #expect(c.town.metroWatch().posts==0)
    }
    @Test func metroPayrollIsInHouseholdAndCityAccounts()throws {
        let lab=try MotorLab([.apartment,.apartment,.apartment,.apartment,.apartment,.apartment])
        var c=lab.city
        let net=try Network(c.plan,land:c.land)
        let tool=TrackEngineer(land:c.land,lines:Railway(),network:net)
        let route=try tool.design([RailAnchor(point:[-292,-30],tier:.subsurface),RailAnchor(point:[175,-30],tier:.subsurface)])
        try c.town.openRail(route,color:0x2479a9,charge:false)
        OrdinanceEdit.security(false,true).apply(to:&c.town)
        var paid=false
        // Each resident receives pay once per day in a staggered hourly cohort.
        c.town.hour=23
        for _ in 0..<25 {
            _=try c.advanceClock(lab.graph,network:net)
            if (c.town.screeners?.payroll ?? 0)>0 {paid=true}
            #expect(Endurance.employmentMatches(c.town))
            #expect(c.town.closing?.residual==0 && c.census.settlement?.residual==0)
        }
        #expect(paid)
        var missingStationJobs=c.town
        missingStationJobs.screeners=nil
        #expect(!Endurance.employmentMatches(missingStationJobs))
        #expect(c.people.contains{$0.employer>=1_350_000_000})
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:path)}
        try WorldFile.write(c,to:path)
        var loaded=try WorldFile.read(path)
        #expect(loaded.town.screeners==c.town.screeners && loaded.people==c.people)
        // Saved columns and a usable job index are independent. Inspect
        // the station team before an hourly settlement can rebuild it.
        let stationJob=try #require(c.people.first(where:{$0.employer>=1_350_000_000})).employer
        let screeners=c.people.filter{$0.employer==stationJob}
        for i in screeners.indices {
            #expect(loaded.people.member(stationJob,index:i,employed:true)==screeners[i])
        }
        #expect(loaded.people.member(stationJob,index:screeners.count,employed:true)==nil)
        OrdinanceEdit.security(true,false).apply(to:&loaded.town)
        _=try loaded.advanceClock(lab.graph,network:net)
        #expect(loaded.town.screeners==nil && !loaded.people.contains{$0.employer>=1_350_000_000})
    }
}

