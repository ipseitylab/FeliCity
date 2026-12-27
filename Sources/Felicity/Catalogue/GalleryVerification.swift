import MetalKit
import simd
import Foundation
import FelicityContracts

@MainActor enum GalleryVerification {
    static func sample()throws -> City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true)
        var street=Section.preset(.street)
        street.trees=true
        let boulevard=Section.preset(.avenue)
        try c.plan.make(.straight,[[-563,-40],[-82,-40]],boulevard,c.land)
        try c.plan.make(.straight,[[-563,-144],[-82,-144]],street,c.land)
        try c.plan.make(.straight,[[-358,-249],[-358,178]],street,c.land)
        try c.plan.make(.straight,[[-507,-249],[-507,178]],street,c.land)
        let n=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,n)
        func place(_ x:Float,_ z:Float,_ use:Use,_ type:BuildingEdition)throws {
            try c.town.zone([x,z],as:use,in:0,net:n,streets:g,land:c.land,instant:true,edition:type)
        }
        try place(-307,-54,.traumaBase,.regional)
        try place(-244,-54,.hospital,.district)
        try place(-185,-54,.artMuseum,.regional)
        try place(-125,-54,.operaHouse,.district)
        try place(-313,-164,.apartment,.regional)
        try place(-250,-164,.tech,.district)
        try place(-211,-164,.office,.regional)
        try place(-172,-164,.mixed,.regional)
        try place(-132,-164,.finance,.district)
        try place(-412,-54,.traumaBase,.district)
        try place(-463,-54,.traumaBase,.local)
        try place(-411,-162,.eco,.district)
        try place(-466,-162,.publicLibrary,.regional)
        c.rig.camera=Camera(focus:[-313,12,-72],yaw:-0.489,pitch:0.45,range:105)
        return c
    }
    static func run(_ d:MTLDevice,_ folder:URL)throws {
        let view=MTKView(frame:NSRect(x:0,y:0,width:1060,height:690),device:d)
        view.framebufferOnly=false;view.isPaused=true;view.autoResizeDrawable=false
        view.drawableSize=CGSize(width:2160,height:1440)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let renderer=try Renderer(d)
        var c=try sample()
        let world=try BuiltWorld(c)
        let g=world.geometry
        print("Scene • \(c.town.lots.count) sites, \(g.cityMesh.library.mesh.count/3) shared triangles, \(g.cityMesh.library.sites.count) object dispatches")
        let t=c.town.proposal([-233,-24],asset:BuildingAsset(.traumaBase,.local),district:0,net:world.net,streets:world.streets,land:c.land)
        guard t.issue==nil else{throw Violation(t.issue!)}
        let poses:[(String,Camera)]=[
            ("trauma",c.rig.camera),
            ("hangar",Camera(focus:[-419,11,-67],yaw:0.469,pitch:0.529,range:103)),
            ("hospital",Camera(focus:[-247,22,-69],yaw:-0.535,pitch:0.31,range:67)),
            ("arts",Camera(focus:[-158,14,-69],yaw:0.5,pitch:0.213,range:92)),
            ("gallery",Camera(focus:[-272,15,-90],yaw:-0.72,pitch:0.57,range:278)),
            ("proposal",Camera(focus:[-233,12,-9],yaw:2.49,pitch:0.55,range:82)),
            ("evening",Camera(focus:[-260,12,-85],yaw:-0.53,pitch:0.39,range:157))]
        try WorldFile.write(c,to:folder.appendingPathComponent("CivicPark.fel"))
        let open=try WorldFile.read(folder.appendingPathComponent("CivicPark.fel"))
        guard c.town.lots==open.town.lots else{throw Violation("asset save")}
        c.town.environment.solarClock=false
        for (name,pose) in poses {
            if name=="evening" {c.town.hour=23;c.town.environment.solarClock=true}
            c.rig.camera=pose
            for i in 0..<3 {
                let target=i==2 ? folder.appendingPathComponent(name+".png"):nil
                guard try renderer.draw(view,city:c,geometry:g,revision:1,waterRevision:1,mode:.native,low:false,
                  contours:false,sunAngle:3.59,capture:target,site:name=="proposal" ? t:nil) else{throw Violation("gpu")}
            }
            print("\(name) • \(renderer.used>>20) MiB • \(renderer.visible) indirect commands")
        }
        guard renderer.lastError==nil else{throw Violation("gpu")}
    }
}
