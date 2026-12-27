import Foundation
import simd
import FelicityContracts
import Metal

struct EcologyCell:Equatable,Sendable {
    var pollution=V4.zero
    var climate=V4(0,16,0,0)
    var amenity=V4(0.64,0.35,0,0.55)
    var soundLevel:Float{29+10*log10(1+max(0,climate.x)*1800)}
    var valid:Bool {
        simd_reduce_min(pollution)>=0 && simd_reduce_max(pollution)<=4 &&
        (0...16).contains(climate.x) && (-72...65).contains(climate.y) &&
        (0...1).contains(climate.z) && (0...1).contains(climate.w) &&
        simd_reduce_min(amenity)>=0 && simd_reduce_max(amenity)<3 &&
        [pollution,climate,amenity].allSatisfy{$0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite}
    }
}
struct EcologySource:Sendable {
    var emissions=V4.zero
    var use=V4.zero
    var land=V4.zero
}
struct FieldDomain:Codable,Equatable,Sendable {
    var x:Int,z:Int,width:Int,height:Int
    static let pitch:Float=64
    var count:Int{width*height}
    var valid:Bool {
        (1...512).contains(width) && (1...512).contains(height) && (-256...255).contains(x) &&
        (-256...255).contains(z) && x+width<=256 && z+height<=256
    }
    init(_ lots:[Lot],existing:FieldDomain?=nil) {
        var a=V2(repeating:16384),b=V2(repeating:-16384)
        for l in lots {a=simd_min(a,l.center);b=simd_max(b,l.center)}
        if lots.isEmpty {a=V2(-480,-480);b=V2(480,480)}
        a/=Self.pitch;b/=Self.pitch
        let x0=max(-256,Int(floor((a.x-12)/8))*8),y0=max(-256,Int(floor((a.y-12)/8))*8)
        let x1=min(256,Int(ceil((b.x+12)/8))*8),y1=min(256,Int(ceil((b.y+12)/8))*8)
        if let e=existing,e.x<=x0 && e.z<=y0 && e.width+e.x>=x1 && e.height+e.z>=y1 {self=e;return}
        x=min(x0,existing?.x ?? 256);z=min(y0,existing?.z ?? 256)
        width=max(x1,existing.map{$0.width+$0.x} ?? -256)-x
        height=max(y1,existing.map{$0.height+$0.z} ?? -256)-z
    }
    @inline(__always) func index(_ p:V2)->Int? {
        let u=Int(floor(p.x/Self.pitch))-x,v=Int(floor(p.y/Self.pitch))-z
        return u>=0 && v>=0 && u<width && v<height ? u+width*v:nil
    }
    func center(_ i:Int)->V2 {V2(Float(i%width+x)+0.5,Float(i/width+z)+0.5)*Self.pitch}
}
struct EcoField:Codable,Equatable,Sendable {
    var domain:FieldDomain
    var cells:[EcologyCell]=[]
    enum CodingKeys:String,CodingKey {case domain}
    func at(_ p:V2)->EcologyCell? {
        guard let i=domain.index(p),i<cells.count else{return nil}
        return cells[i]
    }
}
struct RoadEmission:Sendable {
    let road:Int
    let at:V2
    let attenuation:Float
    let meters:Float
    let designSpeed:Float
}
enum WeatherKind:String,CaseIterable,Codable,Sendable {
    case sunshine,cloudy,mist,rainfall,hail,blizzard,thunderstorm,snowfall
}
extension Environment {
    var state:WeatherKind {
        if let lockedWeather {return lockedWeather}
        if temperature<1.65 && wet>0.33 {return wet>0.69 && velocity>13 ? .blizzard:.snowfall}
        if temperature<8 && wet>0.82 {return .hail}
        if wet>0.85 {return .thunderstorm}
        if wet>0.34 {return .rainfall}
        if wet>0.20 && velocity<4 {return .mist}
        return wet>0.12 ? .cloudy:.sunshine
    }
    var velocity:Float{windspeed ?? 6.2}
    func local(_ p:V2)->EcologyCell{
        if let e=fields?.at(p){return e}
        return EcologyCell(pollution:V4(RegionalGrid.inCore(p) ? air[Self.key(p)]:0,0,0,0),climate:V4(0,temperature,snow,0))
    }
    mutating func transport(_ lots:[Lot],land:Land,graph:StreetGraph,hour:Int,traffic:[Int:Int],fire:Emergency?,policy:EnvironmentalPolicy=EnvironmentalPolicy())throws {
        let existing=fields
        let region=FieldDomain(lots,existing:existing?.domain)
        guard region.valid else {throw Violation("capacity")}
        var inputs=Array(repeating:EcologySource(),count:region.count)
        var prior:[EcologyCell]
        if let old=existing,old.domain==region,old.cells.count==region.count{prior=old.cells}
        else{
            prior=Array(repeating:EcologyCell(),count:region.count)
            for i in prior.indices {prior[i]=local(region.center(i))}
        }
        for i in inputs.indices {
            let p=region.center(i),h=land.h(p)
            let w=land.fluid(p)
            let water=clamp(w.x*2,0,1)
            var biomass=clamp(0.12+noise(p/106)*0.86,0,1)*(1-water)
            let ink=land.region.surface.sample(p)
            if ink != 0 {
                let cover=ink&15
                if cover==Cover.grass.rawValue {biomass=0.91*(1-water)}
                else if cover>0 {biomass=0}
                else if (ink>>4)&15==Deposit.forest.rawValue {biomass=max(biomass,Float((ink>>8)&255)/255*(1-water))}
            }
            let control=policy.at(p)
            // Remediation removes a share of legacy deposits per simulated
            // hour. Tracer in actual water is treated at the outfall.
            prior[i].pollution.y*=1-(1-control.y)*0.021
            prior[i].pollution.z*=1-(1-control.w)*0.014
            inputs[i].land=V4(h,water,min(4,w.w/max(w.x,0.01)),biomass)
        }
        for site in fires?.sites ?? [] where site.burning {
            if let i=region.index(site.point){
                inputs[i].use.w=max(inputs[i].use.w,site.heat)
                inputs[i].emissions.x+=site.heat*min(2,site.radius/36)
            }
        }
        for source in graph.emissions {
            guard let i=region.index(source.at) else{continue}
            let load=Float(traffic[source.road] ?? 0)
            let q=min(1.4,load*0.017+0.01)*source.meters/64
            let control=policy.at(source.at)
            inputs[i].emissions+=V4(q*0.025*control.x,q*0.32*source.designSpeed*control.z,source.attenuation,q*0.1)
        }
        for l in lots where l.active && l.born+3<=hour {
            guard let i=region.index(l.center) else{continue}
            let pop=Float(l.residents+l.workers)*0.0025
            inputs[i].use.x+=pop
            inputs[i].emissions.w+=pop*0.18
            let control=policy.factors(l.district)
            let e=(l.industry?.pollution ?? 1)/Float(l.level)
            switch l.kind {
            case .power,.wind,.solar,.port,.works:
                let impact=l.siteEmissions
                inputs[i].emissions+=V4(impact.x*control.x,impact.z*control.z,0,impact.w)
                inputs[i].use.z+=impact.y*control.y
            case .garbage:inputs[i].use.z+=0.029*e*control.y;inputs[i].use.y+=0.37
            case .station,.airport,.stadium,.leisure:inputs[i].emissions.y+=control.z*(l.kind == .airport ? 3:0.48)
            case .park,.eco:inputs[i].emissions.z+=0.35;inputs[i].land.w=1;inputs[i].use.y+=0.34
            case .clinic,.fire,.police,.university,.school,.middleSchool,.seniorHigh,.kindergarten,.shelter:inputs[i].use.y+=0.94
            default:inputs[i].emissions.y+=pop*0.043*control.z
            }
            if l.precinct == .forestry || l.precinct == .reserve {inputs[i].land.w=1;inputs[i].emissions.z+=0.5}
        }
        let warm=V4(temperature,newSnow*0.117,sun(hour).w,state == .thunderstorm ? 0.28:0)
        let breeze=V4(wind.x,wind.y,velocity,wet)
        let cells=try EcologicalCompute.shared.get().solve(region,hour:hour,prior:prior,inputs:inputs,breeze:breeze,weather:warm)
        fields=EcoField(domain:region,cells:cells)
        // Keep the small legacy air overlay for old municipal inspectors.
        for j in 0..<32 {for i in 0..<32 {
            let p=V2(Float(i)*64-992,Float(j)*64-992)
            if let k=region.index(p) {air[i+j*32]=cells[k].pollution.x}
        }}
    }
}
private final class EcologicalCompute:@unchecked Sendable {
    static let shared=Result{try EcologicalCompute()}
    private let lock=NSLock()
    private let pipeline:MTLComputePipelineState
    private let device:MTLDevice
    private var buffers=[MTLBuffer]()
    private var backend:Queue4?
    init()throws{
        guard let d=MTLCreateSystemDefaultDevice() else {throw Violation("gpu")}
        device=d
        pipeline=try GPU.library(d).compute("ecology")
    }
    func solve(_ domain:FieldDomain,hour:Int,prior:[EcologyCell],inputs:[EcologySource],breeze:V4,weather:V4)throws->[EcologyCell] {
        try lock.withLock {
            let bytes=domain.count*MemoryLayout<EcologyCell>.stride
            if buffers.first?.length ?? 0 < bytes {
                buffers=[]
                for i in 0..<4 {
                    guard let b=device.makeBuffer(length:i==3 ? 256:bytes,options:.storageModeShared) else{throw Violation("capacity")}
                    b.label="Fields / \(i)";buffers.append(b)
                }
                backend=try Queue4(device,resources:buffers)
            }
            guard buffers.count==4 && prior.count==domain.count && inputs.count==domain.count else{throw Violation("capacity")}
            buffers[0].put(prior);buffers[1].put(inputs)
            let data=SIMD4(Int32(domain.width),Int32(domain.height),Int32(hour),0)
            buffers[3].put([unsafeBitCast(data,to:V4.self),breeze,weather])
            let size=MTLSize(width:domain.width,height:domain.height,depth:1)
            let block=MTLSize(width:16,height:8,depth:1)
            guard let backend else{throw Violation("gpu")}
            try backend.run(pipeline,[buffers],size,block)
            return buffers[2].array(EcologyCell.self,count:domain.count)
        }
    }
}
