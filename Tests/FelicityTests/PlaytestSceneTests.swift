import Foundation
import Testing
import FelicityContracts
import simd
@testable import Felicity

/// Recreate the playable work sites shipped next to the release, with the
/// same terrain, station binding and geometry checks as an ordinary save.
@Suite(.serialized)
struct PlaytestSceneTests {
    private func roundTrip(_ city:City,_ name:String)throws->City {
        let fm=FileManager.default
        let requested=ProcessInfo.processInfo.environment["FELICITY_SCENE_OUTPUT"]
        let folder=requested.map{URL(fileURLWithPath:$0,isDirectory:true)}
            ?? fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {if requested==nil {try? fm.removeItem(at:folder)}}
        let file=folder.appendingPathComponent(name+".fel")
        try #require(!fm.fileExists(atPath:file.path))
        var archive=city
        let label=try #require(PlayableCity.workshops.first{$0.workshopFile==name})
        archive.workshop=label
        archive.town.nameKey=label.title
        try WorldFile.write(archive,to:file,mode:.compact)
        var copy=try WorldFile.read(file)
        let identity=copy.workshop
        try #require(identity==label && copy.rig.marks.count==label.views.count)
        let world=try BuiltWorld(copy)
        try #require(!world.geometry.clipped)
        try #require(copy.plan.roads.contains{$0.border != nil})
        try #require(copy.rig.camera==city.rig.camera)
        copy.town.connect(world.streets)
        let ok=copy.reconcilePeople(world.streets)
        try #require(ok && copy.people.validReservations)
        return copy
    }

    /// Seed actual, finite journeys, one origin/destination pair at a time.
    /// No scripted motion or respawns. The save is made before the drain test.
    private func queueTrips(_ city:inout City,_ site:InterchangeSite)throws {
        // Discard background routes from the pre-construction network.
        // Opening the workshop will fill its completed road system.
        city.traffic.running.removeAll{$0.highway?.through==true}
        city.traffic.regional=nil
        let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
        let types:[VehicleModel]=[.cirrus,.estuary,.swiftback,.prism,.solace,.lagoon,.citrine,.vector]
        let colors=[0xced5d6,0xe3dfd7,0x293035,0x244259,0x963a35,0x646d75,0x235953,0xb9a88e,0xd1d9dd]
        func point(_ a:InterchangeSite.Leg)->Int {
            graph.first[a.id.road]!+(a.id.along<0 ? 4:graph.size[a.id.road]!-5)
        }
        var key=0
        for a in site.legs {
            for b in site.legs where b.id != a.id {
                guard let journey=graph.drive(point(a),point(b),profile:TravelProfile()) else{throw Violation("missing route")}
                for wave in 0..<3 {
                    let i=key*3+wave
                    let start=0.03+Float(wave)*0.31+Float((key*19+wave*29)%30)/162
                    var accepted=false
                    for d:Float in [0,0.018,-0.013,0.036,-0.025,0.054,0.076] where !accepted {
                        accepted=city.traffic.add(journey,origin:0,to:0,kind:0,rate:Float(12+i%4),
                            color:colors[(i*13)%colors.count],offset:start+d,model:types[i%types.count])
                    }
                    try #require(accepted,"vehicle \(i)")
                }
                key+=1
            }
        }
        try #require(key==site.legs.count*(site.legs.count-1))
    }
    private func drainTrips(_ city:inout City,_ net:Network,count:Int=90)throws {
        let g=StreetGraph(city.plan,net)
        // Measure just the finite batch of interchange trips.
        city.traffic.regional=RegionalFlow(nextEntry:city.traffic.simulationTime+600)
        let original=city.traffic.running.count
        try #require(original==count)
        // Go through the same native mobility compiler as an hourly roll.
        // Reaching all routes in the visible street graph alone isn't enough.
        let before=city.town.hour
        _=try city.advanceClock(g,network:net)
        let after=city.town.hour
        try #require(after==before+1)
        let completed=city.traffic.arrivals
        for _ in 0..<540 where !city.traffic.running.isEmpty {city.tickTraffic(1,g)}
        let remaining=city.traffic.running.count,removed=city.traffic.meter.removed
        let arrivals=city.traffic.arrivals-completed
        print("Interchange traffic • \(original) vehicles • \(arrivals) arrived • \(remaining) active • \(removed) removed")
        #expect(remaining==0 && removed==0)
        #expect(arrivals==original)
    }
    @Test func sixArms()async throws {
        var c=try await TransferInspection.sample(.crossStraight)
        c.plan=Plan()
        for angle:Float in [-0.13,0.77,1.43] {
            let v=V2(cos(angle),sin(angle))*805
            try c.plan.make(.straight,[-v,v],.preset(.avenue),c.land)
        }
        c.rig.camera=Camera(focus:[0,9,0],yaw:0,pitch:1.34,range:1690)
        c.rig.marks=[c.rig.camera,Camera(focus:[0,15,0],yaw:0.67,pitch:0.24,range:338)]
        try c.provideRegionalRoad()
        c=try roundTrip(c,"01-Junction")
        let net=try Network(c.plan,land:c.land)
        var draft=InterchangeDraft(InterchangeSite(at:.zero,plan:c.plan,net:net,land:c.land))
        try #require(draft.site.legs.count==6)
        draft.design = .crossTurbine
        try draft.apply(to:&c.plan,land:c.land,net:net)
        c.rig.camera=Camera(focus:[0,15,0],yaw:-0.18,pitch:1.06,range:1380)
        c.town.networkUpkeep=c.plan.upkeep
        try queueTrips(&c,draft.site)
        c=try roundTrip(c,"02-Turbine")
        let after=try Network(c.plan,land:c.land)
        #expect(after.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(c.plan.roads.filter(draft.shows).count==8)
        #expect(c.plan.roads.filter(draft.collector).count==2)
        try AdaptiveInterchangeTests().verifyDirections(draft.site,c.plan,after)
        try drainTrips(&c,after)
        #expect(InterchangeSite(at:.zero,plan:c.plan,net:after,land:c.land).fixed)
    }

