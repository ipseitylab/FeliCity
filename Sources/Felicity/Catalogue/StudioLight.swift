import AppKit
import simd
import Metal
import ImageIO
import UniformTypeIdentifiers
import FelicityContracts

/// A small offscreen portrait studio. The exterior, material library and
/// shader functions are the ones used in the live city.
final class StudioLight {
    struct Lens {
        var camera,sunVP:simd_float4x4
        var eye,key,gain:V4
    }
    let device:MTLDevice,queue:MTL4CommandQueue
    let flight:MetalFlight
    let surface,depth,vehicle,vehicleDepth,ground:MTLRenderPipelineState
    let z:MTLDepthStencilState
    let width,height:Int
    let material:Materials
    let shadows,color,occlusion:MTLTexture
    let atlas,readback:MTLBuffer
    init(_ d:MTLDevice,size:Int=640,materials:Materials?=nil)throws{
        device=d;width=size;height=size*3/4
        flight=try MetalFlight(d)
        guard let q=d.makeMTL4CommandQueue() else{throw Violation("gpu")}
        queue=q
        let lib=try GPU.library(d)
        depth=try lib.render("studioShadow",output:.depth)
        surface=try lib.render("studioVertex",fragment:"studioLight",output:.portrait)
        vehicle=try lib.render("carPortrait",fragment:"studioLight",output:.portrait)
        vehicleDepth=try lib.render("carShadow",output:.depth)
        ground=try lib.render("portraitGround",fragment:"portraitContact",output:.portrait)
        let st=MTLDepthStencilDescriptor()
        st.depthCompareFunction = .greater;st.isDepthWriteEnabled=true
        guard let state=d.makeDepthStencilState(descriptor:st) else{throw Violation("gpu")}
        z=state
        func texture(_ format:MTLPixelFormat,_ w:Int,_ h:Int,memoryless:Bool=false)throws->MTLTexture {
            let t=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
            t.usage=memoryless ? .renderTarget:[.renderTarget,.shaderRead]
            t.storageMode=memoryless ? .memoryless:.private
            guard let v=d.makeTexture(descriptor:t) else{throw Violation("gpu")}
            return v
        }
        shadows=try texture(.depth32Float,1536,1536)
        occlusion=try texture(.depth32Float,width,height,memoryless:true)
        color=try texture(.rgba8Unorm,width,height)
        material=try materials ?? Materials(d,budget:1800<<20)
        queue.addResidencySet(material.residency)
        let encoder=try lib.arguments("studioLight",at:1)
        guard let table=d.makeBuffer(length:encoder.encodedLength,options:.storageModeShared),
              let bytes=d.makeBuffer(length:width*height*4,options:.storageModeShared) else{throw Violation("gpu")}
        atlas=table;readback=bytes
        encoder.setArgumentBuffer(table,offset:0)
        encoder.setTexture(shadows,index:0);encoder.setTexture(shadows,index:48)
        encoder.setTexture(shadows,index:53);encoder.setTexture(shadows,index:54)
        encoder.setTexture(material.stencil,index:50)
        encoder.setTexture(material.murals,index:52)
        for i in material.textures.indices {encoder.setTexture(material.textures[i],index:i+1)}
    }
    static func camera(_ vertices:[V4],yaw:Float,pitch:Float,aspect:Float,margin:Float=0.943,light:Float=0,exposure:Float=1,pan:V2 = .zero)->Lens {
        let right=V3(cos(yaw),0,sin(yaw))
        let forward=V3(sin(yaw)*cos(pitch),-sin(pitch),-cos(yaw)*cos(pitch))
        let up=cross(right,forward)
        let key=normalize(V3(-0.565*cos(light)+0.625*sin(light),0.873,0.625*cos(light)+0.565*sin(light)))
        let side=normalize(cross(V3(0,1,0),key))
        let secondary=cross(key,side)
        var groundLevel=Float.infinity
        var lo=V3(repeating:.infinity),hi = -lo
        var low=lo,high=hi
        for point in vertices {
            let p=point.xyz3
            groundLevel=min(groundLevel,p.y)
            let q=V3(dot(p,right),dot(p,up),-dot(p,forward))
            let s=V3(dot(p,side),dot(p,secondary),dot(p,key))
            lo=simd_min(lo,q);hi=simd_max(hi,q)
            low=simd_min(low,s);high=simd_max(high,s)
        }
        let delta=hi-lo
        let center=(hi+lo)/2
        let scale=2*margin/max(delta.y,delta.x/aspect,0.001)
        var matrix=simd_float4x4(rows:[
            V4(right,-center.x)*scale/aspect,V4(up,-center.y)*scale,
            V4(-forward,-lo.z+0.45)/(delta.z+0.91),V4(0,0,0,1)])
        matrix.columns.3.x+=pan.x*2;matrix.columns.3.y-=pan.y*2
        let mid=(low+high)*0.5
        let extent=max(0.1,simd_reduce_max(high-low))*1.06
        let light=simd_float4x4(rows:[V4(side,-mid.x)*(2/extent),V4(secondary,-mid.y)*(2/extent),
                                       V4(key,-mid.z)/extent+V4(0,0,0,0.5),V4(0,0,0,1)])
        let eye=right*center.x+up*center.y-forward*(center.z+extent*3.21)
        return Lens(camera:matrix,sunVP:light,eye:V4(eye,1),key:V4(key,1),gain:V4(1.063*exposure,extent*0.00088,groundLevel-extent*0.00018,extent))
    }
    struct Exhibit {
        let vertices:[CoachVertex]
        var pose:AutoInstance
    }
    struct Model {
        var bounds:[V4]
        let skin:MTLBuffer?
        let count:Int
        let buffers:[MTLBuffer]
        let ranges:[Int]
        var instances:[AutoInstance]
    }
    func uploadMesh(_ mesh:[V4],cars:[Exhibit]=[])throws->Model {
        func upload<T>(_ source:[T])throws->MTLBuffer {
            guard let result=source.withUnsafeBytes({device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}) else{throw Violation("gpu")}
            return result
        }
        let points=mesh+cars.flatMap{$0.vertices.map(\.point)}
        guard !points.isEmpty,points.count%3==0,points.count<1_500_000,points.allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite}) else{throw Violation("gpu")}
        let vertices=try mesh.isEmpty ? nil:upload(mesh)
        let coachwork=try cars.map{try upload($0.vertices)}
        return Model(bounds:points,skin:vertices,count:mesh.count,buffers:coachwork,
                     ranges:cars.map{$0.vertices.count},instances:cars.map(\.pose))
    }
    func image(_ mesh:[V4],cars:[Exhibit]=[],yaw:Float = -0.621,pitch:Float=0.431,margin:Float=0.946,down:Int=2)throws->CGImage {
        let object=try uploadMesh(mesh,cars:cars)
        let lens=Self.camera(object.bounds,yaw:yaw,pitch:pitch,aspect:Float(width)/Float(height),margin:margin)
        return try expose(object,lens:lens,down:down)
    }
    func expose(_ object:Model,lens projection:Lens,down:Int=1,receiver:Bool=false)throws->CGImage {
        flight.begin("Catalogue • material portrait")
        let lens=projection
        for shadow in [true,false] {
            let pass=MTL4RenderPassDescriptor()
            pass.depthAttachment.texture=shadow ? shadows:occlusion
            pass.depthAttachment.loadAction = .clear;pass.depthAttachment.clearDepth=0
            pass.depthAttachment.storeAction=shadow ? .store:.dontCare
            if !shadow {
                pass.colorAttachments[0].texture=color
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0)
                pass.colorAttachments[0].storeAction = .store
            }
            guard let enc=flight.pass(pass) else{throw Violation("gpu")}
            if !shadow {enc.gpu.barrier(afterQueueStages:.fragment,beforeStages:.fragment)}
            enc.gpu.setRenderPipelineState(shadow ? depth:surface);enc.gpu.setDepthStencilState(z)
            enc.uniform(lens,0,.vertex)
            if !shadow {
                enc.uniform(lens,0,.fragment)
                enc.buffer(atlas,1,.fragment)
                
                enc.flight.use(shadows)
            }
            if let vertices=object.skin {
                enc.buffer(vertices,1)
                enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:object.count)
            }
            for i in object.buffers.indices {
                let pose=object.instances[i]
                enc.gpu.setRenderPipelineState(shadow ? vehicleDepth:vehicle)
                enc.buffer(object.buffers[i],1)
                enc.uniform(pose,2,.vertex)
                enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:object.ranges[i])
            }
            if !shadow && receiver {
                enc.gpu.setRenderPipelineState(ground)
                enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:6)
            }
            enc.gpu.endEncoding()
        }
        try flight.read(color,to:readback)
        let receipt=MetalReadback()
        try flight.submit(to:queue){receipt.finish($0)}
        try receipt.wait()
        let space=CGColorSpace(name:CGColorSpace.sRGB)!
        let flags=CGImageAlphaInfo.premultipliedLast.rawValue
        guard let c=CGContext(data:readback.contents(),width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:space,bitmapInfo:flags),
              let bitmap=c.makeImage(),
              let out=CGContext(data:nil,width:width/down,height:height/down,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:flags) else{throw Violation("photoError")}
        out.interpolationQuality = .high
        out.draw(bitmap,in:CGRect(x:0,y:0,width:out.width,height:out.height))
        guard let image=out.makeImage() else{throw Violation("photoError")}
        return image
    }
    static func png(_ image:CGImage,to url:URL)throws{
        guard let destination=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil) else{throw Violation("photoError")}
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination) else{throw Violation("photoError")}
    }
    static func bake(_ device:MTLDevice,_ args:[String])throws{
        let folder=URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let list=Set(args.dropFirst(3).map(CataloguePortrait.key))
        let screen=try StudioLight(device,size:list.contains("waterfront") ? 512:list.isEmpty || list.contains("courts") ? 768:1664)
        var peak=0,total=0
        let catalogue=BuildingAsset.catalogue
        for a in catalogue where list.isEmpty || list.contains(a.use.rawValue) || list.contains(a.id) || (a.leisureSite != nil && list.contains("venues")) || (a.specialization != nil && list.contains("branches")) {
            guard CataloguePortrait.key(a.id)==a.id else{continue}
            try autoreleasepool {
                var form=Exterior(BuildingForm(a))
                form.landscaping()
                let full=form.vertices
                let angle:Float=a.aircraft>0 ? 0.557:a.floors>10 ? 0.29:0.432
                let aircraft=try form.stands.enumerated().compactMap { index,spot -> Exhibit? in
                    guard let model=a.flightLine.assigned(index,from:a.airDuty.choices) else{return nil}
                    return try exhibit(model,paint:a.airDuty.paint,center:spot.p+V3(0,0.073,0),lod:1)
                }
                let view=a.leisureView
                let img=try screen.image(full,cars:aircraft+form.dispatchExhibits(),yaw:view?.yaw ?? -0.621,pitch:view?.pitch ?? (a.specialization == .evFactory ? 0.71:angle))
                try png(img,to:folder.appendingPathComponent(a.id+".png"))
                peak=max(peak,full.count);total+=full.count
                print("\(a.id) | \(full.count/3) faces | h \(String(format:"%.1f",form.height))")
            }
        }
        if list.isEmpty || list.contains("courts") {
            for use in Use.allCases where use.primary == .residential {
                for edition in BuildingEdition.allCases {
                    let asset=BuildingAsset(use,edition)
                    let name=asset.portrait(pattern:.housingCourt)
                    guard CataloguePortrait.key(name)==name else{continue}
                    try autoreleasepool {
                        var spec=BuildingForm(asset)
                        spec.court=HousingCourt(edition:edition)
                        var form=Exterior(spec)
                        form.landscaping()
                        let img=try screen.image(form.vertices,pitch:use.floors>11 ? 0.36:0.54)
                        try png(img,to:folder.appendingPathComponent(name+".png"))
                        peak=max(peak,form.count);total+=form.count
                        print("\(name) | \(form.count/3) faces")
                    }
                }
            }
        }
        for part in CampusUnit.allCases where !part.shared && (list.isEmpty || list.contains("campuses") || list.contains(part.rawValue)) {
            try autoreleasepool {
                var form=Exterior(BuildingForm(part))
                form.landscaping()
                let image=try screen.image(form.vertices,cars:[],pitch:part.floorCount>10 ? 0.321:0.44)
                try png(image,to:folder.appendingPathComponent(part.artwork+".png"))
                peak=max(peak,form.count);total+=form.count
                print("\(part.artwork) | \(form.count/3) faces")
            }
        }
        if list.isEmpty || list.contains("waterfront") {
            func maritime(_ shape:Exterior,_ id:String,_ pitch:Float)throws {
                // A catalogue thumbnail crops hidden piles at the waterline.
                let geometry=shape.vertices.map{v in V4(v.x,max(-0.52,v.y),v.z,v.w)}
                let image=try screen.image(geometry,cars:[],pitch:pitch)
                try png(image,to:folder.appendingPathComponent(id+".png"))
                peak=max(peak,shape.count);total+=shape.count
                print("\(id) | \(shape.count/3) faces")
            }
            for k in WharfKind.allCases {try autoreleasepool{try maritime(Exterior(wharf:k),"marine-"+k.rawValue,0.54)}}
            for k in SeaHull.allCases where k != .passengerCat {
                try autoreleasepool{try maritime(Exterior(hull:k,loaded:true),"marine-"+k.rawValue,0.36)}
            }
        }
        print("Model library | \(total/3) triangles | largest model \(peak) vertices")
    }
}

