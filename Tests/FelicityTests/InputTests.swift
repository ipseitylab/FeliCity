import Testing
import Foundation
import simd
@testable import Felicity

@Test func navigationDistanceAndStopAreFrameRateIndependent() {
    let cam=Camera(yaw:0,range:450)
    func motion(_ fps:Int,_ keys:Set<UInt16>)->(V3,Float) {
        var input=CameraInput(),p=V3.zero
        for _ in 0..<fps {p+=input.offset(keys,camera:cam,seconds:1/Float(fps))}
        let held=p
        for _ in 0..<fps {p+=input.offset([],camera:cam,seconds:1/Float(fps))}
        #expect(!input.moving)
        return (p,distance(p,held))
    }
    let (normal,lag)=motion(60,[13])
    let (fast,_)=motion(120,[13])
    let (diagonal,_)=motion(90,[13,2])
    #expect(normal.z<0 && abs(normal.x)<0.001)
    #expect(abs(length(normal)-length(diagonal))<0.002)
    #expect(distance(normal,fast)<0.002)
    #expect(lag==0)
    #expect(motion(60,[0,2,13,1]).0 == V3.zero)
}
@Test func cameraControllerStopsOnFocusLossAndBoundsSingleFrameDistance() {
    var input=CameraInput()
    let cam=Camera(range:250)
    _=input.offset([0],camera:cam,seconds:0.021)
    let jump=input.offset([0],camera:cam,seconds:1.8)
    #expect(length(jump)<7)
    input.stop()
    #expect(input.offset([],camera:cam,seconds:1/60) == .zero)
}

@Test func reprojectionUsesVisibleScaleAndCameraCuts() {
    let aspect:Float=16.0/9.0
    let street=Camera(range:10)
    var changed=street
    changed.zoom(-0.035)
    #expect(changed.canReproject(from:street,aspect:aspect))
    changed.range=22
    #expect(!changed.canReproject(from:street,aspect:aspect))
    changed=street
    changed.focus+=street.right*12
    #expect(!changed.canReproject(from:street,aspect:aspect))
    changed=street
    changed.mode = .walk
    #expect(!changed.canReproject(from:street,aspect:aspect))
    changed=street
    changed.fov=85
    #expect(!changed.canReproject(from:street,aspect:aspect))
    let aerial=Camera(range:4000)
    changed=aerial
    changed.focus+=aerial.right*100
    #expect(changed.canReproject(from:aerial,aspect:aspect))
    changed.yaw+=1
    #expect(!changed.canReproject(from:aerial,aspect:aspect))
}