    @Test func singlePoint()async throws {
        var c=try await TransferInspection.diamondSite()
        c.plan.roads.removeLast()
        let before=try Network(c.plan,land:c.land)
        let site=InterchangeSite(at:.zero,plan:c.plan,net:before,land:c.land)
        var work=InterchangeDraft(site)
        work.radius=440
        try work.apply(to:&c.plan,land:c.land,net:before)
        let after=try Network(c.plan,land:c.land)
        try #require(after.junctions.filter{$0.surfaceTerminal}.count==1)
        try #require(c.plan.roads.filter{$0.connector?.singlePoint==true}.count==4)
        try queueTrips(&c,site)
        try drainTrips(&c,after,count:18)
    }

    @Test func diamond()async throws {
        var c=try await TransferInspection.diamondSite()
        try c.provideRegionalRoad()
        let before=try Network(c.plan,land:c.land)
        let site=InterchangeSite(at:.zero,plan:c.plan,net:before,land:c.land)
        var draft=InterchangeDraft(site)
        draft.radius=440;draft.design = .crossDiamond
        try draft.apply(to:&c.plan,land:c.land,net:before)
        c.town.networkUpkeep=c.plan.upkeep
        let net=try Network(c.plan,land:c.land)
        let terminals=net.junctions.filter(\.surfaceTerminal)
        try #require(terminals.count==2)
        try #require(terminals.allSatisfy{$0.paved && $0.streetProgram != nil})
        c.rig.camera=Camera(focus:[0,20,0],yaw:0.24,pitch:1.05,range:967)
        c.rig.marks=[c.rig.camera,Camera(focus:terminals[0].center,yaw:-0.81,pitch:0.37,range:108)]
        try queueTrips(&c,site)
        c=try roundTrip(c,"08-Diamond")
        let after=try Network(c.plan,land:c.land)
        #expect(after.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(c.plan.roads.filter(draft.shows).count==4)
        #expect(after.unsupported.isEmpty)
        try AdaptiveInterchangeTests().verifyDirections(site,c.plan,after)
        try drainTrips(&c,after,count:36)
    }

    @Test(arguments:[false,true]) func busway(_ high:Bool)async throws {
        var c=try await TransferInspection.sample(.crossStraight)
        c.town.nameKey=high ? "cadSkyBRT":"cadBRT"
        c.plan=Plan()
        if high {try c.plan.make(.straight,[[-635,0],[645,0]],.preset(.avenue),c.land)}
        try c.plan.make(.straight,[[-610,0],[630,0]],.busRapidTransit(elevated:high),c.land)
        for x:Float in [-181,181] {
            try c.plan.make(.straight,[[x,-480],[x,480]],.preset(.street),c.land)
        }
        c.rig.camera=Camera(focus:[0,high ? 21:11,0],yaw:0.36,pitch:0.59,range:146)
        c.rig.marks=[c.rig.camera,Camera(focus:[0,12,0],yaw:0.09,pitch:1.28,range:1130)]
        try c.provideRegionalRoad()
        let network=try Network(c.plan,land:c.land)
        var line=Line(id:12,mode:.brt,stops:[[-382,0],[5,0],[400,0]])
        var config=LineFleet()
        line.applyRapidDefaults(&config)
        line.fleet=config
        try line.attachPosts(on:c.plan,network:network)
        c.town.lines=[line];c.town.lineID=13
        let g=StreetGraph(c.plan,network)
        c.dispatch(g)
        try #require(c.traffic.running.contains{$0.model == .rapidBus})
        let loaded=try roundTrip(c,high ? "04-SkyBRT":"03-BRT")
        let next=try BuiltWorld(loaded)
        let calls=next.geometry.roadside.stops
        #expect(calls.count==6 && calls.allSatisfy{$0.rapid?.raised==high})
        let reopened=try #require(loaded.town.lines.first)
        for reverse in [false,true] {
            let trip=reopened.journey(next.streets,loaded.town,loaded.land,reverse:reverse)
            #expect(trip != nil)
        }
    }

