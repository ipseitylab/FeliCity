import Foundation
import Testing
import simd
@testable import Felicity

struct CalendarTests {
    @Test func playbackMatchesAllRatesAndRefreshIntervals() {
        for rate:Float in [0.1,0.5,1,2,5,10] {
            for hz in [24,30,60,90,120,144,240] {
                var clock=PlaybackClock(),ticks=0
                var residual=0.0
                clock.sample(at:100,speed:rate)
                for frame in 1...8*hz {
                    let jitter=frame.isMultiple(of:2) ? 0.0:0.23
                    clock.sample(at:100+(Double(frame)+jitter)/Double(hz),speed:rate)
                    while true {
                        let batch=PlaybackClock.steps(rate,trafficResidual:residual)
                        guard clock.consume(batch) else{break}
                        ticks+=batch
                        residual+=Double(batch)*SimulationWorker.quantum
                        if residual+1e-7>=0.1 {residual=max(0,residual-0.1)}
                        #expect(residual<0.1)
                    }
                }
                #expect(ticks==Int((rate*8*Float(CityCalendar.ticksPerSecond)).rounded()))
                #expect(clock.pending<1e-6)
            }
        }
    }

    @Test func playbackRetainsFractionsButExcludesPauseAndLoadTime() {
        var clock=PlaybackClock()
        clock.sample(at:10,speed:1)
        clock.sample(at:10.01,speed:1)
        clock.sample(at:10.015,speed:10)
        #expect(abs(clock.pending-0.06)<1e-9)
        clock.rebase(at:301)
        clock.sample(at:301.04,speed:0.5)
        let paid=clock.consume(2)
        #expect(paid && clock.pending<1e-9)
        clock.rebase()
        clock.sample(at:999,speed:10)
        #expect(clock.pending<1e-9)
        clock.sample(at:999.008,speed:10)
        clock.sample(at:999.016,speed:10)
        let fast=clock.consume(4)
        #expect(fast && clock.pending<1e-9)
        for i in 1...50 {clock.sample(at:1000+Double(i),speed:10)}
        #expect(clock.pending<=1.16)
    }

    @Test func slowingPlaybackReplacesOversizedJobs() {
        var clock=PlaybackClock()
        clock.sample(at:10,speed:10)
        clock.sample(at:10.0155,speed:10)
        clock.sample(at:10.0655,speed:0.1)
        #expect(abs(clock.pending-0.16)<1e-8)
        for _ in 0..<4 {
            let committed=clock.consume(1)
            #expect(committed)
        }
        #expect(clock.pending<1e-8)
        let state=City(land:flatLab(),plan:Plan())
        var queue=FrameSchedule()
        for steps in [1,2,4,1] {queue.note(Advance(state:state,waterSteps:steps))}
        let initial=queue.generation
        queue.retime(from:10,to:5)
        #expect(queue.generation != initial && queue.ready.map(\.waterSteps)==[1,2])
        queue.retime(from:5,to:0.1)
        #expect(queue.ready.map(\.waterSteps)==[1])
        let ticket=queue.generation
        queue.retime(from:0.1,to:10)
        #expect(queue.generation==ticket && queue.ready.count==1)
        #expect(queue.horizon(state,speed:10)==6)
    }

    @Test func clockDoesNotDriveStreetMotion()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-280,0],[280,0]],.preset(.avenue),land)
        let graph=StreetGraph(plan,try Network(plan))
        let a=try #require(graph.closest([-220,0])),b=try #require(graph.closest([220,0]))
        let road=try #require(graph.drive(a,b,profile:TravelProfile()))
        var trips=[Float]()
        for rate in CalendarRate.allCases {
            var c=City(land:land,plan:plan)
            c.calendar.rate=rate
            let added=c.traffic.add(road,origin:0,to:0,kind:0,rate:11,model:.cirrus)
            try #require(added)
            for _ in 0..<500 {
                let end=c.calendar.advance(1)
                #expect(!end)
                c.tickTraffic(0.04,graph)
            }
            trips.append(try #require(c.traffic.running.first?.distance))
            #expect(abs(c.traffic.simulationTime-20)<0.001)
            #expect(c.calendar.minute==20*rate.rawValue/60)
        }
        #expect(Set(trips).count==1 && trips[0]>180)
    }
    @Test func minuteAndShadowsAreContinuousAtMidnight()throws {
        let env=Town().environment
        for day in [0,89,364,365,5000] {
            let midnight=env.sun(day*24+24)
            let before=env.sun(day*24+23,fraction:0.99999)
            #expect(distance(midnight,before)<0.00002)
        }
        var c=CityCalendar(rate:.wallTime,within:CityCalendar.units-1)
        c.rate = .balanced
        let close=c.advance(1)
        #expect(close && c.within==29)
        c.rate = .growth
        let further=c.advance(25)
        #expect(!further && c.within==3029 && c.minute==2)
    }
    @Test func scheduledTripsSurviveCalendarEditsAndSaving()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-180,0],[180,0]],.preset(.avenue),land)
        var c=City(land:land,plan:plan)
        let graph=StreetGraph(plan,try Network(plan))
        let a=try #require(graph.closest([-130,0])),b=try #require(graph.closest([123,0]))
        let road=try #require(graph.footpath(a,b,rules:[:],closures:[]))
        let booked=c.traffic.add(road,origin:1,to:2,kind:4,rate:1.35,passenger:3)
        try #require(booked)
        c.traffic.setDeparture(c.town.hour,30,actor:3)
        c.traffic.separateDepartures()
        let timestamp=try #require(c.traffic.departures?.last?.driver?.dueAt)
        c.calendar.within=19*1500+67
        let clock=c.clockLabel
        c.calendar.rate = .growth
        c.tickTraffic(0.1,graph)
        #expect(c.clockLabel==clock && c.traffic.running.isEmpty && c.traffic.assignedPeople.contains(3))
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(c,to:file)
        var resumed=try WorldFile.read(file)
        #expect(resumed.calendar==c.calendar && resumed.traffic.departures?.last?.driver?.dueAt==timestamp)
        resumed.calendar.within=timestamp%CityCalendar.units
        resumed.tickTraffic(0.1,graph)
        #expect(resumed.traffic.running.count==1 && resumed.traffic.departures==nil)
        #expect(resumed.traffic.running.first?.driver?.dueAt==nil)
    }
}
