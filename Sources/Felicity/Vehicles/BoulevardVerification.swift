import Foundation
import simd
import MetalKit
import FelicityContracts

/// Reproducible vehicle photography. The staged positions are set on actual
/// lane centre lines, with the shipping city renderer, packed vehicle buffer,
/// shadows and LOD selection. No player map is required.
@MainActor enum BoulevardVerification {
    static func run(_ d:MTLDevice,args:[String])throws{
        let folder=URL(fileURLWithPath:args[2],isDirectory:true)
        let names=Set(args.dropFirst(3))
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var city=try GalleryVerification.sample()
        city.town.environment.solarClock=false
        var rail=Section.preset(.rail)
        rail.lamps=false
        try city.plan.make(.spline,[[-728,-287],[-536,-301],[-353,-278],[-187,-282],[-79,-245]],rail,city.land)
        let built=try BuiltWorld(city)
        let r=try Renderer(d)
        let viewport=MTKView(frame:NSRect(x:0,y:0,width:1200,height:760),device:d)
        viewport.framebufferOnly=false;viewport.isPaused=true;viewport.autoResizeDrawable=false
        viewport.drawableSize=CGSize(width:2400,height:1520)
        (viewport.layer as? CAMetalLayer)?.displaySyncEnabled=false
        let boulevard=city.plan.roads[0]
        func move(_ type:VehicleModel,_ paint:FleetPaint,_ offset:Float,_ lane:Int,
                  rgb:Int=0,line:Int=0,on road:Road?=nil)throws->Move {
            let street=road ?? boulevard
            let path=built.net.fitted(street)
            let normals=built.net.normals(street,path.map(\.plane))
            let strip=street.section
            let index=clamp(lane,0,strip.count-1)
            let shift=strip.offset(index)
            var points=path.indices.map{path[$0]+xyz(normals[$0]*shift,0.049)}
            if strip.sign(index)<0 {points.reverse()}
            let journey=Journey(points:points,roads:[street.id],seconds:44,segments:Array(repeating:street.id,count:points.count))
            var traffic=Traffic()
            let fraction=strip.sign(index)<0 ? 1-offset:offset
            guard traffic.add(journey,origin:0,to:0,kind:type.vehicleIndex,rate:12,line:line,color:rgb>0 ? rgb:paint.color,offset:fraction,model:type,look:paint),
                  let m=traffic.running.first else{throw Violation("invalidRoute")}
            return m
        }
        func photo(_ name:String,_ camera:Camera,_ time:Float=3.532,night:Bool=false)throws{
            if !names.isEmpty && !names.contains(name){return}
            city.rig.camera=camera
            city.town.environment.solarClock=night
            city.town.hour=night ? 23:13
            let target=folder.appendingPathComponent(name+".png")
            for frame in 0..<3 {
                guard try r.draw(viewport,city:city,geometry:built.geometry,revision:1,waterRevision:1,mode:.native,low:false,
                                 contours:false,sunAngle:time,capture:frame==2 ? target:nil) else{throw Violation("gpu")}
            }
            guard r.lastError==nil else{throw Violation("gpu")}
            print("Metal \(name) • \(city.traffic.running.count) agents • \(r.used>>20) MiB")
            fflush(stdout)
        }
        func setup(_ name:String,_ type:VehicleModel,_ paint:FleetPaint,_ tint:Int=0,offset:Float=0.693,
                   range:Float=9,yaw:Float = -0.908,pitch:Float=0.31,night:Bool=false)throws{
            if !names.isEmpty && !names.contains(name){return}
            city.traffic=Traffic()
            let focus=try move(type,paint,offset,3,rgb:tint,line:type.group == .busFleet ? 8:0)
            let close=try move(.estuary,.privateUse,offset-0.022,2,rgb:0xb6b6b7)
            let opposite=try move(.cirrus,.privateUse,offset-0.031,1,rgb:0x265066)
            let taxi=try move(.solace,.cityTaxi,offset+0.041,0)
            city.traffic.running=[focus,close,opposite,taxi]
            let eye=focus.position+V3(0,type.group == .busFleet ? 1.4:type.isCargo ? 1.01:0.821,0)
            let camera=Camera(focus:eye,yaw:yaw,pitch:pitch,range:range,fov:36)
            try photo(name,camera,3.56,night:night)
        }
        try setup("coupe",.swiftback,.privateUse,0x812734)
        try setup("crossover",.cirrus,.privateUse,0x5a899f,offset:0.604,range:8.4,yaw:-0.577)
        try setup("cab",.lagoon,.cityTaxi,offset:0.617,range:10)
        try setup("taxiPod",.cabrioletPod,.cityTaxi,offset:0.691,range:8)
        try setup("ambulance",.ambulance,.healthService,offset:0.673,range:12)
        try setup("patrol",.patrolSUV,.policeService,offset:0.604,range:8.8)
        try setup("night",.patrolSUV,.policeService,offset:0.604,range:9.8,night:true)
        try setup("post",.compactVan,.postalService,offset:0.684,range:8.6)
        try setup("courier",.courierMoto,.foodService,offset:0.632,range:5.21,yaw:-0.557,pitch:0.252)
        try setup("rover",.deliveryBot,.parcelService,offset:0.668,range:5.42)
        try setup("parcels",.tractorTrailer,.parcelService,offset:0.704,range:22,yaw:-0.738)
        try setup("link",.link16,.civicTransit,0xcf472b,offset:0.618,range:22,yaw:-0.607)
        try setup("bus",.city12,.civicTransit,0x18836f,offset:0.618,range:18,yaw:-0.704)
        guard let railway=city.plan.roads.last else{throw Violation("badMetro")}
        for (index,train) in [VehicleModel.regionalEMU,.rapid250,.rapid300,.rapid350,.localEMU].enumerated() {
            let key=train.rawValue
            if !names.isEmpty && !names.contains(key){continue}
            let type:TransitBody=[TransitBody.commuter,.fast250,.fast300,.fast350,.standard120][index]
            var line=Line(id:4,mode:.train,stops:[railway.path.first!.plane,railway.path.last!.plane])
            line.fleet=LineFleet(vehicle:type)
            city.town.lines=[line]
            let flow=try move(train,.civicTransit,0.518,1,rgb:[0x1d8977,0x20499a,0xc67023,0xa91524,0x166045][index],line:4,on:railway)
            city.traffic.running=[flow]
            let lead=flow.sampleVehicle((Float(line.consist)*train.long)*0.5-12)
            try photo(key,Camera(focus:lead+[0,1.7,0],yaw:-1.08,pitch:0.173,range:34,fov:34))
        }
    }
}
