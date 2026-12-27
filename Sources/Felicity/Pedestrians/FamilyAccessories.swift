import Foundation
import simd

enum Pushchair {
    static func wheel(_ index:Int)->V3 {
        index==0 ? [0,0.139,0.526]:[0,0.089,1.205]
    }
}
extension PersonMesh {
    mutating func walkingStick() {
        cord([0,0.016,0],[0,0.843,0],0.011,Hardware.nickel,0,sides:8)
        cord([0,0.111,0],[0,0.761,0],0.013,0x4d453d,0,sides:8)
        cord([0,0.009,0],[0,0.047,0],0.021,Hardware.rubber,0,sides:7)
        oval([0,0.012,0],[0.023,0.013,0.023],Hardware.rubber,0,7)
        pipe([0,0.811,0],[0,0.864,0],[0,0.869,0.049],0.016,0x67452f,0)
        cord([0,0.867,-0.077],[0,0.867,0.064],0.019,0x392e24,0,sides:8)
        if close {cord([0,0.78,0],[0,0.797,0],0.016,Hardware.brass,0,sides:8)}
    }
    mutating func pushchair() {
        let n=close ? 16:middle ? 10:6
        let base=Pushchair.wheel(0),front=Pushchair.wheel(1)
        for s:Float in [-1,1] {
            for k in 0...1 {
                let axle=Pushchair.wheel(k)
                let c=axle+V3(s*(k==0 ? 0.282:0.223),0,0)
                hoop(c,c.y-0.015,[0.023,0.015],Hardware.tire,1+k,count:close ? 23:12,around:5)
                hoop(c,c.y-0.031,[0.017,0.011],Hardware.chrome,1+k,count:close ? 23:12,around:4)
                if lod<3 {
                    oval(c,[0.043,0.035,0.035],Hardware.graphite,1+k,7)
                    for i in 0..<5 {
                        let t=Float(i)*2*Float.pi/5
                        cord(c,c+V3(0,cos(t),sin(t))*(c.y-0.029),0.009,Hardware.graphite,1+k,sides:4)
                    }
                }
            }
            let at=V3(s*0.234,1.011,0.396)
            let p=base+V3(s*0.24,0,0),q=front+V3(s*0.194,0,0)
            cord(at,q,0.0177,Hardware.nickel,0,sides:7)
            cord(p,V3(s*0.22,0.641,1.174),0.016,Hardware.nickel,0,sides:7)
            cord(p,p+[s*0.033,0,0],0.035,Hardware.graphite,0)
            oval([s*0.228,0.483,0.853],[0.037,0.044,0.041],Hardware.graphite,0,n)
            oval([s*0.258,0.484,0.853],[0.016,0.021,0.02],Hardware.brass,0,n)
        }
        cord([-0.237,1.011,0.396],[0.237,1.011,0.396],0.023,Hardware.rubber,0,sides:n)
        cord([-0.237,base.y,base.z],[0.237,base.y,base.z],0.015,Hardware.nickel,0)
        // Under-seat basket and stitched upholstered shell.
        casing([[0.642,0.147,0.049,0.257],[0.714,0.194,0.083,0.241],
                [1.036,0.168,0.07,0.265],[1.077,0.046,0.025,0.282]],0x333637,0,power:0.391)
        loft([[0.433,0.162,0.267,0.899],[0.462,0.192,0.321,0.895],
              [0.512,0.206,0.359,0.894],[0.653,0.219,0.389,0.887],
              [0.687,0.209,0.384,0.887],[0.701,0.148,0.31,0.885]],0,Cloth.shell,BindingPair(0),n,power:0.676)
        loft([[0.593,0.21,0.387,0.89],[0.617,0.219,0.393,0.887]],0,0xe4d8bc,BindingPair(0),n,power:0.656)
        oval([0,0.661,0.889],[0.193,0.082,0.364],0xe6ddc8,0,n)
        // Canopy bows have the same hinge as the ribbed canvas.
        let focus=V3(0,0.677,0.751)
        func cover(_ u:Float,_ v:Float)->V3 {
            let a=u*Float.pi,t=v*1.934
            return focus+V3(0.226*cos(a),0.359*sin(a)*sin(t),-0.285*sin(a)*cos(t))
        }
        grid(n,8,Cloth.lapel,BindingPair(0),closed:false,cover)
        if lod<3 {
            for k:Float in [0.134,0.59,1] {
                for j in 0..<n {
                    let u=Float(j)/Float(n),v=Float(j+1)/Float(n)
                    cord(cover(u,k),cover(v,k),0.0063,0xe7d9be,0,sides:4)
                }
            }
            // Only visible skin and clothing under the sun shade.
            oval([0,0.786,0.774],[0.116,0.091,0.115],0xd2bd9b,0,n)
            oval([0,0.807,0.803],[0.092,0.077,0.091],Cloth.skin,0,n)
            oval([0,0.754,1.025],[0.157,0.119,0.219],0xeddfca,0,n)
            if close {
                for s:Float in [-1,1] {
                    oval([0.037*s,0.872,0.81],[0.012,0.004,0.004],0x5d3d35,0,8)
                    oval([0.099*s,0.813,0.88],[0.027,0.029,0.027],Cloth.skin,0,9)
                }
                oval([0,0.881,0.824],[0.009,0.008,0.009],Cloth.skin,0,7)
            }
        }
    }
}
