import Foundation
import Testing
import simd
@testable import Felicity

@Suite(.serialized) struct FireTests {
    @Test func arrivingRegionalTrafficStopsOutsideTheTurningHead()throws {
        let city=try PlayableCity.turnout.read()
        let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
        let outside=try #require(graph.closest([650,0]))
        let inside=try #require(graph.closest([300,0]))
        let approach=try #require(graph.drive(outside,inside,profile:TravelProfile(user:.freightTruck)))
        let gate=try #require(approach.guide?.gates.first)
        let node=graph.lanes.junctions[gate.junction].node
        let head=try #require(node.links.first{node.turn($0) == .turnAround})
        let incoming=try #require(node.arms.first{$0.id==gate.source.arm})
        let reach=try #require(head.points.map{dot(($0-node.center).plane,incoming.outward)}.max())
        #expect(reach>3)
        #expect(gate.exit-gate.line>reach+1.5)
    }

    @Test func exerciseKeepsWaterAndJobsAfterTheLadderReturns()throws {
        var city=try PlayableCity.turnout.read()
        let network=try Network(city.plan,land:city.land)
        let graph=StreetGraph(city.plan,network)
        let before=city.town.population
        let truck=try #require(city.traffic.running.first{$0.model == .ladderTruck}?.driver?.id)
        try #require(before>0 && city.town.environment.fires?.active==1)
        for _ in 0..<24 {
            for _ in 0..<city.calendar.rate.secondsPerHour {city.tickTraffic(1,graph)}
            try city.advanceClock(graph,network:network)
            #expect(city.town.employed>0)
            #expect(city.town.lots.filter{$0.housing>0}.allSatisfy{$0.reliability>0.95})
        }
        #expect(city.town.environment.fires?.active==0)
        #expect(!city.traffic.running.contains{$0.driver?.id==truck})
        #expect(city.traffic.meter.removed==0)
        #expect(city.town.population*10>=before*9 && city.people.validReservations)
    }

    func call(_ model:VehicleModel,_ source:Use?=nil,_ goal:Use = .office,heat:Float=0.24)throws->MotorLab {
        let air=model.aerial
        var lab=try MotorLab([source ?? (air ? .fireBase:.fire),goal],step:149)
        lab.city.town.lots[0].fleet=FleetSelection(enabled:[air ? .rescueAirDuty:.fireDuty:[model]])
        lab.city.town.environment.autoClimate=false
        let started=lab.city.town.structureFire(at:1,heat:heat)
        let fire=try #require(started)
        var ledger=CivicJournal()
        try lab.city.departments(lab.graph,book:&ledger)
        lab.city.deploy(lab.graph)
        let job=try #require(lab.city.town.publicWorks?.operations.first(where:{$0.alarm==fire}))
        #expect(job.vehicle==model && job.truck != nil)
        return lab
    }
    @Test(arguments:[VehicleModel.fireTender,.ladderTruck,.waterDrone,.suppressionLift,.attackRotor])
    func doseAtIncidentNotUponReturn(_ model:VehicleModel)throws {
        var lab=try call(model)
        let id=try #require(lab.city.town.publicWorks?.operations.first(where:{$0.alarm != nil})?.id)
        var held=0,first:Float?,served=0,lowest:Float=1
        let route=lab.city.traffic.running.first{$0.driver?.taskID==id}!
        let cutoff=1200+Int(route.length*2.2)
        for step in 0..<cutoff {
            lab.city.tickTraffic(0.1,lab.graph)
            let body=lab.city.traffic.running.first(where:{$0.driver?.taskID==id})
            let heat=lab.city.town.environment.fires!.sites[0].heat
            if body==nil {print("Returned",model,step,route.length);break}
            if (body?.driver?.dwell ?? 0)>0 {
                held+=1;lowest=min(heat,lowest)
                if first==nil{first=heat}
                if heat>0 && heat<0.235 {served+=1}
                if held==Int(model.suppression.seconds*4) {
                    let doc=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    defer{try? FileManager.default.removeItem(at:doc)}
                    try WorldFile.write(lab.city,to:doc)
                    let clone=try WorldFile.read(doc)
                    #expect(clone.town.environment.fires==lab.city.town.environment.fires)
                    #expect(clone.town.publicWorks?.operations==lab.city.town.publicWorks?.operations)
                    lab.city=clone
                }
            }
            if step==cutoff-1 {Issue.record("did not return \(model) \(body!.position) \(body!.wait)")}
        }
        print("Fire",model.rawValue,held,served,first ?? 0,lowest,lab.city.town.environment.fires!.waterUsed)
        #expect(held>62 && served>8 && first==0.24 && lowest==0)
        #expect(lab.city.town.environment.fires?.resolved==1)
        #expect(lab.city.town.lots[1].desk.fire==0)
        #expect(lab.city.town.environment.fires?.sites[0].char ?? 0>0.12)
        let restarted=lab.city.town.structureFire(at:1)
        let next=try #require(restarted)
        var ledger=CivicJournal()
        lab.city.town.hour+=1
        try lab.city.departments(lab.graph,book:&ledger)
        #expect(lab.city.town.environment.fires?.sites.first(where:{$0.id==next})?.heat==0.29)
    }
    @Test func charredGroundRecoversInStages()throws {
        var lab=try MotorLab([.apartment])
        lab.city.town.environment.saturation=0.8
        lab.city.town.environment.temperature=26
        lab.city.town.emergency(.wildfire,at:[171,79],radius:84)
        let site=try #require(lab.city.town.environment.fires?.sites.first)
        lab.city.town.environment.fires?.wet(site.id,dose:1,litres:2010,flying:true,hour:0)
        let strength=site.char
        for i in 0..<3100 {
            lab.city.town.hour+=1
            _=lab.city.town.advanceFires(on:lab.city.land)
            if i==660 {
                let middle=try #require(lab.city.town.environment.fires?.sites.first?.char)
                #expect(middle<strength && middle>strength*0.14)
            }
        }
        #expect(lab.city.town.environment.fires?.sites.isEmpty==true)
    }
    @Test func remoteBrushAndSevereWeather() throws {
        var lab=try MotorLab([.fireBase])
        lab.city.town.emergency(.wildfire,at:[16,310],radius:143)
        var journal=CivicJournal()
        lab.city.town.environment.lockedWeather = .thunderstorm
        try lab.city.departments(lab.graph,book:&journal)
        #expect(lab.city.town.publicWorks?.operations.isEmpty==true)
        lab.city.town.environment.lockedWeather=nil
        try lab.city.departments(lab.graph,book:&journal)
        let first=try #require(lab.city.town.publicWorks?.operations.first)
        #expect(first.kind == .airSuppression && first.vehicle == .attackRotor)
        let again=lab.city.town.alarms(lab.graph,pending:[first.key])
        #expect(again.isEmpty)
    }
}
