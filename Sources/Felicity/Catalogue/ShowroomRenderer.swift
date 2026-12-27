import Foundation
import simd
import Metal
import CoreGraphics
import FelicityContracts

struct PortraitRequest:Equatable,Sendable {
    var subject:Exhibition
    var yaw:Float = -0.82
    var pitch:Float = 0.27
    var light:Float=0
    var brightness:Float=1
    var zoom:Float=1
    var center:V2 = .zero
    var tone:Int?
    var stock:Int?
    var pads:[VehicleModel]=[]
    var building:BuildingForm?
    var apron:FlightLine?
    var shift=0
    var englishSigns=false
    init(_ thing:Exhibition) {
        subject=thing
        switch thing {
        case let .building(asset):
            yaw=asset.leisureView?.yaw ?? -0.62
            pitch=asset.leisureView?.pitch ?? (asset.aircraft>0 ? 0.534:asset.floors>10 ? 0.327:0.433)
        case let .vehicle(model,_):
            pitch=model.aerial ? 0.349:model.isRail ? 0.203:0.245
            if model.isRail {yaw = -0.571}
        }
    }
}

/// One session per open window. Reuse the texture table, triangle buffers and
/// targets across rotations. Superseded drag samples exit before GPU encode.
actor ShowroomRenderer {
    private var renderer:StudioLight?
    private var item:StudioLight.Model?
    private var previous:PortraitRequest?
    private let materials:Materials
    init(materials:Materials) {self.materials=materials}
    private static func support(_ source:[V4])->[V4] {
        if source.count<=2048{return source}
        // The lens needs the boundary only. Bin extrema in fixed slices, which
        // bounds CPU work during an orbit even for complex hospital campuses.
        var lo=V3(repeating:Float.infinity),hi = -lo
        for v in source {lo=simd_min(lo,v.xyz3);hi=simd_max(hi,v.xyz3)}
        let q:Float=9.9999
        let scale=V3(repeating:q)/simd_max(hi-lo,V3(repeating:0.0001))
        let high=V3(repeating:Float.infinity),low = -high
        var minima=Array(repeating:high,count:1000)
        var maxima=Array(repeating:low,count:1000)
        for v in source {
            let a=(v.xyz3-lo)*scale
            let index=clamp(Int(a.x),0,9)+10*clamp(Int(a.y),0,9)+100*clamp(Int(a.z),0,9)
            minima[index]=simd_min(minima[index],v.xyz3)
            maxima[index]=simd_max(maxima[index],v.xyz3)
        }
        var result=[V4]()
        for i in minima.indices where minima[i].x.isFinite {
            let a=minima[i],b=maxima[i]
            if a==b {result.append(V4(a,1));continue}
            for k in 0...7 {result.append(V4(k&1==0 ? a.x:b.x,k&2==0 ? a.y:b.y,k&4==0 ? a.z:b.z,1))}
        }
        return result
    }
    private func mesh(_ request:PortraitRequest,using r:StudioLight)throws->StudioLight.Model {
        let result:StudioLight.Model
        switch request.subject {
        case let .building(asset):
            var form=Exterior(request.building ?? BuildingForm(asset))
            let line=request.apron ?? asset.flightLine
            form.landscaping()
            let jets=try form.stands.enumerated().compactMap {index,spot -> StudioLight.Exhibit? in
                guard let model=line.assigned(index,from:request.pads,shift:request.shift) else{return nil}
                return try StudioLight.exhibit(model,paint:asset.airDuty.paint,
                                               center:spot.p+V3(0,0.067,0))
            }
            result=try r.uploadMesh(form.vertices,cars:jets+form.dispatchExhibits(request.stock))
        case let .vehicle(model,paint):
            result=try r.uploadMesh([],cars:[StudioLight.exhibit(model,paint:paint)])
        }
        var distilled=result
        distilled.bounds=Self.support(result.bounds)
        return distilled
    }
    func render(_ request:PortraitRequest)throws->CGImage {
        try Task.checkCancellation()
        guard let device=materials.textures.first?.device else{throw Violation("gpu")}
        let r=try renderer ?? StudioLight(device,size:1792,materials:materials)
        renderer=r
        var reload=previous?.stock != request.stock || previous?.subject != request.subject || previous?.pads != request.pads
            || previous?.building != request.building || previous?.apron != request.apron || previous?.shift != request.shift
        if case let .vehicle(car,_)=request.subject,case let .vehicle(before,_)=previous?.subject,car==before{reload=false}
        if item==nil || reload {
            try Task.checkCancellation()
            item=try mesh(request,using:r)
        }
        previous=request
        try Task.checkCancellation()
        guard var model=item else{throw Violation("photoError")}
        if case let .vehicle(spec,paint)=request.subject {
            let tone=paint == .privateUse ? (request.tone ?? spec.portraitRGB):paint.color
            model.instances[0]=AutoInstance(spec,paint:paint,rgb:tone)
        }
        var lens=StudioLight.camera(model.bounds,yaw:request.yaw,pitch:request.pitch,aspect:4.0/3,
                                    margin:0.901*request.zoom,light:request.light,exposure:request.brightness,pan:request.center)
        lens.key.w = request.englishSigns ? 0:1
        return try autoreleasepool{try r.expose(model,lens:lens,receiver:true)}
    }
}