    @Test func residentialBlock()throws {
        var c=try CourtFixture.city()
        c.town.nameKey="housingCourt"
        let net=try Network(c.plan,land:c.land)
        let polygon=try #require(net.blockBoundary(at:[8,18],land:c.land))
        let area=PlanningArea(id:1,outline:polygon,district:0,base:.apartment,edition:.district,pattern:.housingCourt)
        _=try c.town.regulate(area,land:c.land)
        CourtFixture.grow(&c,network:net,graph:StreetGraph(c.plan,net))
        let lot=try #require(c.town.lots.first{$0.tangent.x>0.94 && $0.compound != nil})
        let front=PropertyDrive(lot,ground:c.land.h(lot.center))
        c.rig.camera=Camera(focus:front.project([0,7,0]),yaw:-0.62,pitch:0.9,range:155)
        c.rig.marks=[c.rig.camera,Camera(focus:front.project([0,3.4,front.layout.d-2.4]),yaw:0.22,pitch:0.13,range:25),
                     Camera(focus:[0,8,0],yaw:0,pitch:1.29,range:472)]
        try c.provideRegionalRoad()
        let copy=try roundTrip(c,"05-Courts")
        #expect(copy.town.lots.count>=4 && copy.town.lots.allSatisfy{$0.compound != nil})
    }

    @Test func walkTheBlock()async throws {
        var c=try await MaterialInspection.block()
        c.town.nameKey="openStreet"
        let hit=try #require(c.plan.nearest([-292,-52]))
        c.rig.camera=Camera(focus:hit.point+V3(0,3,-1.3),yaw:1.29,pitch:0.337,range:47,fov:40)
        c.rig.marks=[c.rig.camera,Camera(focus:hit.point+V3(0,6,0),yaw:0.9,pitch:0.81,range:155),
                     Camera(focus:hit.point+V3(0,7.6,-14),yaw:0.28,pitch:0.097,range:14)]
        try c.provideRegionalRoad()
        let copy=try roundTrip(c,"06-Street")
        #expect(copy.traffic.parked.count==c.traffic.parked.count)
    }

    @Test func fourRunways()throws {
        let city=try airportScene()
        let copy=try roundTrip(city,"07-Airport")
        let air=try #require(copy.town.estates.first?.flights)
        #expect(air.ready && air.stands.count==112 && air.carriers.count==20)
        #expect(Set(air.board.map(\.strip)).count==4)
    }

    // Release the survey and flight planning frames before the cold load
    // constructs the geometry and all of the building meshes.
    private func airportScene()throws->City {
        var base=try City.playable(sample:false,sandbox:true)
        base.town.nameKey="metroField"
        base.town.environment.solarClock=false
        let quote=try AirportEarthwork.scout(size:.metroField,angle:12,near:[0,0],in:base)
        let built=try AirportWorks(quote,in:base,district:0)
        return try scheduleFlights(built.city,plan:quote.layout)
    }

    // Construct the airport before allocating the flight and save fixtures.
    private func scheduleFlights(_ city:City,plan:AirportPlan)throws->City {
        var c=city
        c.town.hour=12
        for i in c.town.lots.indices {c.town.lots[i].reliability=1}
        var field=try #require(c.town.estates.first?.flights)
        let models:[Airliner]=[.coastalJet,.passengerJet,.oceanJet,.doubleDeckJet,.continentalCargo]
        for i in 0..<20 {
            try field.createRoute(models[i%models.count],localName:"FC \(110+i*3)")
            field.carriers[i].queued=field.carriers[i].type.cargo ? 0:72+i
            field.carriers[i].fleet=3
        }
        var journal=CivicJournal()
        field.operate(c.town.lots,town:c.town,at:0,book:&journal)
        c.town.campuses?[0].flights=field
        let yaw=Float(plan.angle)*Float.pi/180
        let focus=plan.location(-295,-187),h=c.land.h(focus),entry=plan.location(193,-87)
        c.rig.camera=Camera(focus:xyz(focus,h+15),yaw:yaw-0.53,pitch:0.69,range:817)
        c.rig.marks=[c.rig.camera,Camera(focus:xyz(plan.center,h),yaw:yaw,pitch:1.46,range:7650),
                     Camera(focus:xyz(focus,h+15),yaw:yaw+2.78,pitch:0.36,range:392),
                     Camera(focus:xyz(entry,c.land.h(entry)+10),yaw:yaw+0.78,pitch:0.27,range:127)]
        return c
    }
}
