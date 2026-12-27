import Foundation
import Testing
import simd
@testable import Felicity

@Test func policeRotorDispatchMatchesRenderedApronAndActiveReservation()throws{
    var l=try MotorLab([.policeHQ,.apartment,.apartment])
    var station=l.city.town.lots[0]
    station.fleet=FleetSelection(enabled:[.airPatrol:[.rescueRotor]])
    l.city.town.lots[0]=station
    let geometry=try Geometry(l.city,net:Network(l.city.plan,land:l.city.land))
    let pads=geometry.cityMesh.library.pads
    #expect(pads.count==3)
    let apron=try #require(station.flightLine)
    var response=ResponsePool(l.city.town,l.graph,active:[])
    let target=DispatchTarget(task:.patrolFlight,place:2,address:1,point:l.city.town.lots[1].center,
                              district:0,road:1,quantity:1,urgency:0)
    let matched=response.dispatch(target,lots:l.city.town.lots,number:33)
    let run=try #require(matched)
    #expect(run.vehicle == .rescueRotor && run.landingPad==apron.chargers)
    #expect(response.dispatch(target,lots:l.city.town.lots,number:34)==nil)
    #expect(pads.allSatisfy{$0.line.duty.paint == .policeService})
    var office=PublicWorks()
    office.operations=[run]
    l.city.town.publicWorks=office
    l.city.deploy(l.graph)
    let vehicle=try #require(l.city.traffic.running.first{$0.driver?.taskID==run.id})
    let position=try #require(pads.first{$0.bay==run.landingPad}).position
    #expect(distance(position,vehicle.position)<0.001)
    #expect(distance(position,vehicle.route.last!)<0.001)
    #expect(vehicle.look == .policeService && vehicle.model == run.vehicle)
    // Changing the roster only changes future flights. No second departure
    // from a bay that's still reserved by the original run.
    l.city.town.lots[0].fleet=FleetSelection(enabled:[.airPatrol:[.airLift,.patrolQuad]])
    var next=ResponsePool(l.city.town,l.graph,active:[run])
    let alternate=next.dispatch(target,lots:l.city.town.lots,number:35)
    let drone=try #require(alternate)
    #expect(drone.vehicle == .patrolQuad && drone.landingPad != run.landingPad)
}
@Test func airfieldAnchorsMatchAllEditionsAndLegacyRoofSockets()throws{
    let uses:[Use]=[.traumaBase,.fireBase,.police,.policeHQ,.clinic,.hospital,.disasterResponse,.shelter,.fire,.airport,.port,.station]
    var l=try MotorLab(uses,step:65)
    for edition in BuildingEdition.allCases.map(Optional.some)+[nil] {
        for k in l.city.town.lots.indices {
            var site=l.city.town.lots[k]
            site.edition=edition
            if Attachment.helipad.accepts(site.kind) {
                site.campus=CivicBuilding(sockets:[0:.vehicleBay,4:.helipad])
            }
            site.tangent=unit([Float(k)*0.179-1,0.48])
            l.city.town.lots[k]=site
        }
        let geometry=try Geometry(l.city,net:Network(l.city.plan,land:l.city.land))
        let pads=geometry.cityMesh.library.pads
        for site in l.city.town.lots {
            let local=pads.filter{$0.base==site.id}
            let line=try #require(site.flightLine)
            #expect(!local.isEmpty && local.count==line.count)
            #expect(site.duties.contains(line.duty))
            #expect(site.operatingRoles.contains{$0.flight && $0.duty==line.duty})
            for p in local {
                let origin=site.landing(p.bay,at:l.city.land.h(site.center)+0.16)
                #expect(distance(origin,p.position)<0.001)
                let model=try #require(line.assigned(p.bay,from:line.duty.choices))
                #expect(model.aerial && model.isDrone==(p.bay<line.chargers))
            }
        }
    }
}
@Test func precinctRetainsDroneBaysAfterRoofUpgrade()throws {
    var site=BuildingAsset(.police,.regional).makeLot()
    let before=try #require(site.flightLine)
    let town=Town(sandbox:true)
    #expect(town.models(.airPatrol,at:site)==[.patrolQuad])
    #expect(before.helidecks==0)
    let position=site.landing(1,at:16)
    site.campus=CivicBuilding(sockets:[4:.helipad])
    let after=try #require(site.flightLine)
    #expect(site.landing(1,at:16)==position)
    #expect(after.chargers==before.chargers && after.helidecks==1)
    let permitted=town.models(.airPatrol,at:site)
    let dock=after.chargers
    #expect(after.assigned(dock,from:permitted,shift:0) == .rescueRotor)
    #expect(after.assigned(dock,from:permitted,shift:1) == .airLift)
    #expect(after.assigned(0,from:[.rescueRotor])==nil)
}
