import Testing
import Foundation
import simd
import FelicityContracts
@testable import Felicity

private struct AirLab {
    var city:City
    var streets:StreetGraph
    init()throws {
        var c=City(land:flatLab(),plan:Plan(),town:Town(sandbox:true))
        try c.plan.make(.straight,[[-820,0],[820,0]],Section.preset(.street),c.land)
        let net=try Network(c.plan,land:c.land)
        let g=StreetGraph(c.plan,net)
        let area=Boundary(ring:[[-997,-470],[997,-470],[997,-1],[-997,-1]])
        let group=try c.town.reserveCampus(.airPortCity,area,land:c.land)
        for (i,u) in [CampusUnit.passengerTerminal,.cargoTerminal,.airControl,.hangarBay].enumerated() {
            let p=V2(Float(i*148-225),-47),n=g.nodes[g.closest(p)!]
            var l=u.asset.makeLot(id:i+1,at:p,road:n.road,index:n.index,born:0)
            l.wing=CampusWing(campus:group,unit:u)
            l.quality=0.82;l.reliability=1
            c.town.lots.append(l)
        }
        for (i,k) in [Use.tower,.tower,.tower,.office,.warehouse].enumerated() {
            let p=V2(Float(i*107-225),34),n=g.nodes[g.closest(p)!]
            var l=BuildingAsset(k,.district).makeLot(id:i+5,at:p,axis:[-1,0],road:n.road,index:n.index,born:0)
            l.quality=0.87;l.reliability=1;l.residents=l.housing*2/3
            c.town.lots.append(l)
        }
        var a=Airfield()
        let defs:[(AirsideKind,V2,V2)]=[
            (.runwayStrip,[-965,-400],[965,-400]),(.contactStand,[0,-220],[0,-150]),
            (.taxiStrip,[-952,-220],[750,-220]),(.taxiStrip,[-952,-220],[-952,-400]),
            (.freightStand,[245,-220],[245,-139])]
        for d in defs {
            try a.pave(a.design(d.0,from:d.1,to:d.2,in:area,land:c.land,net:net,lots:c.town.lots,rail:Railway()))
        }
        a.tower=true;a.hangar=true;a.passenger=1;a.cargo=2
        try a.createRoute(.coastalJet,localName:"Reed")
        try a.createRoute(.freightJet,localName:"Lime",corridor:2)
        a.carriers[0].price=1000
        c.town.campuses?[0].flights=a
        c.town.gateways=[OutsideLink(id:2,mode:.airCorridor,road:1,far:true,terminal:2)]
        c.town.hour=31;c.town.nextID=10
        c.town.reconcile()
        let ok=c.reconcilePeople(g)
        try #require(ok)
        try c.town.validateCampuses()
        city=c;streets=g
    }
    static func restore(_ c:City)throws->City {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("air-\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        return try WorldFile.read(url)
    }
}

struct AirCargoTests {
    @Test func rotationCustodyPersistsWhenServiceIsSuspended()throws {
        let fixture=try AirLab()
        var c=fixture.city
        c.town.campuses?[0].flights?.carriers[0].enabled=false
        let conditions=TradeConditions(fixture.streets,c.town,households:true)
        let quota=try #require(conditions.air[2])
        var desk=FreightQuota(link:c.town.gateways![0],corridor:0,inbound:340,outbound:340,air:quota)
        #expect(!desk.handles(.vehicle,outward:true) && desk.handles(.medicine,outward:true))
        var n=185,m=302
        var ticket=try #require(desk.bookAir(.medicine,count:&n,outward:true))
        #expect(ticket.line==2 && n==185 && ticket.stage == .toAirport)
        let inbound=try #require(desk.bookAir(.electronics,count:&m,outward:false))
        ticket.stage = .exportShed
        c.town.exchange.incoming=[
            Shipment(source:9,destination:0,amount:n,item:.medicine,due:30,serial:1,state:.held,created:29,port:2,air:ticket),
            Shipment(source:0,destination:9,amount:m,item:.electronics,due:30,serial:2,state:.held,created:29,port:2,air:inbound)]
        c.town.exchange.changes=n+m;c.town.exchange.serial=3
        var book=CivicJournal()
        try c.operateCampuses(&book)
        let f=try #require(c.town.estates[0].flights?.aircraft.first)
        #expect(f.load?.accepted==true && f.load?.total==487 && f.type.cargo)
        #expect(c.town.exchange.incoming.map{$0.air?.stage}==[.outboundFlight,.returnFlight])
        c.town.campuses?[0].flights?.carriers[1].enabled=false
        let locked=TradeConditions(fixture.streets,c.town,households:true)
        #expect(locked.air[2]?.isEmpty==true)
        c=try AirLab.restore(c)
        var broken=c.town
        broken.exchange.incoming.removeLast()
        #expect(throws:(any Error).self){try broken.validateCampuses()}
        c.traffic.exactClock=f.began+Double(f.times.last!)+0.02
        try c.operateCampuses(&book)
        try c.operateCampuses(&book)
        #expect(c.town.exchange.incoming.map{$0.air?.stage}==[.delivered,.returnFlight])
        #expect(c.town.estates[0].flights?.forwarded==n)
        c=try AirLab.restore(c)
        c.traffic.exactClock=f.began+Double(f.length)+0.02
        try c.operateCampuses(&book)
        try c.operateCampuses(&book)
        let hub=try #require(c.town.estates[0].flights)
        #expect(hub.received==m && hub.forwarded==n && hub.aircraft.isEmpty)
        #expect(c.town.exchange.incoming[1].air?.stage == .arrivals)
        #expect(c.town.exchange.incoming[1].status == .loading)
        #expect(c.town.exchange.stock(c.town.lots)==n+m)
        try c.town.validateCampuses()
    }
}
struct MigrationTests {
    @Test func migrationsUseRealIDsFlightsAndLeases()throws {
        let fixture=try AirLab()
        var c=fixture.city
        let g=fixture.streets
        let first=Set(c.people.map(\.number))
        c.town.hour+=1
        for i in [4,5,6] {c.town.lots[i].residents/=3}
        c.town.reconcile()
        let changed=c.reconcilePeople(g,advance:true)
        try #require(changed)
        let lost=first.subtracting(c.people.map(\.number))
        let queued=try #require(c.town.estates[0].flights?.migration?.queue)
        #expect(!queued.isEmpty && queued.allSatisfy{lost.contains($0.actor)})
        #expect(c.census.net==c.people.count && lost.count==c.census.departures)
        let population=c.people.count
        var journal=CivicJournal()
        try c.operateCampuses(&journal)
        let flight=try #require(c.town.estates[0].flights?.aircraft.first)
        let aboard=try #require(flight.cabin)
        #expect(aboard.arriving>0 && !aboard.leaving.isEmpty)
        #expect(aboard.valid(flight.type) && Set(aboard.leaving).isSubset(of:lost))
        #expect(c.people.count==population && c.town.estates[0].flights?.migration?.waiting==0)
        c=try AirLab.restore(c)
        c.town.campuses?[0].flights?.carriers[0].enabled=false
        c.traffic.exactClock=flight.began+Double(try #require(flight.times.last))+0.1
        c.town.hour+=1
        try c.operateCampuses(&journal)
        #expect(c.town.estates[0].flights?.migration?.emigrated==aboard.leaving.count)
        #expect(c.town.estates[0].flights?.migration?.waiting==0)
        c=try AirLab.restore(c)
        try c.operateCampuses(&journal)
        #expect(c.town.estates[0].flights?.migration?.emigrated==aboard.leaving.count)
        c.traffic.exactClock=flight.began+Double(flight.length)+0.1
        c.town.hour+=1
        try c.operateCampuses(&journal)
        #expect(c.town.estates[0].flights?.migration?.waiting==aboard.arriving)
        try c.town.occupancy(&journal,streets:g)
        let leased=journal.landings.values.reduce(0){$0+$1.count}
        #expect(leased==aboard.arriving)
        let arrived=c.reconcilePeople(g,advance:true,landings:journal.landings)
        #expect(arrived && c.census.net==c.people.count)
        let airlineResidents=c.people.filter{p in c.people.events(p.number).contains{$0.type==25}}
        #expect(airlineResidents.count==leased)
        let ids=Set(airlineResidents.map(\.number))
        let rides=c.people.plannedVisits().filter{ids.contains(Int($0.actor))}
        #expect(rides.count==leased && rides.allSatisfy{$0.origin==1 && $0.purpose==5})
        #expect(Set(rides.map{Int($0.actor)})==ids)
        try c.operateCampuses(&journal)
        let result=try #require(c.town.estates[0].flights?.migration)
        #expect(result.immigrated==leased && result.emigrated==aboard.leaving.count && result.waiting==0)
        #expect(c.census.settlement?.residual==0)
        try c.town.close(journal,households:c.census.settlement,land:c.land)
        #expect(c.town.closing?.residual==0)
        try c.town.validate()
        let copy=try AirLab.restore(c)
        #expect(copy.town.estates[0].flights?.migration==result)
    }
    @Test func passengersWithoutAHabitableAddressTransferOnce()throws {
        let lab=try AirLab()
        var town=lab.city.town
        town.campuses?[0].flights?.migration=AirMigration(arrivals:[.init(hour:town.hour,waiting:18)])
        for i in town.lots.indices where town.lots[i].housing>0 {town.lots[i].reliability=0.21}
        var journal=CivicJournal()
        try town.occupancy(&journal,streets:lab.streets)
        #expect(journal.landings.isEmpty)
        var m=try #require(town.estates[0].flights?.migration)
        m.age(town.hour+50,hotel:true)
        #expect(m.waiting==18)
        m.age(town.hour+168,hotel:true);m.age(town.hour+170,hotel:false)
        #expect(m.transferred==18 && m.immigrated==0 && m.waiting==0)
    }
}

extension AirCargoTests {
    @Test func secondTerminalControlsCheckInImmigrationAndCargoQuota()throws{
        let lab=try AirLab()
        var town=lab.city.town
        for (i,unit) in [CampusUnit.passengerTerminal,.cargoTerminal].enumerated(){
            let p=V2(479+Float(i)*174,-58)
            let node=lab.streets.nodes[lab.streets.closest(p)!]
            var lot=unit.asset.makeLot(id:10+i,at:p,road:node.road,index:node.index,born:0)
            lot.wing=CampusWing(campus:town.estates[0].id,unit:unit)
            lot.reliability=1;lot.quality=0.96
            town.lots.append(lot);town.nextID+=1
        }
        town.gateways?.append(OutsideLink(id:3,mode:.airCorridor,road:1,far:true,terminal:11))
        var field=try #require(town.estates[0].flights)
        field.carriers[0].terminalID=10
        field.carriers[1].terminalID=11
        field.carriers[1].corridor=3
        field.migration=AirMigration(queue:[DepartureCard(actor:124567,hour:28,terminal:1),DepartureCard(actor:123456,hour:29,terminal:10)])
        let active=town.members(town.estates[0].id)
        var ledger=CivicJournal()
        field.operate(active,town:town,at:30,book:&ledger)
        #expect(field.cargoSites==[2,11])
        #expect(field.aircraft.first?.cabin?.terminal==10)
        #expect(field.aircraft.first?.cabin?.leaving==[123456])
        #expect(field.migration?.queue.first?.actor==124567)
        #expect(field.counters?.checked[1]==nil)
        field.migration?.arrivals=[AdmissionQueue(hour:29,waiting:4,terminal:1),AdmissionQueue(hour:30,waiting:3,terminal:10)]
        town.campuses?[0].flights=field
        let status=TradeConditions(lab.streets,town,households:true)
        #expect(status.air[2]?.isEmpty==true)
        #expect(status.air[3]?.first?.terminal==11 && status.air[3]?.first?.line==2)
        var arrivals=ArrivalDesk(town)
        var home=BuildingAsset(.tower,.regional).makeLot(id:21,at:[500,42],road:1)
        home.reliability=1;home.quality=1;home.residents=0
        var room=9
        let admitted=arrivals.rent(&home,room:&room,streets:lab.streets)
        arrivals.close(&town)
        #expect(admitted?.terminal==10 && admitted?.count==3)
        let queue=town.estates[0].flights?.migration?.arrivals
        #expect(queue?.count==1 && queue?.first?.waiting==4 && queue?.first?.terminal==1)
    }
    @Test func slotConflictsUseSweptDistancesAndRunwayTimes()throws{
        func motion(_ key:Int,_ delay:Double,_ path:[V3])->MovementSlot {
            let route=GroundRoute(stand:key,strip:key+2,truck:false,links:[key,key+2],waypoints:Array(path.prefix(3)),end:path.last!)
            let flight=Sortie(carrier:key,type:.regionalJet,color:25,began:delay,times:[0,3,21,41],
                              points:path,pushed:1,ground:route,turn:32)
            return MovementSlot(flight)
        }
        let x=motion(1,0,[[-150,8,0],[-100,8,0],[100,8,0],[1640,8,0]])
        let alongZ:[V3]=[[0,8,-150],[0,8,-100],[0,8,100],[0,8,1640]]
        #expect(x.intersects(motion(2,0,alongZ)))
        #expect(!x.intersects(motion(2,120,alongZ)))
        #expect(!x.intersects(motion(2,0,alongZ.map{$0+[0,68,0]})))
        #expect(x.intersects(motion(1,4,alongZ)))
    }
}
