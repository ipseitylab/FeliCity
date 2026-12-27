import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct MaritimeTests {
    func waterfront(bridge:Bool=false,rise:Float=1.8,kind:WharfKind = .boxBerth)throws->(City,Network,Wharf) {
        var bed=[Float](repeating:2,count:Land.count),water=[V4](repeating:.zero,count:Land.count)
        for i in bed.indices where i%Land.n>Land.n/2 {bed[i] = -8;water[i].x=8}
        let land=Land(bed:bed,water:water)
        var c=City(land:land,plan:Plan(),town:Town(sandbox:true))
        try c.plan.make(.straight,[[-86,-370],[-86,370]],Section.preset(.street),land)
        if bridge {
            var deck=Section.preset(.street)
            deck.profile = .bridge;deck.elevation=rise
            try c.plan.make(.straight,[[310,-270],[310,270]],deck,land)
        }
        let net=try Network(c.plan,land:land),g=StreetGraph(c.plan,net)
        for (j,use) in [Use.port,.works,.warehouse,.organic].enumerated(){
            let p=V2(-61,Float(j)*103-80)
            try c.town.zone(p,as:use,in:0,net:net,streets:g,land:land,instant:true,edition:.district)
            c.town.lots[j].reliability=1;c.town.lots[j].workers=24
        }
        c.town.lots[1].output = .steel
        c.town.lots[2].output = .electronics
        c.town.lots[3].output = .fish
        let w=c.wharf(at:[0,0],kind:kind,port:1,bearing:0,automatic:true)
        _=try c.buildPort(c.marineWork(w,net:net))
        return (c,net,w)
    }
    func evolve(_ c:inout City,steps:Int=1) {
        for _ in 0..<steps {c.town.sail(0.2,land:c.land,traffic:[])}
    }
    func checkpoint(_ c:City)throws->City {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url,mode:.compact)
        let d=try WorldFile.read(url)
        #expect(d.town.harbor==c.town.harbor && d.town.exchange.incoming==c.town.exchange.incoming)
        return d
    }
    @Test func physicalBillsAndTurnaround()throws {
        var (c,n,w)=try waterfront()
        let service=try c.routeShip(from:w,via:[[350,0],[510,105]],net:n)
        var history=History()
        try history.push(c.buildPort(service))
        let g=StreetGraph(c.plan,n)
        var journal=CivicJournal()
        c.town.lots[1].stock[.steel]=224
        c.town.exchange.mined=224
        c.town.businesses(&journal,graph:g)
        #expect(c.town.exchange.incoming.contains{$0.sea?.stage == .foreignQuay})
        #expect(c.town.exchange.incoming.contains{$0.sea?.stage == .toPort})
        let registry=c.town.exchange.incoming.map(\.serial)
        #expect(!history.move(&c,undo:true))
        #expect(c.town.exchange.incoming.map(\.serial)==registry && history.canUndo)
        for _ in 0..<3 {
            c.town.hour+=1;c.town.businesses(&journal,graph:g)
            #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
        }
        #expect(c.town.exchange.incoming.contains{$0.sea?.stage == .quayside})
        #expect(c.town.exchange.exported==0 && c.town.lots[2].stock[.electronics]==nil)
        evolve(&c,steps:210)
        let sailing=try #require(c.town.harbor?.services.first)
        #expect(sailing.stage == .sailingOut && sailing.payload>0)
        c=try checkpoint(c)
        var seenInbound=false,started=false
        for _ in 0..<2400 {
            evolve(&c)
            let s=c.town.waterfront.services[0]
            if s.stage == .sailingIn && !seenInbound {
                #expect(s.payload>0)
                c=try checkpoint(c)
                seenInbound=true
            }
            if s.voyages>=1 {started=true;break}
        }
        let h=c.town.waterfront
        #expect(started && seenInbound && h.records.imported>0 && h.records.exported>0)
        #expect(!c.town.exchange.incoming.contains{$0.sea?.stage.aboard==true})
        #expect(c.town.exchange.incoming.contains{$0.sea?.stage == .landed})
        #expect(c.town.exchange.incoming.contains{$0.sea?.stage == .sailed})
        c.town.hour+=1
        c.town.portOperations(land:c.land,book:&journal)
        c.town.businesses(&journal,graph:g)
        #expect(c.town.exchange.exported==h.records.exported)
        #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
        #expect(c.town.waterfront.records.fees>0 && c.town.waterfront.records.upkeep>0)
        #expect(c.town.exchange.posted?.residual==0 && c.town.exchange.posted?.domesticResidual==0)
        try c.town.validatePortLinks()
    }
    @Test func outerApronVisibilityAndOnePurchase()throws {
        var c=try HarborInspection.city(populate:false)
        let port=try #require(c.town.harbor?.parts.first)
        let ships=c.town.waterfront.services
        for s in ships.dropLast(){_=try c.buildPort(.line(s,nil))}
        var history=History()
        let g=try Network(c.plan,land:c.land)
        let work=try c.directServices(port,net:g)
        #expect(work.price==HarborWork.directPrice(6))
        try history.push(c.buildPort(work))
        #expect(c.town.waterfront.services.count==7 && c.town.waterfront.services.contains(ships.last!))
        #expect(history.move(&c,undo:true) && c.town.waterfront.services==[ships.last!])
        #expect(history.move(&c,undo:false) && c.town.waterfront.services.count==7)
        let center=xyz(port.center,port.origin.y)
        for b in [0,6] {
            for side:Float in [-1,1] {
                let p=port.apron(b)-port.axis*119+perp(port.axis)*side*120
                let camera=Camera(focus:xyz(p,8),yaw:0.83*side,pitch:0.346,range:34)
                for aspect:Float in [0.73,1.6,2.32] {
                    let frustum=MarineProjection(camera.matrix(aspect:aspect))
                    #expect(frustum.tier(center,MarineProjection.radius(port.kind)) != nil)
                }
            }
        }
    }
    @Test func railwayReceiptsAndFallback()throws {
        var (c,_,w)=try waterfront()
        try c.plan.make(.straight,[[-134,-371],[-134,370]],.preset(.rail),c.land)
        let n=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,n)
        let crane=c.wharf(at:[-156,-133],kind:.railGantry,port:1,bearing:0,automatic:true)
        _=try c.buildPort(c.marineWork(crane,net:n))
        _=try c.buildPort(c.routeShip(from:w,via:[[430,0]],net:n))
        let line=try #require(c.town.harbor?.services.first?.id)
        let id=try #require(c.town.gateways?.first?.id)
        let loc=Dictionary(uniqueKeysWithValues:c.town.lots.compactMap{l in g.address(l).map{(l.id,$0)}})
        let loads=[14,43,8]
        c.town.exchange.incoming=loads.enumerated().map {i,n in
            Shipment(source:0,destination:3,amount:n,item:.electronics,due:1,serial:i+1,state:.loading,
                     created:0,port:id,sea:SeaNote(line:line,stage:.landed))
        }
        c.town.exchange.serial=4
        c.town.exchange.mined=65
        var closed=c
        let track=c.plan.roads.last!.id
        closed.traffic.freight(&closed.town,graph:g,locations:loc,closures:[track],seed:true)
        #expect(!closed.traffic.running.contains{$0.model == .freightLoco})
        #expect(closed.town.waterfront.records.railFreight==0)
        c.traffic.freight(&c.town,graph:g,locations:loc,closures:[],seed:true)
        let loco=try #require(c.traffic.running.first{$0.model == .freightLoco})
        #expect(loco.roadUser == .cargoRail && loco.driver?.wagons?.waybills==[2,3])
        #expect(c.town.exchange.incoming.allSatisfy{$0.status == .hauling && $0.vehicle==loco.driver?.id})
        for _ in 0..<47 {c.traffic.simulateStep(0.1,town:&c.town,net:g,land:c.land)}
        c=try checkpoint(c)
        var interrupted=c
        interrupted.traffic.resolve(loco,interrupted:true)
        interrupted.traffic.running=[]
        interrupted.traffic.postFreight(&interrupted.town)
        #expect(interrupted.town.waterfront.records.railFreight==0 && interrupted.town.exchange.incoming.allSatisfy{$0.status == .held})
        for _ in 0..<1200 where !c.traffic.running.isEmpty {c.traffic.simulateStep(0.1,town:&c.town,net:g,land:c.land)}
        c.traffic.postFreight(&c.town)
        c.traffic.postFreight(&c.town)
        #expect(c.traffic.running.isEmpty && c.town.waterfront.records.railFreight==65)
        #expect(c.town.exchange.incoming.allSatisfy{$0.status == .received && $0.vehicle==nil})
        #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
    }
    @Test func highDeckDoesNotInterruptTraffic()throws {
        var (c,n,w)=try waterfront(bridge:true,rise:10,kind:.fishingDock)
        _=try c.buildPort(c.bridgeWork(at:[310,0],design:.doubleBascule,radius:32,net:n))
        _=try c.buildPort(c.routeShip(from:w,via:[[514,0]],net:n))
        let lane=try #require(c.town.harbor?.services.first?.course)
        #expect(lane.clearance>SeaHull.seineBoat.mast && lane.passages.isEmpty)
        evolve(&c,steps:1610)
        #expect(c.town.waterfront.bridges[0].cycles==0 && c.town.waterfront.records.landings>0)
    }
    @Test func bridgeProtectionAndMovableDeck()throws {
        for design in SpanDesign.allCases {
            var (c,n,w)=try waterfront(bridge:true,kind:.fishingDock)
            #expect(throws:Violation.self){try c.routeShip(from:w,via:[[514,0]],net:n)}
            _=try c.buildPort(c.bridgeWork(at:[310,0],design:design,radius:32,net:n))
            _=try c.buildPort(c.routeShip(from:w,via:[[514,0]],net:n))
            var span=try #require(c.town.harbor?.bridges.first)
            #expect(c.town.waterfront.services.first?.course.passages.count==1)
            for _ in 0..<80 {span.tick(0.2,requests:1,shipInside:false,deckBusy:true,queue:1)}
            #expect(span.state == .drainingDeck && span.progress==0 && span.red)
            #expect(span.limit(span.center+xyz(span.axis*(span.stopLine+5),0),heading:-span.axis,extent:2,speed:1,brake:3) != nil)
            var passed=false
            for _ in 0..<2400 {
                evolve(&c)
                let current=c.town.waterfront
                let ship=current.services[0],span=current.bridges[0]
                if abs(ship.position.x-310)<ship.hull.length/2+span.halfWidth {
                    #expect(span.clear && span.red)
                    passed=true
                }
                if ship.voyages>=1 {break}
            }
            #expect(passed && c.town.waterfront.bridges[0].cycles>=2)
            #expect(c.town.waterfront.records.landings>0)
            #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
        }
    }
    @Test func fisheriesSupplyAndSpecialization()throws {
        var (c,n,w)=try waterfront(kind:.fishingDock)
        _=try c.buildPort(c.routeShip(from:w,via:[[196,0],[266,95]],net:n))
        let farm=c.wharf(at:[132,175],kind:.netFarm,port:1,bearing:0,automatic:false)
        _=try c.buildPort(c.marineWork(farm,net:n))
        _=try c.buildPort(.specialization(2,nil,.fishCannery))
        _=try c.buildPort(.specialization(4,nil,.seafoodHall))
        c.town.exchange.imports=false
        c.town.environment.lockedWeather = .thunderstorm
        evolve(&c,steps:294)
        #expect(c.town.waterfront.services[0].hold == .shipWeather)
        c.town.environment.lockedWeather = .sunshine
        evolve(&c,steps:925)
        let g=StreetGraph(c.plan,n)
        var book=CivicJournal(),made=false,supplied=false
        for _ in 0..<72 {
            c.town.hour+=1
            c.town.portOperations(land:c.land,book:&book)
            c.town.businesses(&book,graph:g)
            made=made || c.town.exchange.incoming.contains{$0.source==1 && $0.destination==2 && $0.item == .fish}
            supplied=supplied || c.town.exchange.incoming.contains{$0.source==2 && $0.destination==4 && $0.item == .snacks}
            #expect(c.town.exchange.balance==c.town.exchange.stock(c.town.lots))
        }
        let h=c.town.waterfront
        #expect(h.records.farmHarvest>0 && h.records.landings>0)
        #expect(made && supplied && !h.grounds.isEmpty)
        var polluted=c.land
        polluted.water[Land.index(farm.center)].w=6
        #expect(Harbor.habitat(farm.center,land:polluted,weather:c.town.environment)==0)
        _=try checkpoint(c)
    }
    @Test func routeSafetyAndAtomicEditing()throws {
        var (c,n,w)=try waterfront()
        #expect(throws:Violation.self){try c.routeShip(from:w,via:[[300,0],[140,0]],net:n)}
        #expect(throws:Violation.self){try c.routeShip(from:w,via:[[366,0],[420,269],[-21,304]],net:n)}
        var h=History()
        try h.push(c.buildPort(c.routeShip(from:w,via:[[450,0]],net:n)))
        let before=c.town.waterfront
        #expect(throws:Violation.self){try c.buildPort(c.removeQuay(w))}
        let rival=c.wharf(at:[241,0],kind:.netFarm,port:1,bearing:0,automatic:false)
        #expect(throws:Violation.self){try c.marineWork(rival,net:n)}
        #expect(before==c.town.waterfront)
        c.town.harbor?.records.fees=361
        #expect(h.move(&c,undo:true) && c.town.waterfront.services.isEmpty)
        #expect(c.town.waterfront.records.fees==361)
        #expect(h.move(&c,undo:false) && c.town.waterfront.services.count==1)
        c.town.harbor?.services[0].payload=1
        #expect(throws:Violation.self){try c.town.validatePortLinks()}
    }
}
extension MaritimeTests {
    @Test func autonomousShorePowerAndManifestRecovery()throws {
        var c=try HarborInspection.city(populate:false)
        let h=c.town.waterfront
        #expect(h.services.count==7 && h.parts.count==1)
        #expect(h.parts[0].kind.cost>WharfKind.allCases.filter{$0 != .oceanTerminal}.map(\.cost).max()!)
        #expect(h.parts[0].kind.size==[949,2350])
        c.town.lots[0].workers=465;c.town.lots[0].reliability=1
        c.town.lots[0].delivery=Availability(electric:1,water:1,pressure:1,drain:1,heat:1,signal:1)
        let gate=try #require(c.town.gateways?.first)
        var serial=1
        for ship in h.services {
            for _ in 0..<5 {
                let note=SeaNote(line:ship.id,stage:.quayside)
                c.town.exchange.incoming.append(Shipment(source:1,destination:0,amount:10,item:.furniture,due:5,serial:serial,state:.held,created:0,port:gate.id,sea:note))
                c.town.exchange.mined+=10;serial+=1
            }
            c.town.exchange.incoming.append(Shipment(source:0,destination:1,amount:21,item:.chemicals,due:5,serial:serial,state:.loading,created:0,port:gate.id,sea:SeaNote(line:ship.id,stage:.foreignQuay)))
            serial+=1;c.town.exchange.imported+=21
        }
        c.town.exchange.serial=serial
        evolve(&c,steps:58)
        #expect(c.town.waterfront.services.allSatisfy{$0.lifts?.count==5})
        #expect(c.town.exchange.incoming.filter{$0.sea?.stage == .yardLift}.count==35)
        c.town.lots[0].delivery?.electric=0
        evolve(&c,steps:12)
        let frozen=c.town.waterfront.services.map(\.lifts)
        evolve(&c,steps:195)
        #expect(c.town.waterfront.services.map(\.lifts)==frozen && c.town.waterfront.records.autoBoxes==0)
        #expect(c.town.waterfront.services.allSatisfy{$0.hold == .terminalPower})
        c=try checkpoint(c)
        c.town.lots[0].delivery?.electric=1
        evolve(&c,steps:177)
        #expect(c.town.waterfront.services.allSatisfy{$0.payload==50 && $0.stage == .sailingOut})
        c=try checkpoint(c)
        evolve(&c,steps:2495)
        try c.town.validatePortLinks()
        let ledger=c.town.waterfront.records
        #expect(ledger.autoBoxes==42 && ledger.imported==147 && ledger.exported==350)
        #expect(c.town.waterfront.services.allSatisfy{$0.voyages==1 && $0.payload==0})
        #expect(c.town.exchange.incoming.filter{$0.sea?.stage == .landed}.count==7)
        #expect(c.town.exchange.incoming.filter{$0.sea?.stage == .sailed}.count==35)
        #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
        #expect(c.town.exchange.incoming.allSatisfy{$0.vehicle==nil})
    }
    @Test func deepWaterOnRotatedSurveyAndHiddenFaces()throws {
        let land=try HarborInspection.coast(turn:true)
        let port=Wharf(id:3,port:2,kind:.oceanTerminal,origin:[0,5.7,-4],axis:[0,-1])
        try port.verifyDeepWater(land)
        for i in 0..<port.slots {
            let course=try ShippingLane(start:port.start(i),direction:port.axis,via:[port.start(i)+port.axis*900],hull:.oceanCarrier)
            #expect(course.valid && course.length>890)
        }
        let shallow=Wharf(id:3,port:2,kind:.oceanTerminal,origin:[0,5.7,927],axis:[0,-1])
        #expect(throws:Violation.self){try shallow.verifyDeepWater(land)}
        for k in SeaHull.allCases where k.freight {
            let empty=Exterior(hull:k,loaded:false),full=Exterior(hull:k,loaded:true)
            #expect(full.count>=empty.count && full.count<185_000)
            #expect(full.count%3==0 && full.envelope.count>500)
            #expect(full.vertices.allSatisfy{$0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite})
            #expect(full.vertices.contains{$0.w <= -4194304})
        }
    }
}
