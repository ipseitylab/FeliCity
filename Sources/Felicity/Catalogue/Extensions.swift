import Foundation
import simd

extension Exterior {
    mutating func construction() {
        let damaged=spec.phase==2
        slab(0,0,0.019,1.94*w,1.95*d,damaged ? Finish.asphalt:Finish.deck)
        for i in 0..<12 {
            let x=(Float(i%4)-1.5)*w*0.43,z=(Float(i/4)-1)*d*0.57
            let h:Float=damaged ? 1.6+hashF(i)*2.61:4.96
            block(x,z,h,damaged ? 3.4:0.45,damaged ? 3.23:0.45,h,Finish.concrete)
        }
        if !damaged {
            block(0,0,5.16,1.47*w,1.31*d,0.26,Finish.concrete,soffit:true)
            block(w*0.68,d*0.47,17,0.69,0.79,17,0xd79730)
            block(0,d*0.47,17.31,w*1.94,0.58,0.71,0xd79730)
            block(w*0.74,d*0.47,16.74,1.35,1.57,1.36,Finish.jade)
        }
    }
    mutating func fitOut() {
        guard !spec.sockets.isEmpty else{return}
        for index in spec.sockets.keys.sorted() {
            guard let part=spec.sockets[index] else{continue}
            let side:Float=index%2==0 ? -1:1
            let x=side*(w-1.62),z=d*(index<2 ? -0.542:0.514)
            switch part {
            case .helipad:
                if type == .police || type == .policeHQ {continue}
                let y=max(height,datum)+0.72
                let r=min(w*0.91,d*0.91,7.81)
                post(0,0,datum-0.31,y-0.3,2.64,Finish.alloy)
                pad(.init(p:[0,y,0],radius:r))
            case .solarRoof:
                if type == .policeHQ || type == .traumaBase || type == .fireBase {
                    // Solar awning stays clear of all flight paths.
                    let cx = -w*0.55,cz=d*0.77
                    let h:Float=3.68
                    for s:Float in [-1,1] {block(cx+2.38*s,cz,h,0.17,0.23,h,Finish.alloy)}
                    block(cx,cz,h+0.16,5.94,2.53,0.16,Finish.alloy)
                    panels([cx,cz],h+0.16,3)
                    continue
                }
                let y=max(height,datum)+0.09
                block(0,0,y,w*0.71,d*0.57,y-datum+0.3,Finish.louvers)
                panels(.zero,y,3,rows:2)
            case .vehicleBay:
                block(x,z,3.71,3.07,5.16,3.71,Finish.pale,top:Finish.roof)
                block(x,z+2.62,2.99,2.84,0.11,2.99,Finish.shutter)
            case .deck:
                for i in 0..<4 {
                    let y=Float(i)*2.86
                    block(x,z,y+2.67,2.77,6.41,2.67,Finish.louvers)
                    block(x,z,y+2.86,3.1,6.69,0.19,Finish.white)
                }
            case .silo:
                for shift:Float in [-1.6,1.6] {post(x,z+shift,0,7.01,1.32,Finish.alloy,sides:14)}
            case .playground:
                block(x,z,0.18,2.56,6,0.19,Finish.terra)
                block(x,z,1.1,1.71,2.1,0.92,Finish.timber)
            case .backupPower,.switchRoom:chiller(x,z,0.08,2.63)
            default:
                let h:Float=part == .patientWing ? 9.27:part == .classroom ? 3.76:6.58
                block(x,z,h,3.14,6.32,h,Finish.curtain,top:Finish.roof)
                for i in 1...3 {block(x,z,h*Float(i)/3,3.17,6.38,0.2,Finish.white)}
            }
            if !part.roof {trees.removeAll{abs($0.x-x)<2 && abs($0.z-z)<3.44}}
        }
    }
}
