import Foundation
import MetalKit
import simd
import FelicityContracts

/// Offscreen verification uses the shipping renderer and real geometry,
/// without borrowing the player's window, settings, or map.
@MainActor final class FieldCamera {
    let view:MTKView
    let renderer:Renderer
    let root:URL
    let keys:Set<String>
    var revision:UInt64=1
    init(_ device:MTLDevice,_ args:[String],width:Int=2176,height:Int=1360)throws {
        root=URL(fileURLWithPath:args[2],isDirectory:true);keys=Set(args.dropFirst(3))
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        renderer=try Renderer(device)
        view=MTKView(frame:NSRect(x:0,y:0,width:width,height:height),device:device)
        view.framebufferOnly=false;view.isPaused=true;view.autoResizeDrawable=false
        view.drawableSize=CGSize(width:width,height:height)
        (view.layer as? CAMetalLayer)?.displaySyncEnabled=false
    }
    func take(_ name:String,_ c:City,_ world:BuiltWorld,_ pose:Camera,sun:Float=3.52,layer:ServiceLayer = .normal,selection:V2?=nil)throws {
        guard keys.isEmpty || keys.contains(name) || keys.contains("motion-clip") else{return}
        var city=c
        city.rig.camera=pose
        let target=root.appendingPathComponent(name+".png")
        let samples=Samples()
        renderer.stats=samples
        defer {renderer.stats=nil}
        for frame in 0..<3 {
            try autoreleasepool {
                guard try renderer.draw(view,city:city,geometry:world.geometry,revision:revision,waterRevision:revision,mode:.native,
                                        low:false,contours:false,sunAngle:sun,capture:frame==2 ? target:nil,layer:layer,selection:selection,streets:world.streets) else{throw Violation("gpu")}
            }
        }
        let (frames,errors)=samples.read()
        guard renderer.lastError==nil,errors==0 else{throw Violation("gpu")}
        let timing=frames.isEmpty ? "":String(format:" • %.2f ms GPU",frames[frames.count/2])
        print("Metal \(name) • \(city.traffic.running.count) agents • \(renderer.used>>20) MiB\(timing)")
        fflush(stdout)
    }
}
