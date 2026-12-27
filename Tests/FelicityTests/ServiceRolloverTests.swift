import Testing
import simd
import Foundation
import CivicCore
@testable import Felicity

@Suite(.serialized)
struct ServiceRolloverTests {
    private func network()throws->(City,StreetGraph) {
        var p=Plan()
        let land=flatLab(5)
        try p.make(.straight,[[-945,-50],[956,-50]],.preset(.avenue),land)
        let net=try Network(p,land:land)
        let tool=TrackEngineer(land:land,lines:Railway(),network:net,maxSpeed:160,trunk:.commuter)
        let anchors=[-670,0,660].map{RailAnchor(point:[Float($0),45],tier:.viaduct,design:.highSpeedHall)}
        let work=try tool.regionalDesign(anchors,ends:.exitBoth)
        var c=City(land:land,plan:p,town:Town(sandbox:true))
        try c.town.openRail(work,color:0x214893,fleet:10,charge:false)
        c.town.lines[0].fleet?.seats=4
        c.town.lines[0].fleet?.offset=238
        c.town.population=80_000;c.town.employed=38_000
        return (c,StreetGraph(p,net))
    }
    @Test func throughPeakOffPeakAndLastService()throws {
        var (c,g)=try network()
        c.town.lines[0].fleet?.first=6
        c.town.lines[0].fleet?.last=11
        var peak=0,carry=[StationCall]()
        var expected:Int64=0
        for h in 8...12 {
            c.town.hour=h
            try c.allocateMobility(g)
            try c.town.validateBoardings()
            let now=Int64(h)*3600
            let l=c.town.lines[0]
            let stats=try #require(l.interchange)
            let calls=c.town.calls ?? []
            #expect(calls.allSatisfy{$0.aboard<=4})
            for old in carry {
                #expect(calls.contains{$0.start==old.start && $0.stop==old.stop && $0.back==old.back && $0.aboard>=old.aboard})
            }
            expected+=stats.revenue
            #expect(expected==c.town.roadIncome)
            if h<=10 {
                let schedule=try #require(l.dispatches)
                if h==9 {peak=schedule.interval}
                if h==10 {#expect(schedule.interval>peak)}
                #expect(stats.arrivals>0 && stats.departures>0 && stats.waiting>0)
                let count=calls.filter{$0.start>=now}.reduce(0){$0+Int($1.boarded)}
                #expect(count==stats.arrivals+stats.departures)
                #expect(schedule.peak==4)
                carry=calls.filter{$0.start+Int64(schedule.journey)>now+3600 && $0.aboard>0}
                #expect(!carry.isEmpty)
            }else{
                #expect(stats.arrivals+stats.departures==0 && stats.revenue==0)
                #expect(calls.allSatisfy{$0.start<11*3600})
                if h==11 {
                    #expect(l.dispatches?.finishing==true && !calls.isEmpty)
                    let service=MobilityIndex.services(c.town,g)
                    #expect(service.allSatisfy{$0.phase<0 && $0.back<0})
                }else{#expect(calls.isEmpty && l.dispatches==nil)}
                carry=[]
            }
        }
    }

    @Test func capacityIsForTheNextSegmentAfterAlighting()throws {
        var l=Line(id:3,mode:.bus,stops:[[0,0],[360,0],[870,0],[1400,0]])
        l.fleet=LineFleet(skipped:[1],seats:11,offset:0)
        l.dispatches=l.timetable(Railway(),8)
        let d=try #require(l.dispatches)
        let start=Int64(28800/Int64(d.interval)*Int64(d.interval)+Int64(d.interval))
        let c=StationCall(FelCall(start:start,line:3,back:0,stop:1,boarded:4,alighted:7,aboard:8,
                                   changing:0,waited:90,earned:400,spare:0))
        let board=l.board(stop:2,hour:8,calendar:CityCalendar(),calls:[c],limit:6)
        let entry=try #require(board.first{$0.id.start==start && $0.id.back==0})
        #expect(entry.destination==3 && entry.left==3 && entry.boarded==4 && entry.alighted==7)
        #expect(board.contains{$0.id.back==1 && $0.destination==0})
        #expect(l.board(stop:1,hour:8,calendar:CityCalendar(),calls:[c]).isEmpty)
        #expect(zip(board,board.dropFirst()).allSatisfy{$0.departure<=$1.departure})
    }
}

