import Testing
import simd
@testable import Felicity

struct GateBackdropTests {
    @Test func onlyBoundaryReservationsExtendBeyondTheSurvey()throws {
        var city=try City.start(sample:false)
        let edge=RegionalApproach.edge,limit=WorldScale.half
        let paint=0xc75d23
        var avenue=Section.preset(.avenue)
        avenue.customize()
        avenue.parts?[1].paint=paint
        func add(_ a:V2,_ b:V2,_ s:Section) {
            let path=Alignment.grade(RegionalApproach.survey([a,b]),s,city.land)
            city.plan.add(path,s)
        }
        add(V2(edge,0),V2(edge-180,0),avenue)
        city.plan.roads[0].protectBorder()
        add(V2(-edge+180,0),V2(-edge,0),.preset(.freeway))
        city.plan.roads[1].protectBorder(head:false)
        add(V2(0,edge-180),V2(0,edge),.preset(.street))
        add(V2(0,-edge+380),V2(0,-edge+200),.preset(.street))
        city.plan.roads[3].protectBorder(head:false)

        let net=try Network(city.plan,land:city.land)
        let g=try Geometry(city,net:net)
        let east=g.verts.filter{$0.x>limit+100}
        #expect(east.contains{PavementFinish.swatch($0.w)==paint && $0.z>0})
        #expect(east.contains{$0.x>limit+1800})
        #expect(g.verts.contains{$0.x < -limit-1800 && PavementFinish.swatch($0.w)==0x474e53})
        let dashes=g.verts.filter{$0.x < -limit-200 && abs($0.z)<10 && $0.w==0xeae9e2}
        #expect(!dashes.isEmpty && dashes.allSatisfy{$0.x > -limit-330})
        #expect(!g.verts.contains{abs($0.z)>limit+100})
        for piece in g.cache.roads.values {
            #expect(!g.verts[piece.first.vertex..<piece.last.vertex].contains{abs($0.x)>limit+100})
        }
        let preview=try Geometry(city,net:net,preview:[1])
        #expect(!preview.verts.contains{abs($0.x)>limit+100})
        #expect(city.plan.nearest(V2(limit+100,0))==nil)
    }
}
