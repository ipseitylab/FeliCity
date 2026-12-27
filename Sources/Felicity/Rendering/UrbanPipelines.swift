import Metal
import simd
import Foundation
import FelicityContracts

struct UrbanBuffers {
    let stock,spans,bands,poles,sites,library:MTLBuffer
    let siteCount:Int
    let pads:[ParkedRotor]
    let dispatch:[DispatchSite]
    let launchSites:[LaunchSite]
    let buildings,roads,fixtures:Int
    var bytes:Int{stock.allocatedSize+spans.allocatedSize+bands.allocatedSize+poles.allocatedSize+sites.allocatedSize+library.allocatedSize}
    init(_ device:MTLDevice,_ data:Neighborhood)throws {
        func upload<T>(_ values:[T],_ label:String)throws->MTLBuffer{
            guard let b=device.makeBuffer(length:max(64,values.count*MemoryLayout<T>.stride),options:.storageModeShared) else{throw Violation("capacity")}
            b.put(values);b.label=label;return b
        }
        var packedSites=[LibrarySite]()
        packedSites.reserveCapacity(data.library.sites.count)
        let civicLimit:UInt32=60*32
        // Only the leading packet of each building may emit the far proxy.
        // Its vertices precede the original, shared, three-tier stream.
        var proxies=[UInt32:UInt32]()
        for model in data.library.keys.values {proxies[model.spans.x]=model.proxyCount}
        // Reserve the high byte of each bounded LOD count for one colour
        // component. This keeps a 48-byte instance and a shared mesh atlas.
        func appendSite(_ site:LibrarySite,index:Int) {
            var output=site
            output.spans.y |= (proxies[site.spans.x] ?? 0)<<16
            if let rgb=data.library.repaints[index] {
                output.spans.y |= ((rgb>>16)&255)<<24
                output.spans.z |= ((rgb>>8)&255)<<24
                output.spans.w |= (rgb&255)<<24
            }
            packedSites.append(output)
        }
        for (index,site) in data.library.sites.enumerated() {
            if site.spans.w<=civicLimit {
                if site.spans.w>0 {appendSite(site,index:index)}
            } else {
                var start:UInt32=0
                while start<site.spans.w {
                    var batch=site
                    batch.spans.x &+= start
                    batch.spans.y=min(civicLimit,site.spans.y>start ? site.spans.y-start:0)
                    batch.spans.z=min(civicLimit,site.spans.z>start ? site.spans.z-start:0)
                    batch.spans.w=min(civicLimit,site.spans.w-start)
                    appendSite(batch,index:index)
                    start &+= civicLimit
                }
            }
        }
        var packedSpans=[SpanGeometry]()
        packedSpans.reserveCapacity(data.roadways.count)
        let spanLimit:UInt32=512
        for span in data.roadways {
            if span.shape.y<=spanLimit {
                if span.shape.y>0 {packedSpans.append(span)}
            } else {
                var start:UInt32=0
                while start<span.shape.y {
                    var chunk=span
                    chunk.shape.x &+= start
                    chunk.shape.y=min(spanLimit,span.shape.y-start)
                    packedSpans.append(chunk)
                    start &+= spanLimit
                }
            }
        }
        sites=try upload(packedSites,"Building placements")
        library=try data.library.mesh.shared(device)
        launchSites=data.library.launchSites
        dispatch=data.library.dispatch;pads=data.library.pads;siteCount=packedSites.count
        stock=try upload(data.stock,"Exterior envelopes")
        spans=try upload(packedSpans,"Swept road sections")
        bands=try upload(data.profile,"Cross section library")
        poles=try upload(data.lampPosts,"Street furniture")
        buildings=data.stock.count;roads=packedSpans.count;fixtures=data.lampPosts.count
    }
}
struct UrbanPipelines {
    let surface,surfaceDay,depth:[MTLRenderPipelineState]
    init(_ lib:MetalProgram)throws {
        func mesh(_ name:String,shadow:Bool,day:Bool=false)throws->MTLRenderPipelineState {
            let light=switch name {
            case "block":day ? "blockDayLight":"blockLight"
            case "civic":day ? "civicDayLight":"civicLight"
            default:"streetLight"
            }
            return try lib.render(name+"Object",mesh:name+"Mesh",fragment:shadow ? nil:light,output:shadow ? .depth:.lit)
        }
        surface=try ["block","span","pole","civic"].map{try mesh($0,shadow:false)}
        surfaceDay=[try mesh("block",shadow:false,day:true),surface[1],surface[2],try mesh("civic",shadow:false,day:true)]
        depth=try ["block","span","pole","civic"].map{try mesh($0,shadow:true)}
    }
    func draw(_ enc:DrawPass,city:UrbanBuffers,frame:inout FrameData,shadow:Bool){
        if city.buildings+city.roads+city.fixtures+city.siteCount==0{return}
        let pipelines=shadow ? depth:(frame.clearDay ? surfaceDay:surface)
        enc.uniform(frame,0,[.object,.mesh])
        @inline(__always) func submit(_ i:Int,_ count:Int,_ primary:MTLBuffer,_ extra:MTLBuffer?=nil) {
            guard count>0 else{return}
            enc.gpu.setRenderPipelineState(pipelines[i])
            enc.buffer(primary,1,.object)
            enc.uniform(SIMD4<UInt32>(UInt32(count),0,0,0),2,.object)
            enc.buffer(primary,1,.mesh)
            if let extra {enc.buffer(extra,2,.mesh)}
            enc.gpu.drawMeshThreadgroups(threadgroupsPerGrid:MTLSize(width:(count+31)/32,height:1,depth:1),
                       threadsPerObjectThreadgroup:MTLSize(width:32,height:1,depth:1),
                       threadsPerMeshThreadgroup:MTLSize(width:64,height:1,depth:1))
        }
        submit(0,city.buildings,city.stock)
        submit(1,city.roads,city.spans,city.bands)
        submit(2,city.fixtures,city.poles)
        submit(3,city.siteCount,city.sites,city.library)
    }
}
enum LightCensus {
    // Each occupied cluster stores a packed range. No overlapping lights are overwritten.
    static func clusters(_ street:[V3],shelters:[StopPost]=[])->[V4] {
        var locations=street
        for post in shelters where post.canopy {
            let edge=perp(post.front)
            if let rapid=post.rapid {
                let side:Float=rapid.left ? -1:1
                for m:Float in [-10,-6,-2,2,6,10] {
                    locations.append(post.origin+xyz(post.front*m+edge*(side*0.58*rapid.moduleScale),3.237+post.grade*m))
                }
            }else {
                for m:Float in [-4.87,-2.17] {
                    locations.append(post.origin+xyz(post.front*m+edge*(0.36*post.coverScale),2.612+post.grade*m))
                }
            }
        }
        if locations.isEmpty {return [V4(0,0,16,0),.zero]}
        var lower=locations[0].plane,upper=lower
        for p in locations {lower=simd_min(lower,p.plane);upper=simd_max(upper,p.plane)}
        let delta=upper-lower
        let step=max(18,ceil(simd_reduce_max(delta)/840))
        let w=Int(delta.x/step)+1,h=Int(delta.y/step)+1
        var buffer=[V4](repeating:.zero,count:2+w*h+locations.count)
        buffer[0]=V4(lower.x,lower.y,step,Float(w))
        buffer[1]=V4(Float(h),Float(locations.count),0,0)
        func index(_ p:V3)->Int {
            let v=(p.plane-lower)/step
            return clamp(Int(v.x),0,w-1)+clamp(Int(v.y),0,h-1)*w+2
        }
        for p in locations {buffer[index(p)].y+=1}
        var offset=w*h+2
        for i in 2..<offset {buffer[i].x=Float(offset);offset+=Int(buffer[i].y);buffer[i].y=0}
        for (i,p) in locations.enumerated() {
            let j=index(p),base=Int(buffer[j].x+buffer[j].y)
            buffer[base]=V4(p,i<street.count ? 1:2);buffer[j].y+=1
        }
        return buffer
    }
}
