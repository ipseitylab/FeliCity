import AppKit
import MetalKit
import simd
import Testing
import FelicityContracts
@testable import Felicity

/// Keep the eye fixed. A camera ray then maps to the same surface in the
/// previous frame regardless of depth, including through holes in a tree.
/// Compare against bilinear reconstruction so a moving edge is not counted
/// as noise just because it changed screen coordinates.
private func residual(_ source:UnsafePointer<UInt8>,_ prior:UnsafePointer<UInt8>,
                      width:Int,height:Int,camera:Camera,previous:Camera)->(jumps:Double,detail:Double) {
    let focal=Float(height)*0.5/tan(camera.fov * .pi/360)
    let oldFocal=Float(height)*0.5/tan(previous.fov * .pi/360)
    let cx=Float(width-1)*0.5,cy=Float(height-1)*0.5
    let forward=camera.forward*focal,up=camera.up,right=camera.right
    let z=previous.forward,xAxis=previous.right,yAxis=previous.up
    var jumps=0,detail=0,n=0
    for y in stride(from:16,to:height-16,by:3) {
        let row=forward+up*(cy-Float(y))
        for x in stride(from:16,to:width-16,by:3) {
            let ray=row+right*(Float(x)-cx)
            let scale=oldFocal/dot(ray,z)
            let u=cx+dot(ray,xAxis)*scale,v=cy-dot(ray,yAxis)*scale
            let ix=Int(u),iy=Int(v),dx=Double(u)-Double(ix),dy=Double(v)-Double(iy)
            if ix<1 || iy<1 || ix>=width-2 || iy>=height-2 {continue}
            let i=(y*width+x)*4+1,k=(iy*width+ix)*4+1
            let a=Double(prior[k])*(1-dx)+Double(prior[k+4])*dx
            let b=Double(prior[k+width*4])*(1-dx)+Double(prior[k+width*4+4])*dx
            if abs(Double(source[i])-a*(1-dy)-b*dy)>16 {jumps+=1}
            detail+=abs(Int(source[i+4])-Int(source[i-4]))
            detail+=abs(Int(source[i+width*4])-Int(source[i-width*4]))
            n+=1
        }
    }
    return (100*Double(jumps)/Double(n),Double(detail)/(2*Double(n)))
}

/// Run separately on a logged-in Mac. The sharpness floor also catches
/// a blank image or a blur that only appears to eliminate temporal noise.
@Test(.enabled(if:ProcessInfo.processInfo.environment["FEL_DETAIL_CHECK"]=="1"))
@MainActor func materialDetailDuringCameraMotion()throws {
    let app=NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.finishLaunching()
    let device=try #require(MTLCreateSystemDefaultDevice())
    let width=1920,height=1080,bytes=width*height*4
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:540),styleMask:[.titled],backing:.buffered,defer:false)
    let view=MTKView(frame:try #require(window.contentView).bounds,device:device)
    view.isPaused=true;view.framebufferOnly=false;view.autoResizeDrawable=false
    window.contentView=view;window.alphaValue=0;window.ignoresMouseEvents=true;window.orderBack(nil)
    defer{window.orderOut(nil)}
    view.drawableSize=CGSize(width:width,height:height)
    let layer=try #require(view.layer as? CAMetalLayer)
    layer.drawableSize=view.drawableSize;layer.displaySyncEnabled=false
    var city=try MaterialInspection.block()
    let built=try BuiltWorld(city),renderer=try Renderer(device)
    let ring=try renderer.slots.map{_ in
        try #require(device.makeBuffer(length:bytes,options:.storageModeShared))
    }
    let prior=UnsafeMutablePointer<UInt8>.allocate(capacity:bytes)
    defer{prior.deallocate()}
    let center=try #require(city.plan.nearest([-292,-52])).point
    let trees=built.geometry.forest.filter{abs($0.x+292)<70 && abs($0.z+52)<18 && $0.w>4}
    let tree=try #require(trees.min{abs($0.x+292)<abs($1.x+292)})
    let target=tree.xyz3+V3(0,tree.w*0.61,0)
    let views:[(String,Camera,Double,Double)]=[
        ("facade",Camera(focus:center+V3(0,13,-21),yaw:0.18,pitch:0.2,range:28,fov:39),0.02,4),
        ("near tree",Camera(focus:target,yaw:0.15,pitch:0.31,range:15,fov:40),0.1,3.3),
        ("canopy",Camera(focus:target,yaw:0.27,pitch:0.91,range:50,fov:33),0.045,3.7)
    ]
    for (name,start,budget,minimum) in views {
        var poses=[Camera](),scores=[(jumps:Double,detail:Double)]()
        let frames=64
        for i in 0..<(frames+ring.count) {
            let k=i%ring.count,j=i-ring.count
            if j>=0 {
                let slot=renderer.slots[k]
                guard slot.ready.wait(timeout:.now()+10) == .success else{throw Violation("GPU timeout")}
                slot.ready.signal()
                if let error=renderer.lastError {throw Violation(error)}
                let current=ring[k].contents().assumingMemoryBound(to:UInt8.self)
                if j>0 {
                    scores.append(residual(current,prior,width:width,height:height,camera:poses[j],previous:poses[j-1]))
                }
                memcpy(prior,current,bytes)
            }
            if i>=frames {continue}
            var pose=start
            pose.yaw+=Float(min(24,max(0,i-16)))*0.002
            if i>40 {pose.fov*=exp(-Float(i-40)*0.008)}
            pose.focus=start.eye+pose.forward*pose.range
            poses.append(pose)
            city.rig.camera=pose
            let end=CACurrentMediaTime()+10
            while try !autoreleasepool(invoking:{try renderer.draw(view,city:city,geometry:built.geometry,
                revision:1,waterRevision:1,mode:.temporal,low:false,contours:false,sunAngle:2.36,probe:ring[k])}) {
                guard CACurrentMediaTime()<end else{throw Violation("drawable timeout")}
                Thread.sleep(forTimeInterval:0.0002)
            }
        }
        for (movement,first) in [("pan",21),("zoom",45)] {
            let samples=scores[first..<(first+16)]
            let jump=samples.map(\.jumps).reduce(0,+)/16,detail=samples.map(\.detail).reduce(0,+)/16
            print("\(name) \(movement) • green Δ >16/255: \(jump)% • detail \(detail)")
            #expect(jump<budget)
            #expect(detail>minimum)
        }
    }
}
