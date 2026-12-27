import Foundation
import Testing
import simd
@testable import Felicity

@Suite(.serialized)
struct MetropolitanAirportTests {
    private func initial()throws->City {
        var state=try City.start(sample:false)
        state.town=Town(sandbox:true)
        return state
    }

    @Test func reservationsAvoidOccupiedTerrain()throws {
        var city=try initial()
        let proposal=AirportPlan(size:.metroField,center:[0,0],angle:5)
        #expect(throws:(any Error).self){try AirportEarthwork.survey(proposal,city)}
        let offMap=AirportPlan(size:.cityField,center:[16010,-15000],angle:35)
        #expect(throws:(any Error).self){try AirportEarthwork.survey(offMap,city)}
        let terrain=try AirportEarthwork.scout(size:.cityField,angle:45,near:[2800,0],in:city)
        let center=terrain.layout.center
        city.town.lots=[BuildingAsset(.cottage,.local).makeLot(at:center)]
        #expect(throws:(any Error).self){try terrain.validate(city)}
        city.town.lots.removeAll()
        try city.plan.make(.straight,[center-40,center+56],.preset(.street),city.land)
        #expect(throws:(any Error).self){try terrain.validate(city)}
    }

    @Test(arguments:[AirportScale.cityField,.twinField,.metroField])
    func playfield(_ size:AirportScale)throws {
        let input=try initial()
        let angle=size == .cityField ? 0:size == .twinField ? 28:12
        let quote=try AirportEarthwork.scout(size:size,angle:angle,near:[-3000,1000],in:input)
        let plan=quote.layout
        #expect(quote.total>=quote.construction && quote.grading>=0)
        let built=try AirportWorks(quote,in:input,district:0)
        try verify(built,plan:plan)
        try history(input,built)
        if size == .metroField {try operate(built.city)}
    }
    private func verify(_ built:AirportWorks,plan:AirportPlan)throws {
        let town=built.city.town,id=built.estate
        let decks=built.city.plan.roads.filter{$0.section.profile == .bridge}
        #expect(decks.count==(plan.size == .cityField ? 0:2))
        #expect(built.network.unsupported.isEmpty)
        for deck in decks {
            try TerminalAccessTests.verify(deck,in:built.city,net:built.network,graph:built.streets)
        }
        let field=try #require(town.estates.first?.flights)
        #expect(field.board.count==field.stands.count)
        #expect(Set(field.board.map(\.strip)).count==plan.size.count)
        #expect(town.members(id).count==plan.modules.count)
        #expect(town.members(id).allSatisfy{built.streets.address($0) != nil})
        #expect(field.stands.allSatisfy{p in p.kind.freight || field.board.contains{$0.stand==p.id && $0.available>1800}})
        #expect(town.members(id).allSatisfy{site in
            !field.pavements.contains{Plot(site).overlaps($0.plot)}
        })
        for r in field.board where !r.truck {
            let type:Airliner=field.fits(.doubleDeckJet,r) ? .doubleDeckJet:.coastalJet
            let service=AirService(id:1,name:"Test",paint:45,type:type)
            let attempt=Sortie.depart(service,on:r,now:302)
            #expect(attempt?.valid==true)
        }
        if plan.size == .metroField {
            #expect(field.stands.count>=100 && field.longest>=4000)
            #expect(town.members(id).filter{$0.wing?.unit == .hubTerminal}.count==8)
        }
    }
    private func history(_ original:City,_ built:AirportWorks)throws {
        var record=History()
        try record.push(built.change)
        var city=built.city
        let terminal=try #require(city.town.lots.first { $0.wing?.unit.headhouse==true })
        let previous=city.town.gateways
        city.town.gateways=[OutsideLink(id:1,mode:.airCorridor,road:terminal.road,far:true,terminal:terminal.id)]
        let blocked=record.move(&city,undo:true)
        #expect(!blocked && record.canUndo && city.town.lots==built.city.town.lots)
        city.town.gateways=previous
        if let cargo=city.town.lots.first(where:{$0.wing?.unit == .cargoTerminal})?.id {
            let waybill=AirWaybill(terminal:cargo,line:1,stage:.exportShed)
            let shipment=Shipment(source:terminal.id,destination:0,amount:1,item:.medicine,due:30,
                                  serial:1,state:.held,created:29,port:1,air:waybill)
            try #require(shipment.valid)
            city.town.exchange.incoming.append(shipment)
            let removed=record.move(&city,undo:true)
            #expect(!removed && record.canUndo && city.town.exchange.incoming.last==shipment)
            city.town.exchange.incoming.removeLast()
        }
        let before=record.move(&city,undo:true)
        #expect(before && city.town.estates.isEmpty && city.town.lots.isEmpty)
        #expect(city.plan.roads.count==original.plan.roads.count)
        #expect(city.land.region.detail.count==original.land.region.detail.count)
        #expect(city.land.bed==original.land.bed)
        let after=record.move(&city,undo:false)
        #expect(after && city.town.estates==built.city.town.estates)
        #expect(city.town.lots.count==built.city.town.lots.count)
        #expect(city.land.region.detail.count==built.city.land.region.detail.count)
    }
    private func operate(_ input:City)throws {
        var state=input
        var field=try #require(state.town.estates.first?.flights)
        var active=state.town.lots
        for i in active.indices {active[i].reliability=1}
        for i in 0..<20 {
            try field.createRoute(i%4==3 ? .doubleDeckJet:.coastalJet,localName:"FC\(i+11)")
            field.carriers[i].queued=100
        }
        var journal=CivicJournal()
        field.operate(active,town:state.town,at:100,book:&journal)
        #expect(field.passenger != nil && field.ready && field.hangar)
        #expect((field.counters?.boarded ?? 0)>0)
        #expect((field.counters?.terminals.count ?? 0)==8)
        #expect(Set(field.aircraft.map(\.ground.strip)).count==4)
        #expect(Set(field.aircraft.map(\.ground.stand)).count==field.aircraft.count)
        for i in field.aircraft.indices {
            let first=MovementSlot(field.aircraft[i])
            for j in 0..<i {#expect(!first.intersects(MovementSlot(field.aircraft[j])))}
        }
        for flight in field.aircraft {#expect((flight.cabin?.outbound ?? 0)<=flight.type.capacity)}
        state.town.campuses?[0].flights=field
        state.traffic.exactClock=102
        state.traffic.time=102
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(state,to:file)
        let restored=try WorldFile.read(file)
        let equal=restored.town.estates.first?.flights==field
        #expect(equal)
    }
}
