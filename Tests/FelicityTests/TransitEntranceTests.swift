import Foundation
import Testing
import simd
import CivicCore
@testable import Felicity

@Suite(.serialized)
struct TransitEntranceTests {
    @Test(arguments:[false,true])
    func brtUsesPhysicalSidewalks(_ elevated:Bool)throws {
        let land=flatLab(4)
        var p=Plan()
        if elevated {
            try p.make(.straight,[[-559,0],[564,0]],.preset(.freeway),land)
            for side:Float in [-1,1] {
                try p.make(.straight,[[-482,39*side],[468,39*side]],.preset(.street),land)
            }
        }
        let bus=p.nextID
        try p.make(.straight,[[-475,0],[460,0]],.busRapidTransit(elevated:elevated),land)
        let n=try Network(p,land:land),g=StreetGraph(p,n)
        var l=Line(id:1,mode:.brt,stops:[[-340,0],[18,0],[330,0]])
        try l.attachPosts(on:p,network:n)
        var t=Town(sandbox:true)
        t.lines=[l];t.prepareTransit(graph:g)
        var links=[FelPortal]()
        let service=MobilityIndex.services(t,g,doors:&links)
        #expect(service.count==3 && links.count==3)
        for i in service.indices {
            let stop=service[i]
            #expect(stop.entranceSide != 0 && stop.run>=0)
            let road=g.lanes.runs[Int(stop.run)].road
            if elevated {
                #expect(road != bus && road != 1 && stop.access>33)
                #expect(links[i].seconds>33)
            }else{
                #expect(road==bus && stop.access<30)
                #expect(links[i].run==stop.run)
            }
            #expect(abs(stop.z)>10 && stop.z*links[i].z<0)
            #expect(links[i].platform==i)
            if elevated {
                let servicePost=try #require(l.callsAt?[i])
                let access=try #require(servicePost.entrances?.first)
                #expect(distance_squared([stop.x,stop.z],access.xy)<0.01)
            }
        }
        try t.validateTransit()
        let data=try JSONEncoder().encode(t)
        let again=try JSONDecoder().decode(Town.self,from:data)
        #expect(again.lines.first?.callsAt==l.callsAt)
    }

    @Test func oneWayRoadHasNoReturnTicketsOrFalsePlatforms()throws {
        let land=flatLab()
        var p=Plan(),s=Section.preset(.street)
        s.way = .forward
        try p.make(.straight,[[-430,0],[448,0]],s,land)
        let n=try Network(p,land:land),g=StreetGraph(p,n)
        var line=Line(id:1,mode:.bus,stops:[[-320,0],[0,0],[340,0]])
        try line.attachPosts(on:p,network:n)
        var c=City(land:land,plan:p,town:Town(sandbox:true))
        c.town.lines=[line];c.town.lineID=2
        c.reviewTransit(g,network:n)
        let l=c.town.lines[0]
        #expect(l.intact && l.direction == .outboundOnly)
        let schedule=MobilityIndex.services(c.town,g)
        #expect(schedule.count==3 && schedule.allSatisfy{$0.phase>=0 && $0.back<0})
        var posts=RoadsidePlan()
        posts.refreshBus(c.town.lines,p,n)
        #expect(posts.stops.count==3 && posts.stops.allSatisfy{$0.side==1})
        c.town.calls=[StationCall(FelCall(start:28800,line:1,back:1,stop:2,boarded:0,alighted:0,
                                        aboard:0,changing:0,waited:0,earned:0,spare:0))]
        #expect(throws:(any Error).self){try c.town.validateBoardings()}
        c.town.calls=nil
        c.plan.roads[0].section.way = .both
        let both=try Network(c.plan,land:land)
        c.reviewTransit(StreetGraph(c.plan,both),network:both)
        #expect(c.town.lines[0].direction==nil && c.town.lines[0].intact)
    }

    @Test func generatedBusServicesStayOnTheirSpines()throws {
        let sample=try CityGenerator.layout(blocks:13)
        let buses=sample.city.town.lines.filter{$0.mode == .bus}
        #expect(!buses.isEmpty)
        for l in buses {
            let calls=try #require(l.callsAt)
            #expect(l.intact && Set(calls.map(\.road)).count==1)
            #expect(calls.allSatisfy{$0.platforms(for:l,street:sample.graph).count==2})
        }
    }

    @Test func reverseSlotUsesItsActualHalfCycle()throws {
        let c=try StationInspection.junction()
        var l=try #require(c.town.lines.last)
        l.fleet?.headway=151;l.fleet?.offset=77
        let rail=c.town.rapid
        l.dispatches=l.timetable(rail,c.town.hour)
        let tab=try #require(l.dispatches)
        let period=tab.active*tab.interval
        let clock=Double(l.phase(tab,back:false))+Double(period)*0.5+Double(tab.journey-tab.arrivals[1])-4
        let train=try #require(l.positions(rail,clock:clock).first{$0.index==0})
        #expect(train.reverse && train.station && train.ordinal==1 && train.door == -1)
        #expect(train.runPhase==Int64((77+period/2)%period))
        #expect(Int(train.runPhase)%tab.interval==l.phase(tab,back:true))
    }
}

