import Foundation
import Testing
import CivicCore
@testable import Felicity

struct PassengerLimitTests {
    private func call(_ stop:Int32,_ board:Int32,_ off:Int32,_ inCar:Int32,_ back:Bool=false)->StationCall {
        StationCall(FelCall(start:28800,line:1,back:back ? 1:0,stop:stop,boarded:board,alighted:off,
                            aboard:inCar,changing:0,waited:0,earned:0,spare:0))
    }
    @Test func ratedLimitForEveryModeAndConsist() throws {
        for mode in TransitKind.allCases {
            for body in mode.choices {
                var line=Line(id:1,mode:mode,stops:[[0,0],[820,0]])
                line.fleet=LineFleet(seats:5000,vehicle:body,consist:12)
                #expect(line.seatCount==line.ratedCapacity)
                #expect(line.seatCount<=body.seats*line.consist/body.cars)
                if !mode.rail {#expect(line.consist==1)}
                if mode == .freightRail {#expect(line.seatCount==0)} else {#expect(line.seatCount>0)}
                if mode == .brt {
                    #expect(line.timetable(Railway(),8)==nil)
                    line.callsAt=[BusCall(road:1,station:0,forward:1),BusCall(road:1,station:820,forward:1)]
                }
                let expense=line.timetable(Railway(),8)?.expense
                #expect((expense ?? 0)>0)
                line.fleet?.seats=1
                #expect(line.seatCount<=1 && line.timetable(Railway(),8)?.expense==expense)
                if mode == .taxi {line.taxiStock = .cabrioletPod;#expect(line.ratedCapacity==2)}
            }
        }
        for type in Airliner.allCases {
            #expect(type.spec.model.passengerLimit==(type.cargo ? 0:type.capacity))
        }
        #expect(VehicleModel.boxTruck.passengerLimit==0 && VehicleModel.boxTruck.carrying>0)
        #expect(TransitBody.helicopter.limit(cars:12)==6)
        #expect(TransitBody.brtExpress.limit(cars:12)==142)
    }
    @Test func noStaleReservationAfterDownsizingOrRetiming() throws {
        var town=Town(sandbox:true)
        var line=Line(id:1,mode:.bus,stops:[[0,0],[406,0],[850,0]])
        line.fleet=LineFleet(vehicle:.cityBus,offset:0)
        town.lines=[line]
        town.prepareTransit()
        let events=[call(0,64,0,64),call(1,9,14,59),call(2,0,59,0)]
        town.calls=events
        try town.validateBoardings()
        town.lines[0].fleet?.vehicle = .feeder8
        #expect(throws:(any Error).self){try town.validateBoardings()}
        town.prepareTransit()
        #expect(town.calls?.isEmpty==true && town.lines[0].seatCount==39)
        town.calls=[call(0,39,0,39),call(1,23,23,39),call(2,0,39,0)]
        try town.validateBoardings()
        town.lines[0].fleet?.offset=33
        town.prepareTransit()
        #expect(town.calls?.isEmpty==true)
        town.calls=[call(0,39,0,39),call(1,22,21,39),call(2,0,39,0)]
        #expect(throws:(any Error).self){try town.validateBoardings()}
    }
    @Test func twoDirectionsAndDistinctServices() throws {
        var line=Line(id:1,mode:.brt,stops:[[0,0],[120,0],[240,0]])
        line.fleet=LineFleet(vehicle:.brtExpress,offset:0)
        line.dispatches=line.timetable(Railway(),8)
        let events=[call(0,142,0,142),call(1,0,132,10),call(2,0,10,0),
                    call(2,68,0,68,true),call(1,81,68,81,true),call(0,0,81,0,true)]
        let out=line.departureLoad(back:false,hour:8,calls:events)
        let back=line.departureLoad(back:true,hour:8,calls:events)
        #expect(out.valid && back.valid && out.load==[142,10,0] && back.load==[68,81,0])
        let next=line.departureLoad(back:false,hour:8,calls:events,excluding:[out.start])
        #expect(next.start>out.start && next.load==[0,0,0])
    }
    @Test func nativeSeatLedgerHoldsUnderScarcity() throws {
        let p=try CityGenerator.layout(blocks:13)
        var c=p.city
        for i in c.town.lines.indices {
            var fleet=c.town.lines[i].configuration
            fleet.seats=1;fleet.headway=1200
            c.town.lines[i].fleet=fleet
        }
        var seen=0
        for _ in 0..<4 {
            _=try c.advanceClock(p.graph,network:p.network)
            try c.town.validateBoardings()
            let hits=c.town.calls ?? []
            #expect(hits.allSatisfy{$0.aboard<=1})
            seen+=hits.reduce(0){$0+Int($1.boarded)}
            #expect(c.traffic.running.allSatisfy{$0.validLoad})
        }
        #expect(seen>0)
    }
}

