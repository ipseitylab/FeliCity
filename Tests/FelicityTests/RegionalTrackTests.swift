import Testing
import Foundation
import simd
@testable import Felicity

@Suite(.serialized)
struct RegionalTrackTests {
    private var marks:[RailAnchor] {
        [-640,0,650].map{RailAnchor(point:[Float($0),35],tier:.viaduct,design:.highSpeedHall)}
    }
    private func build(_ ends:RegionalEnd,stock:TransitBody = .fast350)throws->Town {
        let tool=TrackEngineer(land:flatLab(),lines:Railway(),maxSpeed:stock.ratedSpeed,trunk:stock)
        let work=try tool.regionalDesign(marks,ends:ends)
        var t=Town(sandbox:true)
        try t.openRail(work,color:0x3665aa,charge:false)
        t.prepareTransit()
        try t.validateTransit()
        return t
    }
    @Test(arguments:RegionalEnd.allCases)
    func realTrackToMapEdge(_ option:RegionalEnd)throws {
        let t=try build(option)
        let system=t.rapid
        let exits=system.stations.values.filter{$0.border != nil}
        #expect(exits.count==option.ends.count && (t.gateways ?? []).count==exits.count)
        #expect(system.tracks.count==2+exits.count)
        #expect(system.tracks.values.allSatisfy{$0.valid && $0.grade<3.5})
        #expect(exits.allSatisfy{!$0.servesHouse && $0.access.isEmpty && RegionalApproach.toEdge($0.center.plane)})
        #expect((t.gateways ?? []).allSatisfy{$0.valid && $0.railGate != nil && $0.mode == .passengerRail})
        var line=t.lines[0]
        #expect(line.dispatches?.stopIDs.count==3+exits.count)
        line.express=true
        #expect(line.calls(system).count==2+exits.count)
        if option == .exitBoth {
            #expect(line.stops.first?.x == -RegionalApproach.edge)
            #expect(line.stops.last?.x==RegionalApproach.edge)
            let progress=line.positions(system,clock:510)
            #expect(!progress.isEmpty && progress.allSatisfy{$0.point.x.isFinite})
        }
    }
    @Test(arguments:[Float(1504),Float(910)]) func clearsAnExistingElevatedRoadAndReusesApproach(_ x:Float)throws{
        var p=Plan()
        let land=flatLab(6)
        var road=Section.preset(.avenue)
        road.stacking = .independent;road.elevation=10;road.profile = .bridge
        try p.make(.straight,[[x,-710],[x,760]],road,land)
        let net=try Network(p,land:land)
        let tool=TrackEngineer(land:land,lines:Railway(),network:net,maxSpeed:300,trunk:.fast300)
        var points=marks;points[2].point.x=390
        let plan=try tool.regionalDesign(points,ends:.exitEnd)
        let span=try #require(plan.tracks.last)
        let cross=try #require(span.path.min(by:{abs($0.x-x)<abs($1.x-x)}))
        let lower=try #require(net.nearest(cross.plane,limit:26))
        #expect(abs(cross.y-lower.point.y)>=7.9 && span.grade<3.5)
        var t=Town(sandbox:true)
        try t.openRail(plan,color:0x776655,charge:false)
        var shared=tool;shared.lines=t.rapid;shared.depot=plan.route.yard
        let reuse=plan.stations.filter{$0.border==nil}.map{RailAnchor(point:$0.center.plane,tier:$0.tier,design:$0.design,station:$0.id)}
        let other=try shared.regionalDesign(reuse,ends:.exitEnd)
        #expect(other.stations.isEmpty && other.tracks.isEmpty)
        try t.openRail(other,color:0x114488,charge:false)
        #expect(t.gateways?.count==1)
    }
    @Test func commuterPeaksBoardAgainstActualSeatsAndQuotas()throws {
        var t=try build(.exitBoth,stock:.commuter)
        t.population=83000;t.employed=42000
        t.lines[0].fleet?.seats=2
        t.lines[0].vehicles=12
        t.prepareTransit()
        let peak=try #require(t.lines[0].dispatches)
        var m=Meeting()
        try t.boardRegional(&m)
        t.calls=m.calls
        try t.validateBoardings()
        let result=try #require(t.lines[0].interchange)
        let board=m.stops[1]?.reduce(0){$0+$1.board}
        #expect(result.waiting>0 && result.arrivals+result.departures>0)
        #expect(board==result.arrivals+result.departures)
        #expect(t.roadIncome==result.revenue && result.revenue==Int64((board ?? 0)*t.lines[0].fare))
        #expect(m.calls.allSatisfy{$0.aboard<=2})
        t.hour=12;t.prepareTransit()
        #expect((t.lines[0].dispatches?.interval ?? 0)>peak.interval)
        t.gateways?[0].inbound=false;t.gateways?[1].enabled=false
        m=Meeting();try t.boardRegional(&m)
        #expect(t.lines[0].interchange?.arrivals==0 && t.gateways?[1].lastOut==0)
        t.lines[0].enabled=false;t.prepareTransit()
        m=Meeting();try t.boardRegional(&m)
        #expect(m.calls.isEmpty && t.gateways?.first?.lastOut==0)
    }
    @Test func snapshotAndSerialisationRecoverOnlyRailExits()throws{
        var c=City(land:flatLab(),plan:Plan(),town:Town(sandbox:true))
        let old=TransitSnapshot(c.town)
        c.town=try build(.exitBoth)
        let new=TransitSnapshot(c.town)
        let page=try JSONEncoder().encode(c.town)
        var loaded=try JSONDecoder().decode(Town.self,from:page)
        try loaded.validateTransit()
        old.apply(&c)
        #expect(c.town.metro==nil && c.town.gateways==nil)
        new.apply(&c)
        #expect(c.town.gateways==loaded.gateways && c.town.metro==loaded.metro)
    }
}