extension Exterior {
    /// Foliage proxy for portraits. The city replaces it with wind-animated
    /// tree meshes and opacity-mapped leaf clusters.
    mutating func landscaping() {
        for (i,tree) in trees.enumerated() {
            let size=tree.w
            post(tree.x,tree.z,tree.y,size*0.73+tree.y,size*0.024,Finish.cedar)
            for j in 0..<12 {
                let key=i*425+j*823
                let a=hashF(key+5)*Float.pi*2
                let t=hashF(key+32),r=0.216*sqrt(1-t)*size
                let p=tree.xyz3+V3(r*cos(a),size*(0.455+t*0.391),r*sin(a))
                let v=V3(0,size*0.14,0)
                tube(p-v,p,size*0.072,size*0.177,Finish.canopy,sides:6)
                tube(p,p+v,size*0.177,size*0.075,j%3==0 ? Finish.planted:Finish.canopy,sides:6,cap:Finish.planted)
            }
        }
    }
}
extension StudioLight {
    static func exhibit(_ model:VehicleModel,paint:FleetPaint,center:V3 = .zero,lod:Int=0)throws->Exhibit {
        let coach=CoachMesh(model,lod:lod)
        var vertices=coach.vertices
        for i in vertices.indices {
            let p=vertices[i].point,n=vertices[i].normal
            guard p.x.isFinite,p.y.isFinite,p.z.isFinite,n.x.isFinite,n.y.isFinite,n.z.isFinite else{throw Violation("photoError")}
            vertices[i].point=p+V4(center,0)
        }
        let color=paint == .privateUse ? model.portraitRGB:paint.color
        return Exhibit(vertices:vertices,pose:AutoInstance(model,paint:paint,rgb:color))
    }
    static func portraitKey(_ model:VehicleModel,_ paint:FleetPaint)->String {
        "fleet-"+model.rawValue+"-"+String(paint.rawValue)
    }
    static func bakeFleet(_ device:MTLDevice,_ args:[String])throws {
        let folder=URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let list=Set(args.dropFirst(3).map(CataloguePortrait.key))
        let screen=try StudioLight(device,size:list.contains("waterfront") ? 512:list.isEmpty || list.contains("courts") ? 768:1664)
        var total=0,peak=0
        for model in VehicleModel.allCases where list.isEmpty || list.contains(model.rawValue) || list.contains("all") {
            let all=model.paints
            for paint in all{
                try autoreleasepool {
                    let key=portraitKey(model,paint)
                    let obj=try exhibit(model,paint:paint)
                    let sculpt:Float=model.isRail ? -0.576:model.aerial ? -0.872:-0.817
                    let pitch:Float=model.isRail ? 0.154:model.aerial ? 0.363:0.242
                    let img=try screen.image([],cars:[obj],yaw:sculpt,pitch:pitch)
                    try png(img,to:folder.appendingPathComponent(key+".png"))
                    if list.contains("back"){
                        let reverse=try screen.image([],cars:[obj],yaw:2.247,pitch:0.271)
                        try png(reverse,to:folder.appendingPathComponent(key+"-back.png"))
                    }
                    if paint==model.portraitPaint {
                        peak=max(peak,obj.vertices.count);total+=obj.vertices.count
                        print("\(model.rawValue) | \(obj.vertices.count/3) triangles | \(all.count) liveries")
                    }
                }
            }
        }
        print("Garage | \(total/3) triangles | peak \(peak) vertices")
    }
}
