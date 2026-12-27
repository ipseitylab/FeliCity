import Foundation
import Testing
import simd
@testable import Felicity

struct MotorLab {
    var graph:StreetGraph
    var city:City
    init(_ uses:[Use],step:Float=83)throws {
        let terrain=flatLab()
        var p=Plan()
        try p.make(.straight,[[-510,0],[510,0]],Section.preset(.avenue),terrain)
        graph=StreetGraph(p,try Network(p))
        var t=Town(sandbox:true)
        for (i,k) in uses.enumerated(){
            let x=Float(-347)+step*Float(i)
            let n=graph.nodes[graph.closest([x,0])!]
            var site=BuildingAsset(k,.district).makeLot(id:i+1,at:[x,33],axis:[-1,0],road:n.road,index:n.index,born:-36)
            site.quality=0.87;site.reliability=1;site.workers=site.jobs;site.residents=site.housing
            t.lots.append(site)
        }
        t.nextID=uses.count+1;t.reconcile()
        city=City(land:terrain,plan:p,town:t)
        _=city.reconcilePeople(graph)
    }
}
@Test func medicalVTOLAssignedFromPadAndRestored()throws{
    var lab=try MotorLab([.traumaBase,.apartment,.apartment,.apartment])
    lab.city.town.lots[0].fleet=FleetSelection(enabled:[.airAmbulance:[.airLift]])
    for k in 1..<4 {
        lab.city.town.lots[k].serviceRecord=Doorstep(patients:1)
    }
    var journal=CivicJournal()
    try lab.city.departments(lab.graph,book:&journal)
    lab.city.deploy(lab.graph)
    let jobs=try #require(lab.city.town.publicWorks?.operations.filter{$0.kind == .airMedic})
    #expect(jobs.count==2)
    #expect(Set(jobs.compactMap(\.landingPad))==[0,1])
    let responders=lab.city.traffic.running.filter{$0.driver?.assignment == .airMedic}
    #expect(responders.count==2)
    for job in jobs {
        #expect(job.vehicle == .airLift)
        let move=try #require(responders.first{$0.driver?.id==job.truck})
        #expect(move.look == .healthService && move.model == .airLift)
        let pad=lab.city.town.lots[0].landing(job.landingPad!,at:3.16)
        #expect(distance(move.position,pad)<0.001)
        #expect(distance(move.route.last!,pad)<0.001)
        #expect(move.route.map(\.y).max()!>lab.city.town.lots[1].roof(on:lab.city.land))
    }
    let data=try JSONEncoder().encode(jobs)
    #expect(try JSONDecoder().decode([ServiceRun].self,from:data)==jobs)
    for _ in 0..<250 {lab.city.tickTraffic(0.5,lab.graph)}
    #expect(!lab.city.traffic.running.contains{$0.driver?.assignment == .airMedic})
    lab.city.town.hour+=1
    try lab.city.departments(lab.graph,book:&journal)
    #expect(lab.city.town.publicWorks?.statistics.sky==2)
}
@Test func airPatrolPreventionWeatherAndArrestRemainSeparate()throws{
    var lab=try MotorLab([.police,.office,.apartment])
    lab.city.town.lots[0].fleet=FleetSelection(enabled:[.airPatrol:[.patrolQuad],.patrolDuty:[.estuary]])
    for k in 1..<3 {lab.city.town.lots[k].serviceRecord=Doorstep(crime:0.69)}
    var inclement=lab.city
    inclement.town.environment.lockedWeather = .thunderstorm
    var journal=CivicJournal()
    try inclement.departments(lab.graph,book:&journal)
    #expect(inclement.town.publicWorks?.operations.first{$0.kind == .patrolFlight}==nil)
    try lab.city.departments(lab.graph,book:&journal)
    lab.city.deploy(lab.graph)
    let drone=try #require(lab.city.traffic.running.first{$0.driver?.assignment == .patrolFlight})
    #expect(drone.model == .patrolQuad && drone.look == .policeService)
    #expect(drone.stops.isEmpty)
    let dest=drone.destination-1
    for _ in 0..<265 {lab.city.tickTraffic(0.5,lab.graph)}
    lab.city.town.hour+=1
    try lab.city.departments(lab.graph,book:&journal)
    #expect(lab.city.town.lots[dest].desk.lastPatrol==lab.city.town.hour)
    #expect(lab.city.town.lots[dest].desk.crime<0.51)
    #expect(lab.city.town.publicWorks?.statistics.arrests==0)
    lab.city.town.lots[1].serviceRecord=Doorstep(suspects:2)
    lab.city.town.hour+=1
    try lab.city.departments(lab.graph,book:&journal)
    lab.city.deploy(lab.graph)
    let cruiser=try #require(lab.city.traffic.running.first{$0.driver?.assignment == .beatCar})
    #expect(cruiser.look == .policeService && cruiser.model == .estuary)
}
@Test func municipalParcelAndPostVehiclesFollowBuildingSettings()throws{
    var lab=try MotorLab([.postHub,.post,.apartment])
    lab.city.town.lots[0].fleet=FleetSelection(enabled:[.logisticsDuty:[.tractorTrailer]])
    lab.city.town.lots[1].fleet=FleetSelection(enabled:[.postDuty:[.deliveryBot]])
    lab.city.town.lots[1].serviceRecord=Doorstep(outbox:733)
    lab.city.town.lots[2].serviceRecord=Doorstep(mail:920)
    lab.city.town.hour=66
    var journal=CivicJournal()
    try lab.city.departments(lab.graph,book:&journal)
    lab.city.deploy(lab.graph)
    let moving=lab.city.traffic.running
    let truck=try #require(moving.first{$0.driver?.assignment == .postalPickup})
    let small=try #require(moving.first{$0.driver?.assignment == .mailRoute})
    #expect(truck.model == .tractorTrailer && truck.look == .parcelService)
    let dispatcher=try #require(truck.driver?.operatorID)
    let staff=try #require(lab.city.people.find(dispatcher))
    #expect(lab.city.people[staff].employer==1)
    #expect(small.model == .deliveryBot && small.look == .postalService)
    #expect(small.cruise<=7.51)
    #expect(truck.dimensions.x>small.dimensions.x*6)
    let route=try #require(lab.city.town.publicWorks?.operations.first{$0.kind == .mailRoute})
    #expect(route.amount==VehicleModel.deliveryBot.carrying*12)
}
@Test func taxiPoolSelectionIsWeightedAndNoInventedVehicle() {
    var settings=FleetSelection()
    let choices=(0..<2048).compactMap{settings.select(.taxiDuty,seed:$0)}
    #expect(choices.count==2048)
    #expect(Set(choices)==Set(VehicleModel.taxis))
    #expect((40...146).contains(choices.filter{$0 == .cabrioletPod}.count))
    for m in VehicleModel.cars {settings.toggle(m,duty:.taxiDuty)}
    #expect(settings.select(.taxiDuty,seed:4) == .cabrioletPod)
    settings.toggle(.cabrioletPod,duty:.taxiDuty)
    #expect(settings.valid)
    #expect(settings.select(.taxiDuty,seed:62,eligible:[.swiftback])==nil)
    #expect(!FleetSelection(enabled:[.postDuty:[.airLift]]).valid)
}
