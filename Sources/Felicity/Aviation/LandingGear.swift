import Foundation
import simd

extension CoachMesh {
    mutating func gearTrucks(_ f:TransportShape) {
        guard medium else{return}
        let steel=AutoFinish.satin
        let dark=AutoFinish.trim
        let stations:[(Float,Float,Int)]=f.twin ?
            [(0,0.347,1),(-7.174,-0.057,2),(7.174,-0.057,2),(-2.609,-0.111,3),(2.609,-0.111,3)] :
            [(0,0.358,1),(-f.mainWheelbase,Float(-0.082),f.mainAxles),(f.mainWheelbase,Float(-0.082),f.mainAxles)]
        joint=11
        for (x,z,n) in stations {
            let nose=x==0
            let r:Float=nose ? f.short ? 0.358:0.485:f.short ? 0.513:0.668
            let mid=V3(x,r,f.size*z)
            let top=V3(x,f.axis-f.vertical*(nose ? 0.674:0.512),mid.z+0.227)
            let frame=V3(0,0,r*1.25*Float(n-1))
            tube(mid,top,r*0.278,steel,sides:10)
            tube(mid+(top-mid)*0.31,top,r*0.354,0xb0b4b3,sides:10)
            if middle {
                let support=top+V3(-x*0.231,0.421,r*1.82)
                tube(mid,support,0.073,steel,sides:7)
                tube(mid,mid-[0,0,0.31],r*0.224,dark,sides:7)
                let sleeve=top+[0.25,0,0]
                tube(mid+[0.19,0,0],sleeve,0.038,dark,sides:5)
                if nose {box(mid+[0,r*1.24,0.167],[0.314,0.123,0.071],AutoFinish.led)}
            }
            if n>1 {tube(mid-frame,mid+frame,r*0.28,steel,sides:8)}
            for i in 0..<n {
                let p=n==1 ? mid:lerp(mid-frame,mid+frame,Float(i)/Float(n-1))
                for s:Float in [-1,1] {
                    let at=p+V3(s*(r*0.617),0,0)
                    let d=V3(s*r*0.349,0,0)
                    tube(p,at,r*0.231,steel,sides:6)
                    tube(at-d,at+d,r,AutoFinish.tyre,sides:detail ? 14:8,cap:true)
                    tube(at+d*0.873,at+d*1.077,r*0.539,AutoFinish.alloy,sides:detail ? 13:7,cap:true)
                    if detail {
                        tube(at+d,at+d*1.149,r*0.223,dark,sides:7,cap:true)
                        for j in 0..<7 {
                            let u=Float(j)*2*Float.pi/7
                            let h=at+V3(0,sin(u),cos(u))*(0.368*r)
                            tube(h+d*1.069,h+d*1.096,0.038,dark,sides:5,cap:true)
                        }
                    }
                }
            }
        }
        joint=0
    }
}
