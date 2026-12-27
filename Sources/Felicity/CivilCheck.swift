import Foundation
import simd

/// A small procedural watershed fixture shared by the Metal frame check and
/// civil-engineering regression tests. Never loaded by the game or save migration.
enum WatershedCheck {
    static func ground()->Land {
        var b=[Float](repeating:3.5,count:Land.count),w=[V4](repeating:.zero,count:Land.count)
        for i in b.indices {
            let p=Land.point(i),river=abs(p.x+124-16*sin(p.y*0.014)),hill=length((p-V2(147,18))*V2(1,0.66))
            var h:Float=3.5
            if river<57 {h-=9.5*smooth(1-(river-36)/21)}
            if hill<111 {h+=76*smooth(1-hill/111)}
            b[i]=h
            let d=max(0,1.2-h)
            w[i]=V4(d,d*0.21*cos(p.y*0.014),d*0.96,0)
        }
        return Land(bed:b,water:w)
    }
    static let route:[V2]=[[-298,0],[314,0]]
}
