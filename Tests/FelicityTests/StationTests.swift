import Foundation
import simd
import Testing
@testable import Felicity

@Suite(.serialized) struct StationTests {
    @Test func threePairsAndExpress()throws {
        var c=try StationInspection.junction()
        let rail=c.town.rapid
        try c.town.validateTransit()
        let hall=try #require(rail.stations[2])
        let decks=rail.platforms(in:hall)
        #expect(decks.count==3)
        #expect(Set(decks.map(\.concourse)).count==1)
        #expect(decks.filter(\.servesHouse).count==1)
        let levels=decks.map(\.center.y)
        #expect(levels[0]-levels[1]==12)
        #expect(abs(levels[1]-levels[2]-12)<0.001)
        for i in 0...2{
            let l=c.town.lines[i]
            #expect(l.route?.stops[1]==decks[i].id)
            #expect(rail.commissioned(decks[i].id))
            #expect(rail.connection(at:hall.home,level:.subsurface,hsr:false,pair:i)?.id==decks[i].id)
            var directions=Set<Int>()
            for t in stride(from:0,through:600,by:10){directions.formUnion(l.positions(rail,clock:Double(t)).map(\.direction))}
            #expect(directions==[-1,1])
        }
        let l=try #require(c.town.lines.last)
        #expect(l.mode == .train && l.body == .fast300 && l.consist==8)
        #expect(l.route?.links.allSatisfy{rail.tracks[abs($0)]?.designSpeed==300}==true)
        #expect(l.legSpeed(0..<1,rail:rail)>82)
        #expect(l.dispatches != nil)
        let g=try BuiltWorld(c).streets
        let service=MobilityIndex.services(c.town,g)
        let all=service.filter{$0.concourse==hall.concourse}
        #expect(all.count==4 && Set(all.map(\.line)).count==4)
        let links=all.filter{$0.line != l.id}
        #expect(links.count==3 && Set(links.map(\.access)).count==3)
        c.town.metro?.stations[decks[1].id]?.closed=true
        c.town.prepareTransit(graph:g)
        #expect(c.town.lines[1].dispatches?.stopIDs==[0,2])
        #expect(c.town.lines[0].dispatches?.stopIDs==[0,1,2])
        #expect(c.town.lines[2].dispatches?.stopIDs==[0,1,2])
        var corrupted=rail
        corrupted.stations.removeValue(forKey:decks[2].id)
        #expect(throws:(any Error).self){try corrupted.validate()}
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(c,to:file)
        let opened=try WorldFile.read(file)
        #expect(opened.town.metro==c.town.metro)
        #expect(opened.plan==c.plan)
        #expect(opened.town.lines.last?.body == .fast300)
    }
    @Test func dedicatedCorridorAndTapers()throws {
        var land=Land.valley()
        land.bed=Array(repeating:3,count:Land.count);land.water=WaterColumns(repeating:.zero)
        let engineer=TrackEngineer(land:land,lines:Railway(),maxSpeed:250)
        let marks=[-660,0,660].map{RailAnchor(point:[Float($0),0],tier:.atGrade,design:.highSpeedHall)}
        let plan=try engineer.design(marks)
        #expect(plan.express == .fast250 && plan.tracks.allSatisfy{$0.designSpeed==250})
        var bad=marks
        bad[1].point.x=390
        #expect(throws:(any Error).self){try engineer.design(bad)}
        bad[1].point.x=0;bad[1].tier = .subsurface
        #expect(throws:(any Error).self){try engineer.design(bad)}
        let pair=[RailAnchor(point:[-400,0],tier:.viaduct,design:.sidePlatforms),RailAnchor(point:[80,0],tier:.viaduct,design:.island)]
        let mixed=try TrackEngineer(land:land,lines:Railway()).design(pair)
        let track=try #require(mixed.tracks.first)
        let start=mixed.stations[0],end=mixed.stations[1]
        #expect(track.spacing(at:57,from:start,to:end)==start.trackSide)
        #expect(track.spacing(at:track.distance-57,from:start,to:end)==end.trackSide)
        #expect(abs(track.spacing(at:240,from:start,to:end)-3.85)<0.001)
    }
}
extension StationTests {
    @Test func sharedMainLineDesignAndSuburbanSpeed()throws {
        let land=flatLab()
        let marks=[-674,0,660].map{RailAnchor(point:[Float($0),31],tier:.atGrade,design:.highSpeedHall)}
        for body in [TransitBody.standard120,.commuter,.fast250,.fast300,.fast350] {
            let engineer=TrackEngineer(land:land,lines:Railway(),maxSpeed:body.ratedSpeed,trunk:body)
            let plan=try engineer.design(marks)
            #expect(plan.express==body)
            #expect(plan.tracks.allSatisfy{$0.designSpeed==body.ratedSpeed && $0.valid})
            var town=Town(sandbox:true)
            try town.openRail(plan,color:0x36acdf,charge:false)
            town.prepareTransit()
            let line=try #require(town.lines.first)
            #expect(line.mode == .train && line.body==body)
            #expect(line.calls(town.rapid).count==3)
            let first=plan.tracks[0]
            let motion=first.motion(maximum:body.speed,acceleration:body.acceleration)
            #expect(motion.speed<body.speed && motion.seconds>20)
            try town.validateTransit()
        }
    }
}
