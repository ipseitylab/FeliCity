import Foundation
import Testing
import simd
@testable import Felicity

struct BoardingTests {
    func fixture() throws ->(City,Network,Line) {
        let land=Land(bed:Array(repeating:2,count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var p=Plan()
        var street=BoulevardKit.cadTransit.section
        street.trees=false
        try p.make(.straight,[[-406,0],[410,0]],street,land)
        let network=try Network(p,land:land)
        var line=Line(id:36,mode:.bus,stops:[[-296,1],[-88,-4],[287,1]])
        try line.attachPosts(on:p,network:network)
        var c=City(land:land,plan:p,town:Town(sandbox:true))
        c.town.lines=[line];c.town.lineID=37
        return (c,network,line)
    }
    @Test func bothCurbsHaveOneSharedPost()throws {
        var (city,n,l)=try fixture()
        var signs=RoadsidePlan()
        signs.refreshBus([l],city.plan,n)
        #expect(signs.stops.count==6)
        let g=StreetGraph(city.plan,n)
        for direction in [1,-1] {
            let trip=try #require(l.journey(g,city.town,city.land,reverse:direction<0))
            let stops=signs.stops.filter{$0.side==direction}
            #expect(stops.allSatisfy{$0.origin.z*Float(direction)>10})
            #expect(trip.guide?.segments.allSatisfy{g.lanes.lanes[$0.exit].role == .bus}==true)
            #expect(trip.points.allSatisfy{Float(direction)*$0.z>8})
            for post in stops {
                #expect(trip.points.contains{distance_squared($0.plane,post.origin.plane)<35})
            }
        }
        var other=l
        other.id=37;other.paint=0x97172a
        city.town.lines.append(other)
        signs.refreshBus(city.town.lines,city.plan,n)
        #expect(signs.stops.count==6 && signs.stops.allSatisfy{$0.services.map(\.line)==[36,37]})
        other.fleet=LineFleet(skipped:[1])
        signs.refreshBus([l,other],city.plan,n)
        #expect(signs.stops.filter{$0.services.count==1}.count==2)
        signs.refreshBus([other],city.plan,n)
        #expect(signs.stops.count==4)
        other.enabled=false
        signs.refreshBus([other],city.plan,n)
        #expect(signs.stops.isEmpty)
        l.stops[1]=[-54,2]
        try l.attachPosts(on:city.plan,network:n)
        signs.refreshBus([l],city.plan,n)
        #expect(signs.stops.contains{abs($0.origin.x+54)<0.02})
        #expect(!signs.stops.contains{abs($0.origin.x+88)<0.02})
    }
    @Test func validAlignmentRequired()throws {
        var (city,n,l)=try fixture()
        let c=try #require(l.callsAt)
        #expect(l.valid)
        l.callsAt=[c[0]]
        #expect(!l.valid)
        city.plan.roads[0].section = .preset(.freeway)
        n=try Network(city.plan,land:city.land)
        #expect(throws:(any Error).self){try l.attachPosts(on:city.plan,network:n)}
    }
}
