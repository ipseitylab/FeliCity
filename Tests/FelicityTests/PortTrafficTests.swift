import Foundation
import Metal
import Testing
import simd
import FelicityContracts
@testable import Felicity

extension MaritimeTests {
    @Test func assistedCourseAvoidsFarmAndUsesCertifiedTurns() throws {
        var (c,n,w)=try waterfront(kind:.fishingDock)
        let farm=c.wharf(at:w.start+w.axis*235,kind:.netFarm,port:1,bearing:0,automatic:false)
        _=try c.buildPort(c.marineWork(farm,net:n))
        let before=c.town.waterfront
        #expect(throws:Violation.self){try c.routeShip(from:w,via:[w.start+w.axis*420],net:n)}
        let work=try c.suggestSailing(from:w,slot:0,net:n)
        #expect(c.town.waterfront==before && work.price>0)
        _=try c.buildPort(work)
        let ship=try #require(c.town.harbor?.services.first)
        #expect(ship.course.valid && ship.course.depth>=ship.hull.minimumDepth)
        #expect(ship.course.waypoints.count==2 && ship.course.length>400)
        evolve(&c,steps:1250)
        #expect(c.town.waterfront.records.landings>0)
        #expect(throws:Violation.self){try c.suggestSailing(from:w,slot:1,net:n)}
    }

    @Test func partialLoadsWaitThenClearWithOrWithoutStopOrder() throws {
        var (c,n,w)=try waterfront()
        _=try c.buildPort(c.suggestSailing(from:w,slot:0,net:n))
        c.town.harbor?.services[0].loadTarget=80
        let ship=try #require(c.town.harbor?.services.first)
        let gate=try #require(c.town.gateways?.first)
        let graph=StreetGraph(c.plan,n)
        let desk=TradeConditions(graph,c.town,households:false)
        var quota=FreightQuota(link:gate,corridor:0,inbound:3000,outbound:3000,routes:desk.marine[gate.id])
        var amount=2*ship.hull.load
        #expect(quota.book(.steel,count:&amount,outward:true)?.line==ship.id)
        #expect(amount==ship.hull.load)
        c.town.exchange.incoming=[
            Shipment(source:2,destination:0,amount:15,item:.steel,due:1,serial:1,state:.held,created:0,port:gate.id,
                     sea:SeaNote(line:ship.id,stage:.quayside)),
            Shipment(source:0,destination:3,amount:26,item:.electronics,due:1,serial:2,state:.loading,created:0,port:gate.id,
                     sea:SeaNote(line:ship.id,stage:.foreignQuay))]
        c.town.exchange.mined=15;c.town.exchange.imported=26;c.town.exchange.serial=3
        evolve(&c,steps:200)
        #expect(c.town.waterfront.services[0].hold == .gatheringCargo)
        c=try checkpoint(c)
        var scheduled=c
        evolve(&scheduled,steps:280)
        #expect(scheduled.town.waterfront.services[0].stage == .sailingOut)
        var filled=c
        filled.town.exchange.incoming[1]=Shipment(source:0,destination:3,amount:700,item:.electronics,due:1,serial:2,
                state:.loading,created:0,port:gate.id,sea:SeaNote(line:ship.id,stage:.foreignQuay))
        filled.town.exchange.imported=700
        evolve(&filled,steps:10)
        #expect(filled.town.waterfront.services[0].stage == .sailingOut)
        c.town.harbor?.services[0].enabled=false
        let stopped=TradeConditions(graph,c.town,households:false)
        #expect(stopped.marine[gate.id]?.isEmpty==true)
        evolve(&c,steps:10)
        #expect(c.town.waterfront.services[0].payload==15)
        c=try checkpoint(c)
        evolve(&c,steps:1700)
        let result=c.town.waterfront
        #expect(result.services[0].voyages==1 && result.services[0].statusKey=="sailingPaused")
        #expect(result.records.imported==26 && result.records.exported==15)
        #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
        let board=PortTraffic(port:1,harbor:result,orders:c.town.exchange.incoming)
        #expect(board.total.bills==2 && board.total.open==0)
        #expect(board.byShip[ship.id]?.products[.electronics]==26)
        #expect(PortTraffic(port:2,harbor:result,orders:c.town.exchange.incoming).total.bills==0)
        try c.town.validatePortLinks()
    }

