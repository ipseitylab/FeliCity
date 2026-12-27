import Testing
import simd
@testable import Felicity

struct CameraStabilityTests {
    @Test func presentedFramesRetireSkippedPicturesAndMissingCallbacksRecover() {
        var progress=PresentationProgress()
        #expect(progress.canSubmit(after:30,at:5))
        progress.presented(31,at:5)
        #expect(progress.canSubmit(after:33,at:5.01))
        #expect(!progress.canSubmit(after:34,at:5.01))
        progress.presented(33,at:5.02)
        progress.presented(32,at:5.03)
        #expect(progress.canSubmit(after:35,at:5.04))
        #expect(!progress.canSubmit(after:36,at:5.04))
        #expect(progress.canSubmit(after:36,at:5.08))
    }

    @Test func preciseGesturesConsumeTheCurrentSampleBatchOnce() {
        for fps in [30,60,120] {
            var queue=CameraGestures()
            let count=120/fps
            for i in 0..<fps {
                let direction:Float=i<fps/2 ? 1:-1
                for _ in 0..<count {
                    queue.addZoom(0.032*direction,discrete:false,precise:true)
                    queue.addLook([6.4*direction,0],precise:true)
                }
                let step=queue.take(seconds:1/Float(fps))
                #expect(abs(step.zoom-Float(count)*direction*0.032)<0.00001)
                #expect(abs(step.look.x-Float(count)*direction*6.4)<0.001)
                #expect(!queue.pending)
            }
            queue.addZoom(-1,discrete:false,precise:true)
            let burst=queue.take(seconds:1/Float(fps))
            #expect(burst.zoom<0 && burst.zoom >= -0.15 && !queue.pending)
        }
    }

