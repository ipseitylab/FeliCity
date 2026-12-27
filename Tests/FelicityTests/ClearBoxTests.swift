import Foundation
import simd
import Testing
@testable import Felicity

struct ClearBoxTests {
    @Test(arguments:[false,true]) func noProjectedLanePaint(_ skew:Bool)throws {
        let land=flatLab()
        var plan=Plan(),s=Section()
        s.lanes=8
        try plan.make(.straight,[[-190,0],[190,0]],s,land)
        let b=V2(skew ? 64:0,170)
        try plan.make(.straight,[-b,b],s,land)
        let city=City(land:land,plan:plan),net=try Network(plan,land:land)
        var mesh=try Geometry(city,net:net)
        let n=try #require(net.junctions.first)
        #expect(n.links.count>10 && n.program([:]) != nil)
        mesh.verts.removeAll(keepingCapacity:true)
        mesh.intersection(n)
        let interior=mesh.verts.filter{distance(V2($0.x,$0.z),n.center.plane)<6}
        #expect(!interior.isEmpty)
        #expect(interior.allSatisfy{Int($0.w)==0x474e53})
        #expect(mesh.verts.contains{Int($0.w)==0xdedfd5})
    }
    @Test func railsRetainGaugeAcrossStopBar()throws {
        let land=flatLab()
        var plan=Plan(),s=Section()
        s.parts=[Strip(.drive,direction:-1), Strip(.railTrack,direction:-1), Strip(.railTrack), Strip(.drive)]
        try plan.make(.straight,[[-170,0],[170,0]],s,land)
        try plan.make(.straight,[[0,-170],[0,170]],Section(),land)
        let net=try Network(plan,land:land),n=try #require(net.junctions.first)
        var mesh=try Geometry(City(land:land,plan:plan),net:net)
        mesh.verts.removeAll(keepingCapacity:true)
        mesh.embeddedRails(n)
        #expect(!mesh.verts.isEmpty && mesh.verts.allSatisfy{Int($0.w)==0xabacab})
        let rails=Set(mesh.verts.filter{abs($0.x)<2.5}.map{Int(($0.z*10).rounded())})
        #expect(rails.count==8)
    }
}
