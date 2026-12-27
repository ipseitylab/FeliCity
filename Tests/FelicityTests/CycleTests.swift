import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct CycleTests {
    func lab(dedicated:Bool=true)throws->(City,Network,StreetGraph) {
        var city=City(land:flatLab(),plan:Plan(),town:Town(sandbox:true))
        var road=Section.preset(.street)
        if dedicated {
            road.customize()
            road.parts=[Strip(.sidewalk),Strip(.nonMotor,direction:-1),Strip(.green),Strip(.drive,direction:-1),
                        Strip(.drive),Strip(.green),Strip(.nonMotor),Strip(.sidewalk)]
        }
        try city.plan.make(.straight,[[-426,0],[420,0]],road,city.land)
        let n=try Network(city.plan,land:city.land),g=StreetGraph(city.plan,n)
        try city.town.zone([-252,18],as:.apartment,in:0,net:n,streets:g,land:city.land,instant:true,edition:.district)
        try city.town.zone([197,18],as:.office,in:0,net:n,streets:g,land:city.land,instant:true,edition:.district)
        city.town.lots[0].residents=42;city.town.reconcile()
        city.town.hour=30
        let bound=city.reconcilePeople(g,advance:true)
        try #require(bound)
        for x:Float in [-201,137] {
            let survey=SidewalkSurvey(city.town,land:city.land,network:n,streets:g)
            let bay=try survey.proposal([x,11],size:.regular)
            let ok=BikeEdit(site:bay,install:true).apply(to:&city.town,reverse:false)
            try #require(ok)
        }
        city.town.environment.wet=0;city.town.environment.snow=0
        city.town.serviceBikes()
        return (city,n,g)
    }
    @Test func bookingWalkRideWalkAndReload()throws {
        var (c,_,graph)=try lab()
        let start=c.town.lots[0],end=c.town.lots[1]
        let i=try #require(graph.address(start)),j=try #require(graph.address(end))
        let initial=try #require(c.town.cycling),lookup=BikeCatchment(initial)
        var booked=false
        for r in c.people where !booked {
            booked=c.traffic.hireRide(r,start:start,end:end,from:i,to:j,mode:3,trip:1,meters:449,
                                      town:&c.town,graph:graph,closed:[],near:lookup)
        }
        try #require(booked)
        #expect(c.town.cycleReport?.total.available==initial.fleet-1)
        #expect(c.town.cycleReport==CycleReport(c.town))
        c.holdPassengers(since:0)
        let ride=try #require(c.traffic.running.first)
        let hire=try #require(ride.driver?.hire)
        #expect(hire.track && ride.kind==4 && ride.stops.count==2)
        #expect(c.town.cycling?.valid==true && c.town.cycling?.busy==0)
        for _ in 0..<1200 where c.traffic.running.first?.kind==4 {c.tickTraffic(0.1,graph)}
        #expect(c.traffic.running.first?.kind==9 && c.town.cycling?.busy==1)
        #expect(c.town.cycling?.valid==true)
        #expect(c.town.cycleReport?.total.parked==initial.fleet-1)
        #expect(c.town.cycleReport==CycleReport(c.town))
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(c,to:file)
        var read=try WorldFile.read(file)
        #expect(read.town.cycling==c.town.cycling && read.traffic.running.first?.driver?.hire==hire)
        for _ in 0..<3900 where !read.traffic.running.isEmpty {read.tickTraffic(0.1,graph)}
        read.ingestReceipts()
        let pool=try #require(read.town.cycling)
        #expect(read.traffic.running.isEmpty && pool.rides==1 && pool.valid)
        #expect(pool.bays[0].parked==initial.bays[0].parked-1 && pool.bays[1].parked==initial.bays[1].parked+1)
        #expect(pool.claims.isEmpty && pool.busy==0)
        #expect(read.town.cycleReport==CycleReport(read.town))
        #expect(read.town.cycleReport?.total.available==initial.fleet)
        let actor=try #require(ride.driver?.passengerID)
        #expect(read.people.card(actor)?.location==Int32(end.id))
        c.traffic.resetFlow();c.ingestReceipts()
        #expect(c.town.cycling?.claims.isEmpty==true && c.town.cycling?.valid==true)
    }
    @Test func policyOnARollingBikeAndRoadWidthUndo()throws {
        var (c,n,g)=try lab()
        let built=try BuiltWorld(c,network:n)
        let source=c.town.lots[0],goal=c.town.lots[1]
        let initial=try #require(c.town.cycling)
        let near=BikeCatchment(initial)
        let i=try #require(g.address(source)),j=try #require(g.address(goal))
        for resident in c.people where c.traffic.running.isEmpty {
            _=c.traffic.hireRide(resident,start:source,end:goal,from:i,to:j,mode:3,trip:1,meters:449,
                                 town:&c.town,graph:g,closed:[],near:near)
        }
        c.holdPassengers(since:0)
        for _ in 0..<1200 where c.traffic.running.first?.kind==4 {c.tickTraffic(0.1,g)}
        try #require(c.town.cycling?.busy==1)
        let original=try #require(c.town.cycling?.claims)
        c.checkBays(built)
        #expect(c.town.cycling?.claims==original)
        let ban=OrdinanceEdit.cycling(nil,nil,CyclePolicy(sharing:.suspended))
        ban.apply(to:&c.town);c.checkBays(built,geometry:false)
        c.ingestReceipts()
        #expect(c.traffic.running.isEmpty && c.traffic.bikeReservationsMatch(c.town.cycling))
        #expect(c.town.cycling?.valid==true && c.town.cycleReport?.total.available==0)
        ban.apply(to:&c.town,reverse:true);c.checkBays(built,geometry:false)
        #expect(c.town.cycleReport?.total.available==initial.fleet)
        let saved=c.plan
        c.plan.roads[0].section = .preset(.freeway)
        let motorway=try BuiltWorld(c)
        c.checkBays(motorway)
        #expect(c.town.cycling?.bays.allSatisfy({$0.strip==nil})==true)
        #expect(c.town.cycling?.valid==true && c.town.cycleReport?.total.closed==2)
        c.plan=saved;c.checkBays(built)
        #expect(c.town.cycling?.bays.allSatisfy({$0.online})==true)
        #expect(c.town.cycleReport?.total.available==initial.fleet && c.town.cycling?.valid==true)
    }
    @Test func fullServicePagesRoundTrip()throws {
        var (c,_,_)=try lab()
        var pool=CycleService()
        let sample=try #require(c.town.cycling?.bays.first)
        let strip=try #require(sample.strip)
        // Reuse a measured stencil to test paging independently of the map.
        for i in 1...CycleService.limit {
            let entry=HireBay(id:i,road:sample.road,side:sample.side,zone:i%2,
                              anchor:sample.anchor,size:sample.size,strip:strip)
            pool.bays.append(entry)
        }
        pool.next=CycleService.limit+1
        pool.balance()
        try #require(pool.valid)
        let extra=HireBay(id:pool.next,road:sample.road,side:sample.side,zone:0,
                          anchor:sample.anchor,size:sample.size,strip:strip)
        #expect(throws:Violation.self) {try pool.install(extra)}
        c.town.cycling=pool;c.town.serviceBikes()
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(c,to:file)
        var pages=[Int]()
        _=try Archive.scan(file){if $0.tag=="CYCL" {pages.append($0.index)}}
        #expect(pages==Array(0..<16))
        let saved=try WorldFile.read(file)
        #expect(saved.town.cycling?.valid==true)
        #expect(saved.town.cycling==c.town.cycling)
        #expect(saved.town.cycleReport?.total.available==sample.quota*CycleService.limit)
    }
    @Test func outOfBoundsReturnIsBilledAtDestinationImmediately()throws {
        var (c,_,_)=try lab()
        c.town.cycling?.bays[1].zone=1
        OrdinanceEdit.cycling(1,nil,CyclePolicy(sharing:.orderly)).apply(to:&c.town)
        c.town.serviceBikes()
        let before=try #require(c.town.cycleReport)
        let a=try #require(c.town.cycling?.bays[0]),b=try #require(c.town.cycling?.bays[1])
        let ride=BikeRide(bicycle:a.bikes.lowerBound,actor:11,from:a.id,to:b.id,pickup:0,drop:b.capacity)
        let held=c.town.reserveBike(ride)
        try #require(held)
        c.town.cancelRide(ride.bicycle)
        #expect(c.town.cycleReport==before)
        let booked=c.town.reserveBike(ride),moving=c.town.beginRide(ride.bicycle)
        try #require(booked && moving)
        c.town.finishRide(ride.bicycle)
        let now=try #require(c.town.cycleReport)
        #expect(now==CycleReport(c.town))
        #expect(now.local(1).outside==1 && now.local(0).outside==0 && now.total.available==before.total.available)
        #expect(now.total.fieldCost==before.total.fieldCost+300 && now.total.safetyLoss>0)
    }
    @Test func educationAndManagementChangeActualParking()throws {
        let (city,n,_)=try lab()
        var pool=try #require(city.town.cycling)
        let a=pool.bays[0],b=pool.bays[1]
        var result=[Int]()
        for (degree,law) in [(Int32(0),ShareRule.open),(4,.open),(0,.orderly)] {
            var wrong=0
            for i in 1...2200 {
                let p=Resident(Int32(i),1,0,21*365,18000,degree,91,0)
                if let ride=a.ticket(p,b,at:45,law,originEducation:nil),ride.drop>=b.capacity {wrong+=1}
            }
            result.append(wrong)
        }
        #expect(result[0]>3*result[1] && result[0]>3*result[2] && result[1]>0)
        for bay in pool.bays {
            let layout=try #require(bay.strip)
            #expect(layout.capacity==10 && layout.stalls.count==12)
            for pose in layout.stalls {
                for t:Float in [-0.91,-0.47,0,0.45,0.92] {
                    let p=pose.point.plane+pose.forward*t
                    #expect(!n.occupied(p,extra:0.086))
                }
            }
        }
        let q=BikeRide(bicycle:a.bikes.lowerBound,actor:42,from:a.id,to:b.id,pickup:0,drop:b.capacity)
        let accepted=pool.reserve(q),departed=pool.depart(q.bicycle)
        #expect(accepted && departed && pool.valid)
        pool.settle(q.bicycle)
        #expect(pool.misplaced==1 && pool.bays[1].outside==1 && pool.valid)
        pool.tidy(Array(repeating:CyclePolicy(sharing:.orderly),count:4),hour:2)
        #expect(pool.tidied==1 && pool.bays[1].outside==0 && pool.valid)
        pool.remove(a.id)
        #expect(pool.valid && pool.fleet==b.quota)
        try pool.install(a)
        #expect(pool.valid && pool.fleet==b.quota+a.quota)
    }
    @Test func fiscalEffectsAndDistrictRules()throws {
        var (c,_,_)=try lab()
        let normal=try #require(c.town.cycleReport?.total)
        let global=OrdinanceEdit.cycling(nil,nil,CyclePolicy(sharing:.orderly,groundOnly:true))
        let local=OrdinanceEdit.cycling(1,nil,CyclePolicy(sharing:.suspended))
        let lot=c.town.lots[0]
        let before=c.town.experience(lot,Catchment()).values
        global.apply(to:&c.town);local.apply(to:&c.town)
        c.town.serviceBikes()
        let after=try #require(c.town.cycleReport?.total)
        #expect(after.daily>normal.daily && after.storageCost>0 && after.fieldCost>0)
        #expect(c.town.cyclePolicy(1).sharing == .suspended && c.town.cyclePolicy(0).sharing == .orderly)
        #expect(c.town.cyclePolicy(1).groundOnly)
        if after.electric>0 {#expect(c.town.experience(lot,Catchment()).values.z>before.z)}
        var bylaw=lot;bylaw.district=1
        #expect(c.town.experience(bylaw,Catchment()).values.y<before.y)
        var other=c.town
        global.apply(to:&other,reverse:true);local.apply(to:&other,reverse:true);other.serviceBikes()
        try c.town.close(CivicJournal(),land:c.land);try other.close(CivicJournal(),land:c.land)
        #expect(c.town.expenses-other.expenses==after.daily-normal.daily)
        #expect(c.town.closing?.residual==0)
    }
}
