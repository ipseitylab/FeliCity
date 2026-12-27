import simd
import Foundation
import Testing
@testable import Felicity

struct EngineeredRouteTests {
    func mixed() ->EngineeredRoute {
        EngineeredRoute(stakes:[
            .init(point:[-690,8.32,-5]),.init(point:[-480,14,50],incoming:.reinforcedBank),
            .init(point:[-255,22,85],incoming:.manualDeck),.init(point:[-85,17,60],incoming:.manualDeck),
            .init(point:[109,7,25],incoming:.retainingFace),.init(point:[400,-4,65],incoming:.coveredBore),
            .init(point:[630,8.32,53],incoming:.coveredBore)
        ])
    }
    @Test func mixedAlignmentAndSlices()throws {
        let land=flatLab(8),route=mixed()
        var p=Plan()
        try p.make(.straight,[[-240,-300],[-240,270]],.preset(.street),land)
        let net=try Network(p,land:land)
        var next=p
        try route.apply(to:&next,net:net,land:land,style:.preset(.avenue),protecting:nil)
        let r=try #require(next.roads.last)
        #expect(route.stakes.allSatisfy{r.path.contains($0.point)})
        #expect(r.hasTunnel && r.works?.contains{$0.form == .bridge}==true)
        #expect(r.banks?.contains(.wall)==true && r.banks?.contains(.mesh)==true)
        #expect(Survey(r.path).grade<=11.05)
        let preview=try Preview(city:City(land:land,plan:p),next:next,base:net,erase:false,engineering:route)
        #expect(preview.obstacle==nil)
        #expect(preview.survey.clearance>=4.8 && preview.net.crossings.count==1)
        #expect(preview.world.wallLength>90)
        let before=next
        try next.edit([RoadRange(2,45,180)],mode:.replace,style:.preset(.street),land:land,net:preview.net,town:Town())
        #expect(next.roads.contains{$0.id>2 && $0.banks?.contains(.mesh)==true})
        try next.validate()
        #expect(try JSONDecoder().decode(Plan.self,from:JSONEncoder().encode(before))==before)
    }
    @Test func profileRejectsUnbuildable()throws {
        let land=flatLab(5)
        let a=SurveyStake(point:[-10,5,0])
        for b:SurveyStake in [.init(point:[28,31,0]),.init(point:[300,-6,0],incoming:.manualDeck),
                              .init(point:[140,5,0],incoming:.coveredBore)] {
            let route=EngineeredRoute(stakes:[a,b])
            #expect(throws:(any Error).self){try route.build(Plan(),land:land,style:Section(),id:1)}
        }
    }
    @Test func manualRampOnExistingLevels()throws {
        let (land,p,n)=try CrossInterchangeTests().crossing(.crossStraight)
        let low=p.roads[0],high=p.roads[1]
        let u=Chainage(low.path),v=Chainage(high.path)
        let m=u.length/2-370,n2=v.length/2+362
        let a=u.point(m),b=v.point(n2)
        let control=xyz(0.302*(a.plane+b.plane),(a.y+b.y)*0.5)
        let route=EngineeredRoute(stakes:[.init(point:a,host:low.id),.init(point:control),.init(point:b,host:high.id)])
        var next=p
        try route.apply(to:&next,net:n,land:land,style:.preset(.slip),protecting:nil)
        let ramp=try #require(next.roads.last)
        #expect(ramp.connector != nil && ramp.manual==route)
        let graph=try Network(next,land:land)
        #expect(graph.junctions.filter{$0.rampTies != nil}.count==2)
        let lanes=StreetGraph(next,graph)
        #expect(lanes.lanes.byRoad[ramp.id]?.isEmpty==false)
        var s=low.section
        s.lanes=8
        try next.edit([RoadRange(low.id,0,u.length)],mode:.replace,style:s,land:land,net:graph,town:Town())
        #expect(next.roads.contains{$0.id==ramp.id && $0.manual==route})
        _=try Network(next,land:land)
    }
}
