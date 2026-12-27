import Foundation
import Testing
import simd
@testable import Felicity

private struct Ward {
    var graph:StreetGraph
    var t=Town()
    var city:City
    init(types:[Use])throws{
        let terrain=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-420,0],[420,0]],Section.preset(.avenue),terrain)
        graph=StreetGraph(plan,try Network(plan))
        for (i,k) in types.enumerated(){
            let x=Float(-145+42*i)
            let n=graph.nodes[graph.closest([x,0])!]
            var l=Lot(id:i+1,kind:k,center:[x,19],tangent:[1,0],road:n.road,index:n.index,district:0,born:-24)
            l.reliability=1;l.quality=0.8;l.workers=k.jobs;l.residents=k.capacity
            t.lots.append(l)
        }
        t.nextID=types.count+1;t.reconcile()
        city=City(land:terrain,plan:plan,town:t)
        _=city.reconcilePeople(graph)
    }
}
@Test func collectionSortingAndRecovery()throws {
    var setup=try Ward(types:[.apartment,.garbage,.warehouse,.power])
    let graph=setup.graph
    setup.t.lots[0].serviceRecord=Doorstep(refuse:1_200_000)
    setup.t.lots[1].plant=Engineering(waste:.recovery)
    setup.t.lots[2].output = .metal
    setup.t.lots[3].plant=Engineering(generator:.incineration)
    var department=PublicWorks()
    var citizens=setup.city.people
    let before=try department.process(&setup.t,network:graph,people:&citizens,vehicles:[],receipts:[])
    #expect(before.dispatched>=1 && before.residual==0)
    #expect(department.operations.contains{$0.kind == .refuse && $0.destination==1 && $0.provider==2})
    setup.t.hour+=1
    let after=try department.process(&setup.t,network:graph,people:&citizens,vehicles:[],receipts:[])
    #expect(after.residual==0 && after.recycled>0 && after.picked>0 && after.fuel>0)
    #expect((setup.t.lots[2].stock[.metal] ?? 0)>0)
    #expect(setup.t.exchange.stock(setup.t.lots)==setup.t.exchange.balance)
    setup.t.publicWorks=department
    try setup.t.assess(graph,land:setup.city.land)
    let fuel=try #require(setup.t.publicWorks?.combustible)
    #expect(fuel<department.combustible)
}
@Test func theLastBurialPlotCanOnlyBeAssignedOnce()throws {
    let setup=try Ward(types:[.apartment,.apartment,.cemetery])
    var town=setup.t,people=setup.city.people,works=PublicWorks()
    let capacity=Int64(town.lots[2].beds)
    for i in 0...1 {town.lots[i].serviceRecord=Doorstep(deaths:3)}
    town.lots[2].serviceRecord=Doorstep(buried:capacity-1)
    _=try works.process(&town,network:setup.graph,people:&people,vehicles:[],receipts:[])
    let trips=works.operations.filter{$0.kind == .deathcare}
    try #require(trips.map(\.amount)==[1])
    // Rebuilding the pool while the vehicle is still out preserves its place.
    let pool=ResponsePool(town,setup.graph,active:works.operations)
    #expect(pool.providers[.deathcare]==nil)
    // A vehicle dispatched by an older save may still carry two.
    let i=try #require(works.operations.firstIndex{$0.kind == .deathcare})
    works.operations[i].amount=2
    town.hour+=1
    let audit=try works.process(&town,network:setup.graph,people:&people,vehicles:[],receipts:[])
    #expect(audit.burials==1 && town.lots[2].desk.buried==capacity)
    #expect(town.lots[0].desk.deaths+town.lots[1].desk.deaths==5)
    #expect(!works.operations.contains{$0.kind == .deathcare})
}
@Test func custodyTransfersSkipFacilitiesWithoutSpace()throws {
    let setup=try Ward(types:[.police,.courthouse,.jail])
    var town=setup.t,people=setup.city.people,works=PublicWorks()
    let capacity=town.lots[2].beds
    town.lots[0].serviceRecord=Doorstep(custody:3)
    town.lots[2].serviceRecord=Doorstep(custody:capacity-1)
    _=try works.process(&town,network:setup.graph,people:&people,vehicles:[],receipts:[])
    let trip=try #require(works.operations.first{$0.kind == .detaineeVan})
    #expect(trip.provider==town.lots[2].id && trip.amount==1)
    town.hour+=1
    let audit=try works.process(&town,network:setup.graph,people:&people,vehicles:[],receipts:[])
    #expect(audit.transfers==1 && town.lots[0].desk.custody==2)
    #expect(town.lots[2].desk.custody==capacity)
    #expect(!works.operations.contains{$0.kind == .detaineeVan})
}
@Test func districtRestrictionsAndMedicalResponse()throws {
    let setup=try Ward(types:[.apartment,.hospital])
    var t=setup.t,people=setup.city.people,works=PublicWorks()
    let person=try #require(people.member(1))
    let treatment=people.treat(person.number,change:-44,on:t.day)
    #expect(treatment)
    let patient=try #require(people.find(person.number))
    let health=people[patient].fitness
    t.lots[0].serviceRecord=Doorstep(patients:1,patientID:person.number)
    t.lots[1].campus=CivicBuilding(serves:[1])
    let miss=try works.process(&t,network:setup.graph,people:&people,vehicles:[],receipts:[])
    #expect(miss.missing[.paramedic]==1)
    t.lots[1].campus?.serves=[0]
    t.hour+=1
    let next=try works.process(&t,network:setup.graph,people:&people,vehicles:[],receipts:[])
    #expect(next.dispatched>0)
    t.hour+=1
    let finished=try works.process(&t,network:setup.graph,people:&people,vehicles:[],receipts:[])
    #expect(finished.saved==1 && people[patient].fitness>health)
    // The dispatch resolves first. The hospital then issues its invoice.
    let events=people.events(person.number)
    #expect(Array(events.prefix(2).map(\.type)) == [20,14])
    #expect(events.prefix(2).allSatisfy{$0.day==t.day})
}
@Test func urgentCrewClearsSingleLane()throws {
    let setup=try Ward(types:[.hospital,.maintenance,.apartment])
    var t=setup.t,people=setup.city.people,works=PublicWorks()
    let g=setup.graph,u=g.corridor(t.lots[2])
    let lane=try #require(g.lanes.runs[u].lanes.first)
    let a=RoadIncident(id:17,road:1,corridor:u,lane:lane,point:[-61,3,0],tangent:[1,0],hour:8,
         cause:.sliding,severity:0.49,stopping:31)
    t.register(a)
    let ordinary=ServiceRoads(g,t),emergency=ServiceRoads(g,t,rescue:true)
    #expect(ordinary.flows[u].blocked.nonzeroBitCount==1)
    #expect(emergency.flows[u].blocked==0)
    let first=try works.process(&t,network:g,people:&people,vehicles:[],receipts:[])
    #expect(first.dispatched>=2)
    t.hour+=1
    let second=try works.process(&t,network:g,people:&people,vehicles:[],receipts:[])
    #expect(second.answered[.wrecker]==1 && second.answered[.paramedic]==1)
    #expect(t.accidents?.first?.cleared==true)
    #expect(t.blockedLanes.isEmpty)
}
@Test func weatherAndStopping() {
    let ice=Pavement(wet:0.7,ice:0.88,wear:0.53,dark:true)
    let dry=Pavement(wet:0,ice:0,wear:0,dark:false)
    #expect(ice.stoppingDistance(speed:13)>dry.stoppingDistance(speed:13)*2)
    #expect(ice.risk(speed:11,curvature:0.035,headway:7,closing:7)>dry.risk(speed:11,curvature:0.035,headway:7,closing:7))
    #expect(ice.risk(speed:19,curvature:0.025,headway:10,closing:16)>ice.risk(speed:9,curvature:0.025,headway:10,closing:6))
}
@Test func publicVehicleLeavesAndReturns()throws {
    let setup=try Ward(types:[.apartment,.police,.garbage,.bank])
    var city=setup.city
    city.town.lots[0].serviceRecord=Doorstep(refuse:1_000_000,suspects:3)
    var book=CivicJournal()
    try city.departments(setup.graph,book:&book)
    city.deploy(setup.graph)
    let trip=try #require(city.traffic.running.first{$0.driver?.assignment == .beatCar})
    #expect(trip.stops.count==1 && trip.origin==2 && trip.destination==1)
    // No centre opening on this 840 m divided avenue. The patrol
    // has to reach both turning heads before returning to the station.
    let path=try #require(trip.guide)
    #expect(path.gates.map(\.turn)==[.turnAround,.turnAround])
    #expect(trip.length>1680 && trip.length<1850)
    for _ in 0..<140 {city.tickTraffic(0.5,setup.graph)}
    #expect(city.traffic.running.contains{$0.driver?.id==trip.driver?.id})
    #expect(city.town.lots[1].desk.custody==0)
    // Both the refuse vehicle and the police visit the same single
    // door. Include loading, reversing and the reserved exit manoeuvre.
    for _ in 0..<300 {city.tickTraffic(0.5,setup.graph)}
    #expect(city.traffic.running.isEmpty && city.traffic.meter.removed==0)
    city.town.hour+=1
    try city.departments(setup.graph,book:&book)
    #expect(city.town.lots[0].desk.suspects==0)
    #expect(city.town.lots[1].desk.custody==3)
    #expect(city.town.publicWorks?.statistics.arrests==3)
}
