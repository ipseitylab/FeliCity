import Foundation
import Testing
import FelicityContracts
import simd
@testable import Felicity

/// Unlike a practice site, this town has a real treasury, passengers, freight,
/// jobs and utilities. Scripts/commute-playtest.sh can save the two rush-hour
/// checkpoints outside the application without touching its installed worlds.
@Suite(.serialized) struct OperatingCityTests {
    /// Find centres of contiguous clear stretches. A former bus pole can sit
    /// too close to a turning lane for the much longer island and its ramps.
    private func stations(_ survey:BusPlatforms.Survey,_ net:Network)->[V2] {
        var slots=[Float](),start:Float?
        // Keep the western entry block free for arriving regional traffic
        // before placing the first of Chengwan's six median platforms.
        for m in stride(from:Float(90),through:survey.axis.length-22,by:0.5) {
            if survey.clear(m,rapid:true) && survey.hasLanding(m,forward:1,network:net) {
                if start==nil {start=m}
            }else if let a=start {
                let middle=a+ceil(m-a-0.5)*0.5
                if let last=slots.last,middle-last<180 {start=nil;continue}
                slots.append(middle)
                start=nil
            }
        }
        return slots.map{survey.axis.point($0).plane}
    }

    private func build(_ p:CityGenerator.Prepared)throws->City {
        var c=p.city
        let t=c.town
        let corridor=try #require(t.lines.firstIndex{$0.mode == .bus})
        let line=t.lines[corridor]
        let served=Set(line.callsAt?.map(\.road) ?? [])
        let road=try #require(c.plan.roads.first{served.contains($0.id)})
        try #require(served.count==1 && t.hour==32 && !t.unlimited)
        // Keep the existing 28.2 m right of way and use doors on the left.
        var design=Section.busRapidTransit(elevated:false)
        let side=[Strip(.sidewalk,width:2.4),Strip(.drive,direction:-1,width:3),
                  Strip(.drive,direction:-1,width:3),Strip(.brtLane,direction:-1,width:3.5,paint:0x90423c)]
        design.parts=side+[Strip(.brtPlatform,width:4.4)]+side.reversed().map{Strip($0.kind,width:$0.width,paint:$0.paint)}
        design.lanes=design.count
        try #require(design.valid && abs(design.half-road.section.half)<0.01)
        let range=RoadRange(road.id,0,Chainage(p.network.design.alignment(road)).length)
        let amend=try c.plan.edit([range],mode:.replace,style:design,land:c.land,net:p.network,town:t)
        let net=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,net)
        let relief=RoadSetbacks(city:p.city,next:net,prior:p.network,changed:served,wider:true)
        try #require(!relief.changed && amend.cost>0)
        try c.town.pay(amend.cost)
        amend.apply(to:&c.town)
        let next=try #require(c.plan.roads.first{$0.id==road.id})
        let survey=try #require(BusPlatforms.Survey(next,net))
        var express=Line(id:line.id,mode:.brt,stops:stations(survey,net),
                         vehicles:8,fare:120,paint:0x067c79,name:"B1 · 中轴快线")
        express.fleet=LineFleet(dwell:20,vehicle:.brtExpress,headway:180,offset:0)
        try express.attachPosts(on:c.plan,network:net)
        c.town.lines[corridor]=express
        for i in c.town.lines.indices {
            switch c.town.lines[i].mode {
            case .train:
                c.town.lines[i].fleet=LineFleet(vehicle:.commuter,peakService:true)
                c.town.lines[i].name="S1 · 东城市域线"
            case .subway:c.town.lines[i].name=i==3 ? "M1 · 东西线":"M2 · 南北线"
            case .bus:c.town.lines[i].name="16 · 市府路"
            default:break
            }
        }
        try c.renew(g,previous:p.graph,network:net)
        c.town.prepareTransit(graph:g)
        c.town.displayName="澄湾"
        try c.town.validate()
        let rapid=c.town.lines[corridor]
        try #require(rapid.stops.count==6 && rapid.seatCount==142 && rapid.intact)
        for stop in rapid.callsAt ?? [] {#expect(stop.platforms(for:rapid,street:g).count==2)}
        for reverse in [false,true] {
            let journey=try #require(rapid.journey(g,c.town,c.land,reverse:reverse))
            #expect(Set(journey.segments)==served)
        }
        #expect(net.unsupported.isEmpty && net.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(c.town.balance==t.balance-amend.cost)
        return c
    }

