import AppKit
import MetalKit
import simd
import FelicityContracts

@MainActor enum UrbanVerification {
    static func run(_ d:MTLDevice,folder:URL,blocks:Int)throws{
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1040,height:660),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        let view=MTKView(frame:window.contentView!.bounds,device:d)
        view.framebufferOnly=false;view.isPaused=true;view.autoResizeDrawable=false
        window.contentView=view;window.title="FeliCity";window.center();window.orderFront(nil)
        view.releaseDrawables();view.drawableSize=CGSize(width:2048,height:1280)
        let renderer=try Renderer(d)
        var sample=try CityGenerator.layout(blocks:blocks)
        var city=sample.city
        sample.city=try City.start(sample:false)
        let g=sample.graph
        let geometry=try Geometry(city,net:sample.network)
        let survey=geometry.checkElevation()
        print("Ground intrusions \(survey.failed)/\(survey.points), maximum offset \(survey.worst) at \(survey.position)")
        print("Northbank | \(city.town.population) residents | \(city.town.employed) employees | \(city.town.lots.count) lots")
        print("GPU | \(geometry.cityMesh.stock.count) buildings | \(geometry.cityMesh.roadways.count) swept splines | \(geometry.lamps.count) lights | \(geometry.verts.count/3) static faces")
        fflush(stdout)
        let center=city.land.region.sheet.manifest.layout.center
        let entrance=xyz(center,geometry.floor.height(center))
        guard let road=city.plan.roads.first(where:{$0.id==blocks/2+1}) else{throw Violation("invalidRoute")}
        let path=sample.network.fitted(road)
        let base=path.count/2
        city.town.environment.solarClock=false
        let first=path[base+5],next=path[base+18]
        let yaw=atan2(next.x-first.x,first.z-next.z)
        let eye=first+V3(0,3.4,1.73)
        let street=Camera(focus:eye,yaw:yaw,pitch:-0.045,range:0,mode:.free,fov:59)
        let scene:[(String,Camera)]=[
            ("northbank",city.rig.camera),
            ("harbour",Camera(focus:entrance+V3(0,38,0),yaw:1.19,pitch:0.22,range:950)),
            ("central",Camera(focus:entrance+V3(22,10,17),yaw:-0.81,pitch:0.68,range:202)),
            ("crossing",Camera(focus:entrance+V3(0,2,0),yaw:0.45,pitch:1.1,range:105)),
            ("street",street),
            ("survey",Camera(focus:entrance,yaw:0.07,pitch:1.15,range:4750)),
            ("night",Camera(focus:entrance+V3(22,8,17),yaw:1.1,pitch:0.5,range:428))]
        for (name,pose) in scene {
            city.rig.camera=pose
            if name=="night" {city.town.environment.solarClock=true;city.town.hour=47}
            for i in 0...2 {
                let destination=i==2 ? folder.appendingPathComponent(name+".png"):nil
                guard try renderer.draw(view,city:city,geometry:geometry,revision:1,waterRevision:1,mode:.native,low:false,contours:false,sunAngle:0.88,capture:destination) else{throw Violation("gpu")}
            }
            print("\(name) | \(renderer.visible) commands / \(renderer.drawnTiles) landscape tiles | GPU \(renderer.used>>20) MiB")
            fflush(stdout)
        }
        guard renderer.lastError==nil,renderer.frame==scene.count*3 else{throw Violation("gpu")}
        _=g
        window.orderOut(nil)
    }
}
