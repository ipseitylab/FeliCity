import Foundation
import simd
import FelicityContracts

enum WaterControl:String,CaseIterable,Codable,Sendable {
    case spring,freshOutlet,pollutingOutlet,drainPump,tideGate,spillway
}
struct WaterWorks:Codable,Sendable,Equatable {
    var id:Int,type:WaterControl,start:V2,end:V2
    var radius:Float=18,rate:Float=260
    var crest:Float=4,opening:Float=0.5
    var energy:Int?
    var operating=true
    var lastVolume:Double=0,lastOutput:Float=0
    var valid:Bool {
        id>0 && id<1_000_000_000 && [start,end].allSatisfy{abs($0.x)<WorldScale.half && abs($0.y)<WorldScale.half} &&
        (4...160).contains(radius) && (0...1000000).contains(rate) && (-50...215).contains(crest)
         && (0...1).contains(opening) && lastVolume.isFinite && abs(lastVolume)<=1_000_001 &&
         (0...1e9).contains(lastOutput) && (1..<1_000_000_000).contains(energy ?? 1) &&
         (type != .spillway || (12...650).contains(distance(start,end)))
    }
    var midpoint:V2{(start+end)*0.5}
    var axis:V2{perp(unit(end-start))}
    var forebay:V2{midpoint+axis*(radius+12)}
    var tailrace:V2{midpoint-axis*(radius+12)}
}
struct WaterVariation:Sendable,Equatable,Codable {
    var supplied:Double=0,removed:Double=0,through:Double=0
    var hydroKWh:Double=0
    var tracer:Double=0
    var rounding:Double=0
}
extension Land {
    struct Port {
        var point:V2
        var volume:Double
        var mass:Double
        var area:Double
    }
    func columns(_ center:V2,radius:Float)->[Port] {
        var result=[Port]()
        let isCore=RegionalGrid.inCore(center),spacing:Float=isCore ? 4:8
        let last=Int(ceil(radius/spacing))
        let origin:V2
        if isCore {origin=Self.point(Self.index(center))}
        else{
            let id=RegionalGrid.page(center)
            origin=RegionalWater.center(RegionalWater.cell(center,key:id),key:id)
        }
        for dy in -last...last {
            for dx in -last...last {
                let p=origin+V2(Float(dx),Float(dy))*spacing
                if distance_squared(center,p)>radius*radius || isCore != RegionalGrid.inCore(p)
                    || simd_reduce_max(abs(p))>=WorldScale.half{continue}
                let f=fluid(p),a=Double(spacing*spacing)
                result.append(Port(point:p,volume:Double(f.x)*a,mass:Double(f.w)*a,area:a))
            }
        }
        return result
    }
    mutating func exchangeWater(_ region:[Port],volume:Double,tracer:Float=0)throws->(value:Double,mass:Double) {
        if abs(volume)<0.000001{return (0,0)}
        let draining=volume<0
        let total=region.reduce(0.0){$0+(draining ? $1.volume:max(0,$1.area*52-$1.volume))}
        if total<=0{return (0,0)}
        let share=min(1,abs(volume)/total)
        var transferred:Double=0,debris:Double=0
        for column in region {
            let available=draining ? column.volume:max(0,52*column.area-column.volume)
            let request=Int64((available*share*1e6).rounded(.down))
            if request<=0 {continue}
            let p=column.point
            if !RegionalGrid.inCore(p) && outerWater.blocks.count>=RegionalWater.maximum && outerWater.blocks[RegionalGrid.page(p)]==nil{throw Violation("capacity")}
            meterWater(DrawWater(point:p,amount:draining ? -request:request,contaminant:tracer))
            let current=fluid(p)
            transferred+=Double(current.x)*column.area-column.volume
            debris+=Double(current.w)*column.area-column.mass
        }
        return (transferred,debris)
    }
    mutating func operate(_ device:inout WaterWorks,hour:Int,audit:inout WaterVariation)throws {
        device.lastVolume=0;device.lastOutput=0
        guard device.operating else{return}
        let cap=Double(device.rate)
        let region=columns(device.start,radius:device.radius)
        let delta:Double
        var pollutant:Float=0
        switch device.type {
        case .spring:
            let shortfall=max(0,Double(device.crest-surface(device.start)))
            delta=min(cap,region.reduce(0){$0+$1.area}*shortfall)
        case .freshOutlet:delta=cap
        case .pollutingOutlet:delta=cap;pollutant=0.76
        case .drainPump:delta = -cap
        case .tideGate:
            let target=Double(device.crest)+sin(Double(hour)*2*Double.pi/12.4206)*Double(device.opening)*2.4
            let error=region.reduce(0.0){$0+max(0,target-Double(h($1.point)))*$1.area-$1.volume}
            delta=clamp(error,-cap,cap)
        case .spillway:
            let a=device.forebay,b=device.tailrace
            let above=surface(a),below=surface(b)
            let head=max(0,above-below)
            let pond=columns(a,radius:device.radius),pool=columns(b,radius:device.radius)
            let depth=pond.reduce(0.0){$0+$1.volume}
            let room=pool.reduce(0.0){$0+max(0,$1.area*52-$1.volume)}
            guard depth>0,head>0.03,room>0 else{return}
            let area=Double(min(20,distance(device.start,device.end)*0.1)*device.opening)
            let turbine=0.64*area*sqrt(2*9.81*Double(head))*3600
            let overflow=Double(max(0,above-device.crest))*Double(distance(device.start,device.end))*5280
            let actual=min(cap,depth,room,turbine+overflow)
            let source=try exchangeWater(pond,volume:-actual)
            let concentration=Float(max(0,source.mass/min(-0.0001,source.value)))
            let output=try exchangeWater(pool,volume:-source.value,tracer:concentration)
            let power=Float(9.81*Double(head)*min(turbine,output.value)*0.878/3600)
            device.lastOutput=power;device.lastVolume=output.value
            audit.through+=output.value;audit.hydroKWh+=Double(power)
            audit.rounding+=source.value+output.value
            return
        }
        let measured=try exchangeWater(region,volume:delta,tracer:pollutant)
        device.lastVolume=measured.value
        if measured.value>=0 {audit.supplied+=measured.value}else{audit.removed-=measured.value}
        audit.tracer+=measured.mass
    }
}
extension City {
    mutating func regulateWater()throws {
        guard !land.devices.isEmpty else{if town.turbinePower != nil{town.turbinePower=nil};return}
        var devices=land.devices,event=WaterVariation(),generators=[Int:Float]()
        for i in devices.indices {
            try land.operate(&devices[i],hour:town.hour,audit:&event)
            if let id=devices[i].energy {generators[id,default:0]+=devices[i].lastOutput}
        }
        town.turbinePower=generators
        land.waterMeter=event;land.devices=devices
    }
}
extension GroundSurface {
    mutating func levees(_ works:[WaterWorks]){
        for p in works where p.type == .spillway {
            let edge=p.end-p.start
            func wall(_ q:V2,_ h:Float)->Float {
                let u=clamp(dot(q-p.start,edge)/max(length_squared(edge),0.01),0,1)
                let d=distance(q,p.start+u*edge)
                return mixF(h,max(h,p.crest),1-smooth((d-2.9)/3.4))
            }
            region.edit(p.start,p.end,8,core:heights,wall)
            Land.box(p.start,p.end,8){i,q in heights[i]=wall(q,heights[i])}
        }
    }
}
extension Geometry {
    mutating func waterEquipment(_ land:Land) {
        for site in land.devices {
            let p=site.start,d=site.end-p
            if site.type == .spillway {
                let normal=site.axis
                let length=max(12,distance(site.start,site.end))
                let count=max(2,Int(round(length/7.2)))
                func q(_ u:Float,_ side:Float,_ height:Float)->V3 {xyz(p+d*u+side*normal,site.crest+height)}
                for i in 0..<count {
                    let a=Float(i)/Float(count),b=Float(i+1)/Float(count)
                    quad(q(a,-3,0.12),q(a,3,0.12),q(b,3,0.12),q(b,-3,0.12),0x99968f)
                    for side:Float in [-1,1] {
                        quad(q(a,side*3,0.12),q(b,side*3,0.12),q(b,side*6,-18),q(a,side*6,-18),0x837f79)
                        stripe(q(a,side*2.74,0.8),q(b,side*2.74,0.8),0.16,0xc6c5be)
                        let at=q(a,side*2.74,0)
                        post(at.plane,at.y,at.y+0.9,0.10,0x5c605f)
                    }
                    let column=q(a,0,0)
                    post(column.plane,column.y,column.y+4.2,0.51,0x9c978b)
                    quad(q(a,-0.36,4),q(b,-0.36,4),q(b,0.36,4),q(a,0.36,4),0xe1aa3b)
                }
            }else{
                let h=max(land.h(p),land.surface(p))
                post(p,h-2,h+0.55,0.56,0x65696a)
                post(p,h+0.55,h+1.05,0.61,0xd68e45)
                post(p,h+1.05,h+1.82,0.069,0xe6d9bf)
            }
        }
    }
}
