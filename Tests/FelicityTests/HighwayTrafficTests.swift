import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct HighwayTrafficTests {
    @Test func everyStartingMapHasLiveThroughTraffic()throws {
        for manifest in try MapCatalogue.bundled() {
            let scene=try CityGenerator.layout(MapProject(manifest))
            for kind in [Use.cityHall,.financeBureau] {
                let founded=scene.city.town.lots.filter{$0.kind==kind}
                #expect(founded.count==1 && founded[0].born+3<=scene.city.town.hour,"\(manifest.id)")
            }
            if manifest.layout.blocks>0 {try RegionalInterchangeTests.verifyInterchange(scene,tag:manifest.id)}
            let cars=scene.city.traffic.running.filter{$0.highway?.through==true}
            let starts=Set(cars.compactMap{$0.highway?.from})
            let ends=Set(cars.compactMap{$0.highway?.to})
            #expect(starts.count>=2 && ends.count>=2,"\(manifest.id)")
            let sane=cars.allSatisfy{m in
                guard let p=m.route.first,let q=m.route.last else{return false}
                return m.highway?.valid(m)==true && m.route.count<=8192 &&
                    simd_reduce_max(abs(p.plane))>16300 && simd_reduce_max(abs(q.plane))>16300 &&
                    RegionalApproach.outward(p.plane) != RegionalApproach.outward(q.plane)
            }
            #expect(sane,"\(manifest.id)")
        }
    }

    @Test func emptyCityDrivesAcrossAndResumesWithoutRefilling()throws {
        var c=try City.playable(sample:false)
        #expect(c.people.isEmpty)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        let original=c.traffic.running.compactMap{$0.driver?.id}
        #expect(original.count>2 && c.traffic.running.contains{$0.kind==1})
        let oldTime=c.traffic.regional?.nextEntry
        try WorldFile.write(c,to:url)
        let (loaded,_,world)=try WorldFile.recoverForPlay(url)
        let g=world.streets
        c=loaded
        #expect(original==c.traffic.running.compactMap{$0.driver?.id})
        #expect(c.traffic.regional?.nextEntry==oldTime)
        for _ in 0..<32 {c.tickTraffic(1,g)}
        let new=try #require(c.traffic.running.first{!original.contains($0.driver?.id ?? 0)})
        #expect(new.distance<1200 && new.highway?.through==true)
        c.traffic.running=[new]
        c.traffic.regional?.nextEntry=1e8
        let count=c.traffic.regional?.crossed ?? -1
        for _ in 0..<2400 {
            if c.traffic.running.isEmpty {break}
            c.tickTraffic(2,g)
        }
        #expect(c.traffic.running.count==0)
        #expect(c.traffic.regional?.crossed==count+1)
        #expect(c.people.isEmpty && c.traffic.transfers?.isEmpty != false)
    }

    @Test func trafficObeysGateSwitchesAndVehicleBans()throws {
        var c=try City.playable(sample:false)
        let g=try c.prepareHighways().graph
        let road=try #require(c.town.gateways?.first?.road)
        c.traffic=Traffic()
        c.town.gateways?[0].enabled=false
        c.traffic.admitHighwayTraffic(g,town:c.town)
        #expect(c.traffic.running.isEmpty)
        c.town.gateways?[0].enabled=true
        c.town.rules[road]=Control(allowCars:false,allowTrucks:false)
        c.traffic=Traffic()
        c.traffic.admitHighwayTraffic(g,town:c.town)
        #expect(c.traffic.running.isEmpty)
        c.town.rules[road]=nil
        c.town.gateways?[0].inbound=false
        c.traffic=Traffic()
        c.traffic.admitHighwayTraffic(g,town:c.town)
        let id=c.town.gateways?[0].id
        let all=c.traffic.running.allSatisfy{$0.highway?.to==id}
        #expect(all && !c.traffic.running.isEmpty)
    }

    @Test func bothEndsOfOneImportedHighwayAreIndependent()throws {
        var c=try City.start(sample:false)
        let end=RegionalApproach.edge,section=Section.preset(.avenue)
        let line=RegionalApproach.survey([V2(-end,-700),V2(end,1450)])
        c.plan.add(Alignment.grade(line,section,c.land),section)
        let g=try c.prepareHighways().graph
        let ports=g.highwayPorts(c.town)
        #expect(c.plan.roads.count==1 && ports.count==2)
        #expect(Set(ports.map{$0.link.id}).count==2 && Set(ports.map(\.node)).count==2)
        #expect(Set(c.traffic.running.compactMap{$0.highway?.from}).count==2)
        c.town.gateways?[0].capacity=65
        c.town.gateways?[1].inbound=false
        let expected=c.town.gateways
        try c.provideRegionalRoad()
        #expect(c.town.gateways==expected && c.plan.roads.count==1)
    }

    @Test func oneBidirectionalExitKeepsVisitingResidents()throws {
        let setup=try CityGenerator.layout(blocks:8)
        var city=setup.city,graph=setup.graph
        let port=try #require(graph.highwayPorts(city.town).first{$0.link.inbound && $0.link.export})
        graph.roadGates=[port.node]
        let trip=try leaveCity(&city,graph:graph)
        try returnHome(&city,graph:graph,trip:trip)
    }

    @Test func residentReturnsToOriginalBayWithTheSameCar()throws {
        let setup=try CityGenerator.layout(blocks:8)
        var c=setup.city
        let g=setup.graph
        let trip=try leaveCity(&c,graph:g)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        let (restored,usedBackup,_)=try WorldFile.recoverForPlay(url)
        try #require(!usedBackup)
        c=restored
        try returnHome(&c,graph:g,trip:trip)
    }

    // Keep driving assertions and their captured values off the worker stack
    // during a cold reload, which also constructs the first localized meshes.
    private struct Outbound {
        let index:ParkingIndex
        let busy:Set<Int>
        let car:Move
        let actor:Int
        let bay:Int64
        let visit:RegionalFlow.Visit
    }
    private func leaveCity(_ c:inout City,graph g:StreetGraph)throws->Outbound {
        c.traffic=Traffic()
        if g.roadGates.count==1 {
            c.traffic.primeHighways(g,town:c.town)
            try #require(c.traffic.regional != nil && c.traffic.running.isEmpty)
        }else{c.traffic.regional=RegionalFlow(nextEntry:1e8)}
        let index=ParkingIndex(graph:g,town:c.town,land:c.land)
        var busy=Set<Int>()
        c.traffic.scheduleVisits(c.town,people:c.people,graph:g,parking:index,busy:&busy,closed:[],seed:true)
        c.holdPassengers(since:0)
        let out=try #require(c.traffic.running.first{$0.highway?.from==0})
        let actor=try #require(out.driver?.passengerID)
        let key=try #require(c.people.card(actor)?.homeBay)
        #expect(c.traffic.running.count==1)
        for _ in 0..<1900 {
            if c.traffic.running.isEmpty {break}
            c.tickTraffic(2,g)
        }
        c.ingestReceipts()
        let visit=try #require(c.traffic.regional?.visiting.first)
        #expect(visit.actor==actor && visit.home==out.origin)
        #expect((c.people.card(actor)?.flags ?? 0)&2==2)
        #expect(c.traffic.regional?.departed==1)
        return Outbound(index:index,busy:busy,car:out,actor:actor,bay:key,visit:visit)
    }
    private func returnHome(_ c:inout City,graph g:StreetGraph,trip:Outbound)throws {
        let visit=trip.visit,actor=trip.actor,key=trip.bay,index=trip.index,out=trip.car
        var busy=trip.busy
        #expect(c.traffic.regional?.visiting==[visit] && c.traffic.assignedPeople.contains(actor))
        for _ in 0..<50 {c.tickTraffic(2,g)}
        c.town.hour=24
        c.traffic.scheduleVisits(c.town,people:c.people,graph:g,parking:index,busy:&busy,closed:[],seed:false)
        c.holdPassengers(since:0)
        let back=try #require(c.traffic.running.first)
        #expect(back.highway?.to==0 && back.driver?.passengerID==actor)
        #expect(back.model==out.model && back.livery==out.livery)
        #expect(c.traffic.regional?.visiting.count==0)
        for _ in 0..<1900 {
            if c.traffic.running.isEmpty {break}
            c.tickTraffic(2,g)
        }
        c.ingestReceipts()
        #expect(c.traffic.regional?.returned==1)
        #expect(c.traffic.parked[Int(key)]?.owner==actor)
        #expect((c.people.card(actor)?.flags ?? 0)&2==0)
    }
}
