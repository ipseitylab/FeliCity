import simd
import Foundation

struct AutoInstance:Sendable {
    var origin,hue,motion:V4
    init(_ model:VehicleModel,_ point:V3 = .zero,dir:V2=[0,1],slope:Float=0,velocity:Float=0,
         paint:FleetPaint = .privateUse,rgb:Int=0,distance:Float=0,time:Float=0,route:Int=0,bend:Float=0,
         interior:PassengerInterior=PassengerInterior(),flipped:Bool=false,
         carOffset:Float=0,longPlatform:Bool=false) {
        let color=rgb>0 ? rgb:paint.color
        origin=V4(point,dir.x)
        hue=V4(dir.y,Float(color),slope,velocity)
        let custom:Float
        if paint == .cityTaxi {custom=CoachProfile(model).height+0.068}
        else if model.isRail {
            let mask=interior.door==0 ? 0:model.doorMask(carOffset,flipped:flipped,platform:longPlatform ? 220:132)
            custom=Float(512+mask+(model.expressDoors ? 16:0))
        }
        else if model.group == .busFleet {custom=Float(max(1,(route>0 ? route:28)%1000))*(model.articulatedBus ? -1:1)}
        else if model == .tractorTrailer {custom = -2048}
        else if model == .courierMoto || model == .courierScooter {custom = -4096}
        else {custom=model.long}
        let state:Float
        if model.isRail {
            let signed=interior.packed(reversed:flipped)
            state=copysign(262144+abs(signed),signed)
        }else if model.group == .busFleet {state=interior.packed()}
        else {state=time}
        motion=V4(Float(paint.rawValue)+0.5+bend*0.5,distance,state,custom)
    }
}
extension VehicleModel {
    static let lacquer=[0xf2efea,0x96a2aa,0x20252a,0xf4f5f0,0x475669,0xc4cbd0,0xb52829,0x93b1aa,
                        0x276597,0x534f4e,0xdcd3be,0x3b615c,0x8b7778,0xf1f3f5,0x373c41,0x36486b,
                        0xc6784c,0xd7dadb,0x94adcb,0xefe7d1,0x282c33,0xdeaf41,0x94313a,0xe3e7e9]
    var portraitRGB:Int {
        switch self {
        case .cirrus:0x577c95
        case .estuary:0xc9cecf
        case .swiftback:0x962c35
        case .citrine:0x9cbab2
        case .vector:0x324d55
        case .prism:0x999fa7
        case .solace:0x374158
        case .lagoon:0x355077
        case .airLift:0xe4e9ef
        case .boxTruck:0xb3c2cc
        case .voltTruck:0x497980
        default:portraitPaint.color
        }
    }
    func rgb(_ seed:Int,paint:FleetPaint)->Int {
        if paint != .privateUse {return paint.color}
        if self == .prism {return seed%3==0 ? 0x45484e:0x969da3}
        let p=Self.lacquer
        return p[min(p.count-1,Int(hashF(seed &* 1703 &+ 53)*Float(p.count)))]
    }
}