    private func export(_ source:URL,_ target:URL,hour:Int)throws {
        var c=try WorldFile.read(source)
        let t=c.town
        try #require(t.hour==hour && !t.unlimited && t.population>100_000 && c.workshop==nil)
        try t.validateBoardings()
        try #require(Endurance.employmentMatches(t) && c.traffic.running.allSatisfy(\.validLoad))
        let rapid=try #require(t.lines.first{$0.mode == .brt})
        let rail=try #require(t.lines.first{$0.body == .commuter})
        let stop=rapid.stops[2],station=rail.stops[rail.stops.count/2]
        let center=xyz(stop,c.land.h(stop)+3),track=xyz(station,c.land.h(station)+8)
        var views=[
            Camera(focus:center+V3(0,2.5,0),yaw:-1.475,pitch:0.246,range:91),
            Camera(focus:center+V3(0,4,0),yaw:1.67,pitch:0.335,range:150),
            Camera(focus:track+V3(0,7,0),yaw:-0.39,pitch:0.37,range:172),
            Camera(focus:center+V3(0,36,0),yaw:0.39,pitch:0.42,range:1140)]
        if hour==57 {
            let buses=c.traffic.running.filter{$0.line==rapid.id}
            let bus=try #require(buses.max{($0.driver?.riders ?? 0)<($1.driver?.riders ?? 0)})
            try #require((rapid.dispatches?.boardings ?? 0)>0 && (rail.dispatches?.boardings ?? 0)>0)
            let face=atan2(bus.dir.x,-bus.dir.y)
            views.insert(Camera(focus:bus.position+V3(0,1.35,0),yaw:face+3.59,pitch:0.128,range:16.3,fov:61),at:0)
            views.insert(Camera(focus:bus.position+V3(0,1.35,0),yaw:face-0.38,pitch:0.41,range:56),at:0)
        }
        c.rig.camera=views[0];c.rig.marks=views
        try #require(!FileManager.default.fileExists(atPath:target.path))
        try WorldFile.write(c,to:target,mode:.compact)
        let copy=try WorldFile.read(target)
        try #require(copy.people==c.people && copy.rig==c.rig && copy.town.calls==c.town.calls)
        print("Chengwan \(hour%24) • \(t.population) residents • \(c.traffic.running.count) agents • \(views.count) views")
    }

    @Test func operatingCorridor()throws {
        if let path=ProcessInfo.processInfo.environment["FELICITY_COMMUTE_EXPORT"] {
            let dir=URL(fileURLWithPath:path,isDirectory:true)
            let start=dir.appendingPathComponent("Start.fel")
            if FileManager.default.fileExists(atPath:start.path) {
                try export(dir.appendingPathComponent("Run.h54.fel"),dir.appendingPathComponent("Council.fel"),hour:54)
                try export(dir.appendingPathComponent("Run.h57.fel"),dir.appendingPathComponent("Commute.fel"),hour:57)
            }else{try WorldFile.write(build(CityGenerator.layout(blocks:13)),to:start,mode:.compact)}
            return
        }
        var c=try build(CityGenerator.layout(blocks:13))
        let n=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,n)
        OrdinanceEdit.security(false,true).apply(to:&c.town)
        let reconciled=c.reconcilePeople(g)
        try #require(reconciled)
        try c.advanceClock(g,network:n)
        try c.town.validateBoardings()
        #expect(Endurance.employmentMatches(c.town))
        #expect((c.town.screeners?.filled ?? 0)>0)
        #expect(c.traffic.statistics.transit>0)
        #expect(c.traffic.running.allSatisfy{$0.validLoad})
    }
}