    @Test func overlappingWheelNotchesTravelEvenlyAndSettlePromptly() {
        for fps in [30,60,90,120,160] {
            var queue=CameraGestures()
            var total:Float=0
            for frame in 0..<fps {
                if frame<fps*6/10 && frame.isMultiple(of:fps/10) {
                    queue.addZoom(-0.095,discrete:true)
                }
                let delta=queue.take(seconds:1/Float(fps)).zoom
                total+=delta
                #expect(delta<=0)
                if frame>=fps/10 && frame<fps*6/10 {
                    #expect(abs(delta*Float(fps)+0.95)<0.0001)
                }
                if frame>=fps*7/10 {#expect(!queue.pending)}
            }
            #expect(abs(total+0.57)<0.00001)
        }
    }

    @Test func preciseReversalCancelsOldTravelAndStopsAfterAFlick() {
        for fps:Float in [60,120,160] {
            var queue=CameraGestures()
            for _ in 0..<10 {
                queue.addZoom(-0.3,discrete:false)
                queue.addLook([42,-8])
                _=queue.take(seconds:1/fps)
            }
            #expect(abs(queue.zoom)<=0.18 && abs(queue.look.x)<=60)
            queue.addZoom(0.02,discrete:false)
            queue.addLook([-2,-1])
            var total:Float=0
            for i in 0..<Int(fps*0.15) {
                let d=queue.take(seconds:1/fps)
                if i==0 {#expect(d.zoom>0 && d.look.x<0 && d.look.y<0)}
                #expect(d.zoom>=0 && d.look.x<=0)
                total+=d.zoom
            }
            #expect(abs(total-0.02)<0.00001 && !queue.pending)
        }
    }

    @Test func wheelZoomAtShallowAnglesKeepsContinuousHistory() throws {
        let ground=GroundSurface(Array(repeating:Float(0),count:Land.count))
        let size=V2(1440,900)
        for fps in [30,60,120] {
            for lens:Float in [24,47] {
                var pose=Camera(focus:.zero,yaw:0,pitch:0.41,range:550,fov:lens)
                let point=try #require(pose.zoomTarget(at:[1380,170],viewport:size,floor:ground))
                var queue=CameraGestures(),previous:ProjectionMotion?
                for i in 0..<fps {
                    let old=pose
                    if i<fps*6/10 && i.isMultiple(of:fps/10) {queue.addZoom(-0.095,discrete:true)}
                    pose.dolly(queue.take(seconds:1/Float(fps)).zoom,anchor:point,floor:ground)
                    let motion=ProjectionMotion(pose,from:old)
                    #expect(!motion.jumps(after:previous))
                    #expect(pose.canReproject(from:old,aspect:1.6))
                    previous=motion
                }
            }
        }
        let narrow=Camera(range:550,fov:24)
        var closer=narrow
        closer.dolly(-0.04)
        #expect(!ProjectionMotion(closer,from:narrow).jumps(after:nil))
    }

    @Test func stepRotationKeepsHistoryEvenAtLowFrameRates() {
        for fps:Float in [24,30,60,120] {
            for fov:Float in [24,47,88] {
                let start=Camera(focus:.zero,yaw:0,pitch:0.41,range:550,fov:fov)
                var target=start
                target.turn(yaw:.pi/4,pitch:0)
                var glide=CameraGlide(from:start,to:target)
                var previous:ProjectionMotion?
                while !glide.finished {
                    let old=glide.current
                    let pose=glide.advance(1/fps)
                    let motion=ProjectionMotion(pose,from:old)
                    #expect(!motion.jumps(after:previous))
                    #expect(pose.canReproject(from:old,aspect:1.6))
                    previous=motion
                }
                #expect(glide.current==target)
            }
        }
    }

    @Test func longPinchNearMapEdgeDoesNotAccumulateRoundingError() throws {
        let size=V2(1440,900),cursor=V2(1378,777)
        let start=Camera(focus:[13548,0,-14252],yaw:0.414,pitch:0.62,range:1000,fov:24)
        let offset=(cursor-size/2)*(tan(start.fov * .pi/360)/450)
        let anchor=start.eye+(start.forward+start.right*offset.x-start.up*offset.y)*700
        var pose=start,drift:Float=0
        for _ in 0..<1700 {
            pose.dolly(-0.003,anchor:anchor,from:start)
            let p=try #require(Projection(camera:pose,size:size).point(anchor))
            drift=max(drift,distance(p,cursor))
        }
        #expect(pose.range==Camera.mapMinimum && drift<0.6)
    }

    @MainActor @Test func samplingCycleIsCentredAndCoversBothAxes() {
        let offsets=Renderer.jitterSequence
        #expect(offsets.reduce(V2.zero,+) == .zero)
        for axis in 0..<2 {
            let bins=Set(offsets.map{Int(($0[axis]+0.5)*Float(offsets.count))})
            #expect(bins==Set(offsets.indices))
        }
    }

    @Test func alternatingDrawTimesKeepTravelAndRotationUniform() {
        for fps:Float in [30,60,90,120] {
            var clock=CameraCadence()
            let frame=1/fps
            var total:Float=0
            for i in 0..<120 {
                let elapsed=frame*(i.isMultiple(of:2) ? 0.8:1.2)
                let step=clock.sample(elapsed)
                if i>=4 {
                    #expect(abs(step-frame)<0.000001)
                    total+=step
                }
            }
            #expect(abs(total-116*frame)<0.00001)
            #expect(clock.sample(1.5)==0)
            #expect(clock.sample(frame)==frame)
        }
    }

    @Test func eventBurstsAreDistributedWithoutLosingDeltas() {
        for fps:Float in [60,120] {
            var queue=CameraGestures()
            var pan=V2.zero,look=V2.zero,zoom:Float=0
            var peak:Float=0
            for i in 0..<120 {
                if i<40 && i.isMultiple(of:2) {
                    queue.pan+=[3,-2];queue.look+=[-1,2];queue.zoom+=0.01
                }
                let part=queue.take(seconds:1/fps)
                peak=max(peak,part.pan.x)
                pan+=part.pan;look+=part.look;zoom+=part.zoom
            }
            #expect(peak<2.4)
            #expect(!queue.pending)
            #expect(distance(pan,[60,-40])<0.0001)
            #expect(distance(look,[-20,40])<0.0001)
            #expect(abs(zoom-0.2)<0.00001)
        }
    }

    @Test func missedDrawDoesNotIntroduceAFourFrameSpeedSurge() {
        for fps:Float in [60,120,160] {
            let step=1/fps
            var clock=CameraCadence()
            for _ in 0..<12 {_=clock.sample(step)}
            var prior=step,total:Float=0
            for i in 0..<80 {
                let value=clock.sample(i==0 ? 2*step:step)
                #expect(abs(value-prior)<step*0.08)
                total+=value;prior=value
            }
            #expect(abs(total-81*step)<0.00001)
        }
    }

    @Test func steadyDragAndZoomStayUniformWhenInputArrivesEveryOtherFrame() {
        for fps:Float in [60,120,160] {
            var queue=CameraGestures()
            for i in 0..<100 {
                if i.isMultiple(of:2) {
                    queue.pan+=[1200/fps,-600/fps]
                    queue.look+=[-360/fps,180/fps]
                    queue.zoom+=0.6/fps
                }
                let step=queue.take(seconds:1/fps)
                guard i>=64 else{continue}
                #expect(distance(step.pan*fps,[600,-300])<0.1)
                #expect(distance(step.look*fps,[-180,90])<0.1)
                #expect(abs(step.zoom*fps-0.3)<0.0001)
            }
        }
        var immediate=CameraGestures(pan:[3,2],look:[1,-1],zoom:0.02)
        let step=immediate.take(seconds:1/120,smoothing:0)
        #expect(step.pan == [3,2] && step.look == [1,-1] && step.zoom==0.02 && !immediate.pending)
    }

    @Test func relativeHistoryAtMapEdgePreservesNearGeometry() {
        var last=Camera(focus:[15730,28,-15392],yaw:0.9,pitch:0.02,range:0,mode:.walk)
        var now=last
        now.focus+=[0.125,0.03125,-0.0625]
        let point=V4(0.78,-0.1,-0.83,1)
        let edge=last.matrix(aspect:1.6,relativeTo:now.eye)*point
        let delta=now.eye-last.eye
        last.focus = .zero
        let reference=last.matrix(aspect:1.6)*V4(point.xyz3+delta,1)
        #expect(distance(edge,reference)<0.000001)
        #expect(edge.z==0.18 && edge.w>0)
    }

    @Test func shadowsMoveOnlyByWholeTexels() {
        for (n,extent) in [(1024,Float(40)),(2048,40),(2048,64),(2048,272),(2048,1290),(4096,1290)] {
            let pitch=2*extent/Float(n)
            func pixel(_ x:Float)->V2 {
                let matrix=ShadowProjection.matrix(sun:[0,1,0],center:[x,0,0],extent:extent,depth:3100,resolution:n)
                let q=matrix*V4(0,0,0,1)
                return V2(q.x,q.y)*Float(n)*0.5
            }
            #expect(pixel(0.4*pitch)==pixel(0))
            #expect(abs(distance(pixel(0.7*pitch),pixel(0))-1)<0.0001)
        }
    }

    @Test func detailShadowsStayInsideTheCachedProjection() {
        for radius:Float in [64,272] {
            var cascade=ShadowProjection.Cascade(radius)
            let origin=V3(-3498,24,4245)
            let initial=cascade.update(focus:origin,range:radius,dirty:true)
            #expect(initial)
            let p=origin+V3(0.19*radius,0,0)
            let smallPan=cascade.update(focus:p,range:radius,dirty:false)
            #expect(!smallPan)
            #expect(cascade.center==origin)
            let sun=normalize(V3(-0.27,0.41,0.7))
            let projection=ShadowProjection.matrix(sun:sun,center:origin,extent:radius,depth:3600,resolution:1024)
            for axis in [V3(1,0,0),V3(0,-1,0),V3(0,0,-1)] {
                let q=projection*V4(p+axis*radius*0.75,1)
                #expect(abs(q.x)<1 && abs(q.y)<1 && (0...1).contains(q.z))
            }
            let largePan=cascade.update(focus:origin+[radius*0.22,0,0],range:radius,dirty:false)
            #expect(largePan)
            #expect(cascade.weight(range:radius)==1)
            #expect(cascade.weight(range:1.8*radius)>0 && cascade.weight(range:1.8*radius)<1)
            let hidden=cascade.update(focus:origin,range:3*radius,dirty:true)
            #expect(!hidden)
            #expect(cascade.center==nil && cascade.weight(range:3*radius)==0)
            let returned=cascade.update(focus:origin,range:radius,dirty:false)
            #expect(returned)
        }
    }

    @Test func cameraJumpAfterASlowPanDiscardsHistoryOnlyOnce() {
        let a=Camera(focus:[0,5,0],range:150)
        var b=a
        b.focus.x+=0.02
        let pan=ProjectionMotion(b,from:a)
        #expect(!pan.jumps(after:nil))
        var c=b
        c.range+=8;c.yaw+=0.032
        let jump=ProjectionMotion(c,from:b)
        #expect(jump.jumps(after:pan))
        var d=c
        d.range+=8;d.yaw+=0.032
        #expect(!ProjectionMotion(d,from:c).jumps(after:jump))
        #expect(!ProjectionMotion(d,from:d).jumps(after:pan))
    }

    @Test func rideKeepsItsSeatAcrossAJoint() {
        let road=Road(id:1,path:[[-24,1,0],[0,1,0],[20,3,10]],section:.preset(.avenue))
        let plan=Plan(roads:[road],nextID:2)
        var rig=CameraRig(camera:Camera(range:0,mode:.ride),route:1,station:23.99)
        rig.update(0,plan:plan,floor:[])
        let before=rig.camera
        rig.update(0.02/15,plan:plan,floor:[])
        #expect(distance(before.eye,rig.camera.eye)<0.04)
        #expect(dot(before.forward,rig.camera.forward)>0.9999)
    }
}