    @Test func stoppedTerminalFinishesAllBookingsBeyondFirstCraneCycle() throws {
        var c=try HarborInspection.city(populate:false)
        let gate=try #require(c.town.gateways?.first)
        let ship=c.town.waterfront.services[3]
        c.town.lots[0].workers=465;c.town.lots[0].reliability=1
        c.town.lots[0].delivery=Availability(electric:1,water:1,pressure:1,drain:1,heat:1,signal:1)
        for i in 1...8 {
            c.town.exchange.incoming.append(Shipment(source:1,destination:0,amount:9,item:.food,due:1,serial:i,state:.held,
                    created:0,port:gate.id,sea:SeaNote(line:ship.id,stage:.quayside)))
        }
        c.town.exchange.mined=72;c.town.exchange.serial=9
        evolve(&c,steps:12)
        #expect(c.town.waterfront.services[3].lifts?.count==6)
        c.town.harbor?.services[3].enabled=false
        c=try checkpoint(c)
        evolve(&c,steps:500)
        #expect(c.town.waterfront.services[3].payload==72 && c.town.waterfront.records.autoBoxes==8)
        try c.town.validatePortLinks()
        evolve(&c,steps:2300)
        #expect(c.town.waterfront.records.exported==72 && c.town.waterfront.services[3].voyages==1)
        #expect(c.town.waterfront.services[3].statusKey=="sailingPaused")
        try c.town.validatePortLinks()
    }

    @Test @MainActor func depthRecheckPreservesPositionAndCargo() throws {
        var (c,n,w)=try waterfront()
        _=try c.buildPort(c.suggestSailing(from:w,slot:0,net:n))
        let gate=try #require(c.town.gateways?.first)
        let line=c.town.waterfront.services[0].id
        c.town.exchange.incoming=[Shipment(source:2,destination:0,amount:15,item:.steel,due:1,serial:1,
            state:.held,created:0,port:gate.id,sea:SeaNote(line:line,stage:.quayside))]
        c.town.exchange.mined=15;c.town.exchange.serial=2
        evolve(&c,steps:220)
        let ship=c.town.waterfront.services[0]
        #expect(ship.distance>0 && ship.payload==15)
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(c)
        s.inspectShip(ship)
        let at=Land.index(ship.course.at(ship.course.length/2))
        let water=s.city.land.water[at]
        s.city.land.water[at] = .zero
        try s.city.surveyPorts(s.built.net)
        s.resurveySailing()
        #expect(s.chosenShip?.course.blocked == .shallowChannel)
        s.city.land.water[at]=water
        s.resurveySailing()
        let resumed=try #require(s.chosenShip)
        #expect(resumed.course.blocked==nil && resumed.distance==ship.distance && resumed.payload==15)
        #expect(s.city.town.exchange.incoming==c.town.exchange.incoming)
        try s.city.town.validatePortLinks()
    }

    @Test @MainActor func selectRenderedHullAndTrackThroughEditor() throws {
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(HarborInspection.city(populate:false))
        let fleet=s.city.town.waterfront,ship=fleet.services[2],dock=fleet.parts[0]
        let pose=ship.pose(dock)
        #expect(distance(pose.point,ship.position)>100)
        s.inspectMap()
        let size=V2(1200,800)
        s.viewRig.camera=Camera(focus:xyz(pose.point,ship.watchHeight),yaw:1.57,pitch:0.6,range:465)
        s.pointer(size/2,size:size);s.click()
        #expect(s.atPort && s.chosenShip?.id==ship.id && s.marine.page == .portRoutes)
        s.toggleShipWatch()
        let before=s.viewRig.camera.focus
        s.city.town.harbor?.services[2].apron=0.65
        let epoch=s.modelEpoch
        s.trackShip()
        #expect(distance(before,s.viewRig.camera.focus)>60 && s.modelEpoch==epoch)
        s.back()
        #expect(!s.marine.active && s.atPort)
        s.configureShip{$0.enabled=false}
        s.removeSailing()
        #expect(s.chosenShip==nil)
        s.surveySailing()
        #expect(s.marine.proposal?.course != nil && s.chosenShip==nil)
        s.back()
        #expect(s.marine.proposal==nil && s.chosenShip==nil)
        s.surveySailing()
        s.finishCurve()
        #expect(s.chosenShip?.bay==2 && s.city.town.waterfront.services.count==7)
        try s.city.town.validatePortLinks()
    }
}
