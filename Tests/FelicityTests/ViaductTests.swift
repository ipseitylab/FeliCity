import Foundation
import simd
import Testing
@testable import Felicity

struct ViaductTests {
    func fixture(length:Float=1100,reversed:Bool=false,under:Bool=false,custom:Bool=false)throws->(Land,Plan,Network) {
        let land=Land(bed:Array(repeating:6,count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var p=Plan(),s=Section.preset(.freeway),lower=Section.preset(.avenue)
        s.elevation=11
        if custom {
            lower.parts=[Strip(.sidewalk),Strip(.nonMotor,direction:-1),Strip(.green),Strip(.drive,direction:-1),Strip(.drive,direction:-1),
                         Strip(.green),Strip(.drive),Strip(.drive),Strip(.green),Strip(.nonMotor),Strip(.sidewalk)]
        }
        let a=V2(-length/2,0),b = -a
        func place(_ deck:Bool)throws {
            let net=try Network(p,land:land)
            try p.make(.straight,deck && reversed ? [b,a]:[a,b],deck ? s:lower,land,existing:net)
        }
        try place(under);try place(!under)
        return (land,p,try Network(p,land:land))
    }
    @Test func twoLevelsBothDirections()throws {
        for reversed in [false,true] {
            for under in [false,true] {
                let (_,p,n)=try fixture(reversed:reversed,under:under,custom:reversed)
                let low=under ? 2:1,high=under ? 1:2
                let bottom=try #require(p.roads.first{$0.id==low})
                #expect(bottom.section.layout.filter{$0.strip.kind == .pierReserve}.count==1)
                #expect(bottom.reservation?.decks==[high])
                #expect(bottom.path.allSatisfy{abs($0.y-6.32)<0.002})
                let links=p.roads.compactMap(\.connector)
                try #require(links.count==4)
                #expect(n.junctions.count==4)
                #expect(n.junctions.allSatisfy{$0.rampTies?.count==2 && !$0.paved && $0.program([:])==nil})
                let g=StreetGraph(p,n)
                for road in p.roads where road.connector != nil {
                    let link=road.connector!,stats=Survey(road.path)
                    #expect(stats.grade<8.2)
                    #expect(stats.radius>60)
                    let k=try #require(g.lanes.byRoad[road.id]?.first)
                    let lane=try #require(g.lanes.runs[k].lanes.first)
                    let from=g.lanes.turns.filter{$0.dst==lane}
                    let to=g.lanes.turns.filter{$0.src==lane}
                    try #require(from.count==1 && to.count==1)
                    let a=g.lanes.lanes[from[0].src],b=g.lanes.lanes[to[0].dst]
                    #expect(a.road==link.start && b.road==link.end)
                    #expect(a.sign==(link.climbing ? link.sign:link.upperSign))
                    #expect(b.sign==(link.climbing ? link.upperSign:link.sign))
                    let start=g.first[a.road]!+(a.sign>0 ? 6:g.size[a.road]!-7)
                    let finish=g.first[b.road]!+(b.sign>0 ? g.size[b.road]!-7:6)
                    let trip=try #require(g.drive(start,finish,profile:TravelProfile()))
                    #expect(trip.segments.contains(road.id))
                    #expect(zip(trip.points,trip.points.dropFirst()).allSatisfy{distance($0,$1)<5})
                }
                let i=g.first[low]!
                let walk=try #require(g.footpath(i+2,i+g.size[low]!-3,startSide:1,endSide:1))
                #expect(walk.points.allSatisfy{$0.z>5 && $0.y<7})
                #expect(walk.points.map(\.z).max()!>bottom.section.half+4)
                if reversed {
                    let ride=try #require(g.drive(i+4,i+g.size[low]!-5,profile:TravelProfile(user:.electricCycle)))
                    #expect(ride.points.allSatisfy{$0.z>7})
                    #expect(ride.points.map(\.z).max()!>bottom.section.half)
                }
            }
        }
    }
    @Test func changeEndsSaveAndRemove()throws {
        var (land,p,n)=try fixture()
        let slip=try #require(p.roads.first{$0.connector != nil})
        let r=slip.connector!
        try p.moveRamp(slip.id,low:r.lowAt+18,high:r.highAt+41,land:land,net:n)
        let moved=try #require(p.roads.first{$0.id==slip.id})
        #expect(moved.connector?.adjusted==true)
        #expect(abs(moved.path.first!.x-slip.path.first!.x-18)<0.004)
        #expect(abs(moved.path.last!.x-slip.path.last!.x-41)<0.004)
        n=try Network(p,land:land)
        #expect(n.junctions.count==6)
        #expect(throws:(any Error).self) {try p.moveRamp(slip.id,low:0,high:120,land:land,net:n)}
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(City(land:land,plan:p),to:url)
        #expect(try WorldFile.read(url).plan==p)
        var upgrade=Section.preset(.street)
        upgrade.lanes=4
        try p.make(.replace,[[0,0]],upgrade,land,existing:n)
        #expect(p.roads.first{$0.id==slip.id}?.connector?.adjusted==true)
        n=try Network(p,land:land)
        try p.make(.erase,[[0,0]],p.roads.first{$0.id==r.upper}!.section,land,existing:n)
        #expect(p.roads.count==1)
        #expect(p.roads[0].section==upgrade)
        #expect(p.roads[0].reservation==nil)
    }
    @Test func shortDeckDoesNotMakeUnsafeSlips()throws {
        let (_,p,_)=try fixture(length:160)
        #expect(p.roads.count==2 && p.roads[0].reservation != nil)
        let (_,medium,_)=try fixture(length:435)
        #expect(medium.roads.compactMap(\.connector).count==2)
    }
}
extension ViaductTests {
    @Test func columnsGoThroughReserveAndMissTurningSlot()throws {
        var (land,p,n)=try fixture(custom:true)
        let street=p.roads[0]
        let piers=n.piers.filter{$0.road==2}
        #expect(piers.count>=29)
        #expect(piers.allSatisfy{$0.protected==1 && abs($0.top.z)<0.2})
        let center=try #require(piers.min{abs($0.top.x)<abs($1.top.x)})
        let m=Chainage(street.path).closest(center.top.plane)
        let slot=MedianOpening(id:1,station:m,width:20)
        try street.validateOpening(slot,n)
        p.roads[0].openings=[slot]
        n=try Network(p,land:land)
        #expect(n.piers.filter{$0.road==2}.allSatisfy{abs($0.top.x-center.top.x)>12})
        let scene=try Geometry(City(land:land,plan:p),net:n)
        #expect(!scene.clipped && !scene.verts.isEmpty)
    }
    @Test func rejectAParallelSurfaceAndGradeCrossing()throws {
        let land=Land(bed:Array(repeating:3,count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var p=Plan(),s=Section.preset(.freeway)
        let x:[V2]=[[-430,0],[430,0]]
        try p.make(.straight,x,Section(),land)
        let n=try Network(p,land:land)
        #expect(throws:(any Error).self){try p.make(.straight,x,s,land,existing:n)}
        s.elevation=11
        try p.make(.straight,[[0,-500],[0,500]],s,land,existing:n)
        #expect(p.roads.count==2 && p.roads[0].reservation==nil)
        let next=try Network(p,land:land)
        s.stacking = .viaduct
        try p.elevate(1,style:s,land:land,net:next)
        #expect(p.roads.count==3 && p.roads[0].reservation != nil)
    }
}
extension ViaductTests {
    @Test func detourPreservesStopLineWithoutCrossingDivider(){
        let s=V3(9.2,3.6,0),entry=V3(0,3.6,0)
        #expect(Move.matchesSplice([6.82,3.6,0],entry,s,2.24))
        #expect(!Move.matchesSplice([6.82,3.6,3.2],entry,s,9))
        #expect(!Move.matchesSplice([11.8,3.6,0],entry,s,3.14))
        #expect(!Move.matchesSplice([6.82,12.6,0],entry,s,2.24))
    }
}
