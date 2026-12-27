import Foundation
import simd
import Testing
@testable import Felicity

@Suite(.serialized) struct TransitTests {
    @Test func deepInterchangeAndStations()throws {
        var c=try City.introduction()
        let rail=c.town.rapid
        try rail.validate()
        #expect(rail.stations.count==7)
        let hall=rail.stations.values.filter{distance($0.center.plane,[-350,-182])<1}
        #expect(hall.count==2 && Set(hall.map(\.concourse)).count==1)
        #expect(Set(hall.map(\.tier)).count==2)
        let l=try #require(c.town.lines.first)
        let run=try #require(l.route)
        #expect(rail.validates(run))
        #expect(run.links.count==2)
        #expect(rail.tracks.values.allSatisfy{$0.cover>=5.7 && $0.grade<6.5})
        let initial=l.positions(rail,clock:14)
        let later=l.positions(rail,clock:24)
        #expect(initial.count==l.dispatches?.active)
        #expect(zip(initial,later).contains{distance($0.point,$1.point)>2})
        c.town.lines[0].express=true;c.town.prepareTransit()
        #expect(c.town.lines[0].dispatches?.stopIDs==[0,2])
        c.town.metro?.yards[run.yard]?.active=false;c.town.prepareTransit()
        #expect(c.town.lines[0].dispatches==nil)
    }
    @Test func viaductBoreAndClearance()throws {
        var land=Land.valley()
        land.bed=Array(repeating:4,count:Land.count);land.water=WaterColumns(repeating:.zero)
        let input=[RailAnchor(point:[-700,-400],tier:.subsurface),RailAnchor(point:[-36,-400],tier:.atGrade),
                   RailAnchor(point:[374,-400],tier:.viaduct)]
        let work=TrackEngineer(land:land,lines:Railway())
        let line=try work.design(input)
        #expect(line.length>1070 && line.maxSlope<6.5)
        var system=Railway()
        try system.construct(line)
        #expect(system.count>90)
        var city=City(land:land,plan:Plan())
        try city.town.openRail(line,color:0x245577,charge:true)
        let art=try Geometry(city,net:Network(city.plan,land:land))
        #expect(art.verts.count>1000)
        let bad=[RailAnchor(point:[-710,0],tier:.deepBore),RailAnchor(point:[-534,0],tier:.viaduct)]
        #expect(throws:(any Error).self){try work.design(bad)}
    }
    @Test func platformBoardingLedger()throws {
        let p=try CityGenerator.layout(blocks:13)
        var c=p.city
        #expect(c.town.lines.filter{$0.mode == .subway}.count==2)
        // This layout opens at 08:00, after the first commuter departures.
        // Check each ledger through the evening and the next morning peak.
        var boardedLines=Set<Int>()
        for _ in 0..<24 {
            _=try c.advanceClock(p.graph,network:p.network)
            let service=c.town.lines
            let b=service.flatMap{$0.readings ?? []}
            let now=c.traffic.statistics
            #expect(b.reduce(0){$0+$1.board}==now.transit+now.transfers)
            #expect(b.reduce(0){$0+$1.off}==now.transit+now.transfers)
            #expect(b.reduce(Int64.zero){$0+$1.receipts}==now.fare)
            for l in service {
                let events=(c.town.calls ?? []).filter{Int($0.line)==l.id}
                if l.mode == .subway && events.contains(where:{$0.boarded>0}) {boardedLines.insert(l.id)}
                #expect(events.allSatisfy{$0.valid && $0.aboard<=l.seatCount})
                let runs=Dictionary(grouping:events,by:{"\($0.start)-\($0.back)"})
                for calls in runs.values {
                    var onboard=0
                    for stop in calls.sorted(by:{$0.back>0 ? $0.stop>$1.stop:$0.stop<$1.stop}) {
                        onboard+=Int(stop.boarded-stop.alighted)
                        #expect(onboard==Int(stop.aboard))
                    }
                    #expect(onboard==0)
                }
            }
        }
        #expect(boardedLines==Set(c.town.lines.filter{$0.mode == .subway}.map(\.id)))
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(c,to:file)
        let saved=try WorldFile.read(file)
        #expect(saved.town.calls==c.town.calls)
        #expect(saved.town.metro==c.town.metro)
        #expect(saved.town.lines.map(\.dispatches)==c.town.lines.map(\.dispatches))
    }
}
