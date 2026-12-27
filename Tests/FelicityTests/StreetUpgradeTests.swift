import Foundation
import simd
import Testing
@testable import Felicity

private final class Widening {
    var city:City
    var before:Network
    var road:RoadIntent
    var ghost:Preview
    // Keep lot placement temporaries out of the preview renderer's stack.
    // Tests also run on 512 KiB Swift concurrency workers in Debug.
    private static func setup(_ crowded:Bool)throws->(City,Network) {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-290,0],[290,0]],Section.preset(.street),land)
        let n=try Network(plan,land:land)
        let graph=StreetGraph(plan,n)
        var t=Town(sandbox:true)
        try t.zone([-90,9],as:.clinic,in:0,net:n,streets:graph,land:land,instant:true,edition:.district)
        t.lots[0].campus=CivicBuilding(sockets:[4:.helipad])
        t.lots[0].fleet=FleetSelection(enabled:[.airAmbulance:[.airLift]])
        t.lots[0].cash=19_100
        if crowded {
            // A second active property one metre behind the clinic leaves
            // no room for the larger front setback or a frontage slide.
            var rear=t.lots[0]
            rear.id=2;rear.center-=perp(rear.tangent)*(rear.footprint.y+1.06)
            t.lots.append(rear);t.nextID=3
        }
        return (City(land:land,plan:plan,town:t),n)
    }
    init(crowded:Bool=true)throws {
        let (base,n)=try Self.setup(crowded)
        let wide=BoulevardKit.cadTransit.section
        let r=RoadIntent(points:[[-96,0]],mode:.replace,section:wide,gap:40,angle:0,radius:30,grid:3,ignore:false,revision:1)
        city=base
        let after=try r.proposed(base,n)
        ghost=try Preview(city:base,next:after,base:n,erase:false)
        before=n;road=r
    }
    func widen(){
        city.plan=ghost.candidate
        ghost.setbacks.apply(to:&city.town,reverse:false)
    }
}

@Test func upgradeAdvisesAndRetainsServicesWhereNewConstructionWouldBeBlocked()throws {
    let lab=try Widening()
    var addition=lab.road
    addition.mode = .straight
    let old=lab.city.town.lots
    #expect(lab.ghost.obstacle==nil)
    #expect(lab.ghost.setbacks.additions==[old[0].id])
    #expect(!lab.road.conflicts(lab.city.town,lab.before,lab.ghost.net))
    #expect(addition.conflicts(lab.city.town,lab.before,lab.ghost.net))
    lab.widen()
    #expect(lab.city.town.lots==old)
    #expect(lab.city.town.setbacks==[1])
    let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
    defer {try? FileManager.default.removeItem(at:file)}
    try WorldFile.write(lab.city,to:file)
    let loaded=try WorldFile.read(file)
    #expect(loaded.town.setbacks==[1])
    let clear=RoadSetbacks(city:lab.city,next:lab.before,prior:lab.ghost.net,changed:[1],wider:true)
    #expect(clear.before==[1] && clear.after.isEmpty)
}
@Test func relocationUndoRetainsLiveWorkersCashAndServiceFleet()throws{
    let lab=try Widening()
    lab.widen()
    let graph=StreetGraph(lab.city.plan,lab.ghost.net)
    let old=lab.city.town.lots[0]
    let offer=lab.city.town.relocation(old.id,at:[140,-15],land:lab.city.land,net:lab.ghost.net,graph:graph,
                                     index:lab.ghost.world.cache.parcels)
    let target=try #require(offer)
    #expect(target.valid)
    let edit=try lab.city.town.moveSite(target)
    #expect(lab.city.town.setbacks.isEmpty)
    let new=lab.city.town.lots[0]
    #expect(new.center != old.center && new.fleet==old.fleet && new.civic==old.civic)
    #expect(new.cash==old.cash)
    lab.city.town.lots[0].cash+=800
    lab.city.town.lots[0].workers=1
    edit.apply(&lab.city,reverse:true)
    #expect(lab.city.town.lots[0].center==old.center && lab.city.town.setbacks==[1])
    #expect(lab.city.town.lots[0].cash==old.cash+800)
    edit.apply(&lab.city,reverse:false)
    #expect(lab.city.town.lots[0].center==new.center && lab.city.town.setbacks.isEmpty)
    #expect(lab.city.town.lots[0].workers==1)
}

@Test func upgradeRetreatsIntoVacantRearYardAndKeepsLiveServices()throws {
    let lab=try Widening(crowded:false)
    let before=lab.city.town.lots[0]
    #expect(lab.ghost.setbacks.additions.isEmpty)
    #expect(lab.ghost.setbacks.moves.map(\.id)==[before.id])
    lab.widen()
    let next=lab.city.town.lots[0]
    #expect(dot(next.center-before.center,perp(before.tangent)) < -1)
    #expect(abs(dot(next.center-before.center,before.tangent))<0.2)
    #expect(next.fleet==before.fleet && next.civic==before.civic && next.cash==before.cash)
    #expect(!Plot(next).overlapsRoad(lab.ghost.net,base:lab.city.land.h(next.center),top:next.roof(on:lab.city.land)))
    #expect(lab.city.town.setbacks.isEmpty)
    lab.city.town.lots[0].cash+=723
    lab.ghost.setbacks.apply(to:&lab.city.town,reverse:true)
    #expect(lab.city.town.lots[0].center==before.center)
    #expect(lab.city.town.lots[0].cash==before.cash+723)
    lab.ghost.setbacks.apply(to:&lab.city.town,reverse:false)
    #expect(lab.city.town.lots[0].center==next.center)
}
