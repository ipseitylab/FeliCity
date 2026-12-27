import simd
import Testing
@testable import Felicity

struct RoadContactTests {
    private func contact(_ move:Move,_ frame:ContactFrame,_ blend:Float)->(height:Float,slope:Float) {
        let pose=move.renderedPose(blend)
        return move.roadContact(frame,position:pose.position,axis:pose.direction,blend:blend)
    }

    @Test(arguments:[VehicleModel.cirrus,.boxTruck,.city12,.tractorTrailer])
    func axlesAndChassisSharePresentationTime(_ model:VehicleModel)throws {
        let frame=try #require(ContactFrame.calibrated[model])
        let path:[V3]=[[0,1,0],[20,2.6,0],[24,2.6,0],[35,1.5,0],[60,1.5,0]]
        var m=Move(route:path,road:1,rate:24,kind:0,length:path.metres,destination:0,origin:0,
                   model:model,driver:DriverState(id:1))
        _=m.advance(0.35)
        // An initial or freshly rerouted pose has no previous step.
        #expect(abs(contact(m,frame,0).height-m.position.y)<0.0001)
        for i in 0..<18 {
            let before=contact(m,frame,1)
            let position=m.position, heading=m.heading
            m.driver?.previousPosition=position
            m.driver?.previousDir=heading
            _=m.advance(0.1)
            let after=contact(m,frame,0)
            #expect(abs(before.height-after.height)<0.0001)
            #expect(abs(before.slope-after.slope)<0.0001)
            if i==0 {
                for blend:Float in [0,0.25,0.5,0.75,1] {
                    let sample=contact(m,frame,blend)
                    #expect(abs(sample.height-m.renderedPose(blend).position.y)<0.0001)
                    #expect(abs(sample.slope-0.08)<0.0001)
                }
            }
        }
    }
}
