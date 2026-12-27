import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@Test func exactHoursAndWaves()throws {
    let dag=try Schedule()
    let all=dag.waves.flatMap{$0}
    #expect(Set(all)==Set(HourPass.allCases))
    #expect(all.last == .audit)
    #expect(all.firstIndex(of:.utilities)!<all.firstIndex(of:.routines)!)
    #expect(all.firstIndex(of:.routines)!<all.firstIndex(of:.trade)!)
    #expect(all.firstIndex(of:.trade)!<all.firstIndex(of:.routing)!)
    for rate in CalendarRate.allCases {
        var c=CityCalendar(rate:rate)
        var ticks=0
        for _ in 0..<24 {
            let k=c.ticksToHour
            #expect(k==rate.secondsPerHour*25)
            let first=c.advance(k-1)
            #expect(!first && c.minute==59)
            let last=c.advance(1)
            #expect(last && c.within==0)
            ticks+=k
        }
        #expect(ticks==rate.minutesPerDay*60*25)
    }
}
@Test func publishedEpochIsolated()async throws {
    var city=try City.alder()
    city.calendar.within=CityCalendar.units-38*city.calendar.rate.rawValue
    let before=city.town.hour,workers=city.town.lots.map(\.workers)
    let world=try BuiltWorld(city)
    let device=try #require(MTLCreateSystemDefaultDevice())
    let task=SimulationWorker(try Solver(device))
    let initial=city.tick
    let k=city.calendar.ticksToHour,part=max(1,k-18)
    let a=try await task.process(city:city,world:world,steps:part)
    #expect(a.state.tick==initial+UInt64(part))
    #expect(a.report==nil && a.state.town.hour==before)
    let b=try await task.process(city:a.state,world:world,steps:k-part)
    #expect(b.report?.timings.valid==true)
    #expect(b.state.town.hour==before+1 && b.state.census.net==b.state.people.count)
    #expect(b.state.town.closing?.residual==0 && b.state.town.reports?.residual==0)
    #expect(b.state.census.settlement?.residual==0 && b.state.traffic.statistics.err==0)
    #expect(city.town.lots.map(\.workers)==workers && city.tick==initial && city.town.hour==before)
    #expect(city.people != b.state.people)
    await #expect(throws:(any Error).self){_ = try await task.process(city:city,world:world,steps:26)}
}
@Test func fastBatchReleasesTripsAtTheirCivilTick()async throws {
    let land=flatLab()
    var plan=Plan()
    try plan.make(.straight,[[-180,0],[180,0]],.preset(.avenue),land)
    var city=City(land:land,plan:plan)
    let world=try BuiltWorld(city),graph=world.streets
    let a=try #require(graph.closest([-130,0])),b=try #require(graph.closest([123,0]))
    let road=try #require(graph.footpath(a,b,rules:[:],closures:[]))
    let booked=city.traffic.add(road,origin:1,to:2,kind:4,rate:1.35,passenger:3)
    try #require(booked)
    // Cover a worker request spanning both a street update and a departure.
    let steps=4
    city.traffic.running[0].driver?.dueAt=city.town.hour*CityCalendar.units+steps*city.calendar.rate.rawValue
    city.traffic.separateDepartures()
    let device=try #require(MTLCreateSystemDefaultDevice())
    let worker=SimulationWorker(try Solver(device))
    let result=try await worker.process(city:city,world:world,steps:steps)
    let trip=try #require(result.state.traffic.running.first)
    let released=try #require(trip.driver?.spawnAt)
    // The first 100 ms street update must precede this departure.
    #expect(abs(released-0.1)<1e-6)
    #expect(result.state.traffic.departures==nil && result.state.tick==UInt64(steps))
}
@Test func hydroSpillwayConservesAndDoesWork()throws {
    var land=Land(bed:Array(repeating:4,count:Land.count),water:Array(repeating:.zero,count:Land.count))
    var works=WaterWorks(id:1,type:.spillway,start:[-60,0],end:[60,0],radius:14,rate:450,crest:13,opening:0.0)
    #expect(works.valid)
    let forebay=land.columns(works.forebay,radius:works.radius)
    let initial=try land.exchangeWater(forebay,volume:2300,tracer:0.42)
    var audit=WaterVariation()
    try land.operate(&works,hour:8,audit:&audit)
    #expect(works.lastVolume==0 && works.lastOutput==0)
    works.opening=0.75
    try land.operate(&works,hour:9,audit:&audit)
    #expect(abs(works.lastVolume-450)<0.005 && audit.hydroKWh>0)
    let final=land.water.reduce(V4.zero,+)
    #expect(abs(Double(final.x)*16-initial.value)<0.01)
    #expect(abs(Double(final.w)*16-initial.mass)<0.01)
    #expect(abs(audit.rounding)<0.001)
    let lower=land.columns(works.tailrace,radius:works.radius)
    #expect(lower.reduce(0){$0+$1.mass}>180)
}
@Test func outletPumpAndTide()throws {
    var land=Land(bed:Array(repeating:4,count:Land.count),water:Array(repeating:.zero,count:Land.count))
    var d=WaterWorks(id:3,type:.pollutingOutlet,start:.zero,end:.zero,radius:12,rate:120)
    var gauge=WaterVariation()
    try land.operate(&d,hour:1,audit:&gauge)
    #expect(abs(gauge.tracer-91.2)<0.01)
    d.type = .drainPump;d.rate=600
    try land.operate(&d,hour:2,audit:&gauge)
    #expect(gauge.removed<=gauge.supplied && gauge.supplied-gauge.removed<0.001)
    d.type = .tideGate
    try land.operate(&d,hour:3,audit:&gauge)
    #expect(d.lastVolume>0)
    try land.operate(&d,hour:9,audit:&gauge)
    #expect(d.lastVolume<0)
}
@Test func sharedGarageAcrossScales()throws {
    let session=try CityGenerator.layout(blocks:7)
    let graph=session.graph
    var city=session.city
    #expect(city.people.validReservations)
    let carOwners=city.people.compactMap{p->Int? in
        if let a=city.people.card(p.number),a.parked>0{return p.number}
        return nil
    }
    #expect(carOwners.count>2000)
    let driver=carOwners[1],claimed=try #require(city.people.card(carOwners[0])?.parked)
    let previous=city.people.card(driver)?.parked
    let conflict=city.people.reserveForDriver(driver,key:Int(claimed))
    #expect(!conflict)
    #expect(city.people.card(driver)?.parked==previous)
    let curb=city.people.reserveForDriver(driver,key:-49370012)
    #expect(curb)
    #expect(city.people.validReservations)
    let recover=city.people.reserveForDriver(driver,key:0)
    #expect(recover)
    #expect(city.people.validReservations)
    var streetDrivers=0
    for _ in 0..<15 {
        try city.advanceClock(graph,stepSeconds:1.5)
        #expect(city.people.validReservations)
        for m in city.traffic.running {
            if let driver=m.driver,let id=driver.passengerID,let slot=driver.parking {
                streetDrivers+=1
                #expect(city.people.card(id)?.parked==Int64(slot.key))
                #expect(city.people.card(id)!.flags&2 != 0)
            }
        }
    }
    #expect(streetDrivers>0)
    let owners=city.traffic.running.compactMap{$0.driver?.passengerID}
    city.traffic.resetFlow();city.ingestReceipts()
    for id in owners {if let c=city.people.card(id) {#expect(c.flags&2==0)}}
    #expect(city.people.validReservations)
}

@Test func precomputedRoutesLeaveEveryLedgerUnchanged() async throws {
    let generated=try CityGenerator.layout(blocks:7)
    let lazy=generated.graph
    var eager=lazy
    eager.mobility=MobilityIndex()
    eager.carriers=CarrierIndex()
    var a=generated.city,b=a
    let before=a.people
    let ready=eager, town=b.town
    await withTaskGroup(of:Void.self){ jobs in
        for _ in 0..<3 { jobs.addTask {ready.mobility.prime(ready,town:town)} }
    }
    let bytes=ready.mobility.bytes
    #expect(bytes>0 && lazy.mobility.bytes==0)
    #expect(b.people==before && b.people.validReservations)
    for _ in 0..<3 {
        try a.advanceClock(lazy,stepSeconds:1.5)
        try b.advanceClock(eager,stepSeconds:1.5)
        #expect(a.traffic.statistics==b.traffic.statistics)
        #expect(a.roadFlow==b.roadFlow)
        #expect(a.people==b.people && a.people.validReservations && b.people.validReservations)
        #expect(a.town.healthFund==b.town.healthFund && a.town.balance==b.town.balance)
    }
    eager.mobility.retire(true)
    eager.mobility.prime(eager,town:b.town)
    #expect(eager.mobility.bytes==0)
    eager.mobility.retire()
    eager.mobility.prime(eager,town:b.town)
    #expect(eager.mobility.bytes>0)
}
