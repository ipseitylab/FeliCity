import Foundation
import simd
import Testing
@testable import Felicity

struct DrawbarTests {
    @Test(arguments:[VehicleModel.tractorTrailer,.link16])
    func axleNoSlip(_ model:VehicleModel)throws{
        let v=try #require(RoadCoupling(model))
        var hist=JointHistory(prior:0,yaw:0)
        func spot(_ a:Float)->ChassisPose{
            let center=V3(32*sin(a),0,32*(1-cos(a)))
            return ChassisPose(center:center,axis:[cos(a),sin(a)])
        }
        var last=spot(0),peak:Float=0,error:Float=0
        for i in 1...130 {
            let next=spot(Float(i)*0.017)
            let rear=v.rear(last.axis,hist.yaw)
            let a=last.station(v.pivot)-rear*v.length
            hist=v.advance(last,next,old:hist.yaw)
            let axis=v.rear(next.axis,hist.yaw)
            let b=next.station(v.pivot)-axis*v.length
            error=max(error,abs(cross2(b-a,unit(rear+axis))))
            peak=max(peak,abs(hist.yaw))
            last=next
        }
        #expect(peak>0.065 && peak<v.limit)
        #expect(error<0.00002)
        let still=v.advance(last,last,old:hist.yaw)
        #expect(abs(still.yaw-hist.yaw)<0.0001)
        let recovered=try PropertyListDecoder().decode(JointHistory.self,from:PropertyListEncoder().encode(hist))
        #expect(recovered==hist && recovered.valid)
        let reverse=v.advance(last,spot(129*0.017),old:hist.yaw)
        #expect(abs(reverse.yaw-hist.prior)<0.0001)
    }
    @Test func rearSwingOccupiesASecondStrip()throws{
        let tractor=try #require(RoadCoupling(.tractorTrailer))
        let front=ChassisPose(center:.zero,axis:[0,1])
        let hull=tractor.spine(front,yaw:0.58,inset:0.44),tip=hull.rear
        let lane:[V3]=[[tip.x,0,-12],[tip.x,0,6]]
        #expect(hull.crosses(lane,radius:2.4))
        #expect(!tractor.spine(front,yaw:0,inset:0.44).crosses(lane,radius:2.4))
        let at=try #require(hull.projection(on:front.axis,from:[tip.x,-12],radius:2.4))
        #expect(abs(at-(tip.y+12))<0.001)
        let model=CoachMesh(.tractorTrailer)
        #expect(model.vertices.contains{$0.normal.w==16})
        #expect(model.vertices.contains{$0.normal.w==17})
    }
    @Test func turningTrainSharesRenderAndSimulation()throws{
        let pts=(0...120).map{i->V3 in let a=Float(i)*0.03;return V3(34*cos(a),0,34*sin(a))}
        let path=Journey(points:pts,roads:[1],seconds:11)
        var c=City(land:flatLab(),plan:Plan())
        let g=StreetGraph(c.plan,try Network(c.plan))
        let inserted=c.traffic.add(path,origin:0,to:0,kind:2,rate:11,offset:0.2,model:.link16)
        try #require(inserted)
        for _ in 0..<26 {c.tickTraffic(0.1,g)}
        let m=try #require(c.traffic.running.first),joint=try #require(m.driver?.joint)
        let unit=try #require(RoadCoupling(m.model)),physical=unit.rig(m)
        let solid=StreetOccupancy([m]).members[0]
        let visible=m.renderedPose(1)
        #expect(distance(visible.position,solid.position)<0.00001 && visible.position==physical.center)
        #expect(m.bend(.link16,blend:0)==joint.prior && abs(m.bend(.link16)-joint.yaw)<0.0001)
        #expect(abs(joint.yaw)>0.04 && joint.valid)
        let axle=try #require(solid.bend)
        #expect(distance(axle.joint,physical.station(unit.pivot))<0.0001)
    }
}
