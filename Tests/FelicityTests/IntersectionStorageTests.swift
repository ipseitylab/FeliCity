import Foundation
import Testing
import simd
@testable import Felicity

private struct IntersectionLab {
    var g:StreetGraph
    var a,b:Int
    init(_ separation:Float?=nil)throws{
        let land=flatLab()
        var p=Plan()
        let road=Section.preset(.street)
        try p.make(.straight,[[-180,0],[190,0]],road,land)
        try p.make(.straight,[[0,-180],[0,180]],road,land)
        if let x=separation {try p.make(.straight,[[x,-180],[x,180]],road,land)}
        let world=StreetGraph(p,try Network(p))
        g=world
        a=try #require(world.closest([-160,0]))
        b=try #require(world.closest([165,0]))
    }
}
@Test func convoyKeepsSpacingWhenFrontClearsSameEntry()throws{
    let scene=try IntersectionLab(),g=scene.g
    let route=try #require(g.route(scene.a,scene.b))
    let stop=try #require(route.guide?.gates.first?.line)
    var flow=Traffic(),town=Town()
    _=flow.add(route,origin:1,to:2,kind:0,rate:12)
    var first=flow.running[0],second=first
    _=first.advance((stop+9.1)/12)
    first.rate=5;first.driver?.granted=true
    _=second.advance((stop-2.32)/12)
    second.rate=0;second.driver?.id=2
    flow.running=[first,second];flow.nextVehicle=3
    flow.advance(0.1,town:&town,net:g)
    #expect(flow.running.allSatisfy{$0.driver?.granted==true})
    var minimum=Float.infinity
    for _ in 0..<380 {
        flow.advance(0.1,town:&town,net:g)
        if flow.running.count==2 {minimum=min(minimum,distance(flow.running[0].position,flow.running[1].position))}
    }
    #expect(flow.arrivals==2 && minimum>5)
}
@Test func longVehicleRequiresStorageAcrossTwoCloseJunctions()throws {
    let scene=try IntersectionLab(29),g=scene.g
    let route=try #require(g.drive(scene.a,scene.b,profile:TravelProfile(user:.freightTruck)))
    let guide=try #require(route.guide)
    try #require(guide.gates.count==2)
    let gate=guide.gates[0],next=guide.gates[1]
    let length=VehicleModel.tractorTrailer.long
    try #require(next.line-gate.exit<length)
    var flow=Traffic(),town=Town()
    _=flow.add(route,origin:1,to:2,kind:1,model:.tractorTrailer)
    var truck=flow.running[0],queue=truck
    truck.rate=10
    _=truck.advance((gate.line-length*0.5)/10)
    truck.rate=0
    queue.driver?.id=2;queue.driver?.gate=2;queue.rate=10
    _=queue.advance((next.exit+9)/10)
    queue.rate=0
    flow.running=[truck,queue]
    flow.advance(0.1,town:&town,net:g)
    #expect(flow.running[0].driver?.granted==false)
    flow.running.removeLast()
    flow.advance(0.1,town:&town,net:g)
    #expect(flow.running[0].driver?.granted==true)
    #expect(flow.running[0].driver?.through==1)
    for _ in 0..<45 {flow.advance(1,town:&town,net:g)}
    #expect(flow.arrivals==1 && flow.meter.removed==0)
}
@Test func blockedTurnDiversionPreservesMeterBookingAndEveryStop()throws{
    let land=flatLab()
    var plan=Plan()
    let st=Section.preset(.street)
    for y:Float in [0,-83,83] {try plan.make(.straight,[[-260,y],[250,y]],st,land)}
    for x:Float in [-129,-48,32,109] {try plan.make(.straight,[[x,-178],[x,174]],st,land)}
    let g=StreetGraph(plan,try Network(plan))
    let start=try #require(g.closest([-218,0])),end=try #require(g.closest([183,0]))
    let profile=TravelProfile(user:.taxiCab,driverID:1)
    let path=try #require(g.drive(start,end,profile:profile))
    let back=try #require(g.drive(end,start,profile:profile))
    var journey=path
    journey.unload(back,at:Lot(id:2,kind:.tower,center:[180,17],tangent:[1,0],road:1,index:0,district:0,born:0),small:true)
    let stop=try #require(journey.guide?.gates.first)
    var flow=Traffic()
    let added=flow.add(journey,origin:1,to:2,kind:0,rate:10,color:0xf3bc36,passenger:47,model:.cirrus,look:.cityTaxi)
    try #require(added)
    var m=flow.running[0]
    _=m.advance((stop.line-m.dimensions.x*0.5)/10)
    let booking=CabBooking(job:1,stand:17,from:1,to:2,rider:47,model:.cirrus,metres:402,quote:398,hour:40,loop:820)
    m.rate=0;m.wait=105;m.driver?.cab=booking;m.driver?.stopIndex=1;m.driver?.riders=1
    let town=Town()
    let changed=m.bypass(in:g,town:town,survey:QueueSurvey([m]),clock:132)
    let next=try #require(changed)
    #expect(next.driver?.cab==booking && next.driver?.stopIndex==1 && next.driver?.passengerID==47)
    #expect(next.approach()?.link != stop.link && next.approach()?.junction==stop.junction)
    #expect(next.route.last==m.route.last && next.position==m.position)
    #expect(next.stops.count==1 && next.stops.map{next.route[$0]}==m.stops.map{m.route[$0]})
    let metres=zip(next.route,next.route.dropFirst()).reduce(Float.zero){$0+distance($1.0,$1.1)}
    #expect(abs(next.length-metres)<0.12)
    try next.guide?.validate()
    var blocked=Town()
    blocked.incidents[2]=1;blocked.incidents[3]=1
    #expect(m.bypass(in:g,town:blocked,survey:QueueSurvey([m]),clock:132)==nil)
    let bay=SpaceBooking(key:42,lot:2,road:1,position:[184,3,7],facing:[1,0],price:160,garage:2)
    var commuter=m
    commuter.driver?.cab=nil;commuter.driver?.parking=bay
    let altRoute=commuter.bypass(in:g,town:town,survey:QueueSurvey([m]),clock:132)
    let alt=try #require(altRoute)
    #expect(alt.driver?.parking?.key==42 && alt.driver?.parking?.price==160)
}
