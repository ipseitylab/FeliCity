import simd
import Foundation

extension PersonMesh {
    mutating func trafficCamera() {
        let high:Float=5.83
        let pole=Hardware.nickel,cover=0xd8d7d1
        let ribs=lod==3 ? 4:lod==2 ? 6:12
        cord([0,-0.43,0],[0,high+0.12,0],0.088,pole,0,sides:ribs)
        cord([-0.128,high,0],[2.67,high,0],0.068,pole,0,sides:ribs)
        if lod<3 {
            cord([0,high-0.74,0],[1.39,high,0],0.034,pole,0,sides:8)
            cord([0,-0.08,0],[0,0.4,0],0.145,0x6c7070,0,sides:ribs)
            cord([0,0.4,0],[0,0.452,0],0.152,0x454d51,0,sides:ribs)
            cord([0,high+0.12,0],[0,high+0.18,0],0.091,Hardware.graphite,0,sides:ribs)
        }
        // Cast junction box and service hatch, fastening straps and
        // short weatherproof cable runs. No invisible enclosure internals.
        if middle {
            let c=V3(-0.18,2.93,0)
            casing([[-0.16,0.1,0.22,0],[-0.151,0.127,0.244,0],[0.151,0.127,0.244,0],
                    [0.16,0.108,0.224,0],[0.16,0,0,0]],0x8a9396,0,offset:c,power:0.175,n:12)
            for y:Float in [2.74,3.1] {cord([0,y,0],[0,y+0.036,0],0.101,Hardware.chrome,0,sides:12)}
            pipe(c+[0,0.23,0],c+[0,0.44,0],[0,3.37,0],0.016,Hardware.rubber,0)
            cord([0,high-0.069,0],[2.29,high-0.069,0],0.013,Hardware.graphite,0,sides:6)
        }
        for (x,sign):(Float,Float) in [(1.44,1),(2.347,-1)] {
            cord([x,high,0],[x,high-0.229,0],0.037,pole,0,sides:6)
            let c=V3(x,high-0.292,0)
            let eye=c+V3(0,-0.052,0.245*sign)
            if lod>=2 {
                cord(c+[0,0.042,-sign*0.16],eye,0.128,cover,0,sides:5)
                cord(eye,eye+[0,0,0.044*sign],0.098,Hardware.graphite,0,sides:6)
                continue
            }
            let housing:[V4]=[[-0.202,0,0,0.044],[-0.195,0.092,0.076,0.04],
                 [-0.175,0.131,0.116,0.038],[0.156,0.131,0.116,-0.035],
                 [0.185,0.124,0.106,-0.046],[0.191,0.091,0.078,-0.048]]
            casing(housing.map{V4($0.x*sign,$0.y,$0.z,$0.w)},cover,0,offset:c,power:0.38,n:14)
            cord(c+[0,-0.041,sign*0.18],eye,0.097,Hardware.graphite,0,sides:16)
            oval(eye,[0.067,0.067,0.018],Hardware.visor,0,12)
            oval(eye+[0,0,sign*0.015],[0.039,0.039,0.017],0x14202d,0,12)
            if close {
                let canopy=V3(0,0.083,0.085*sign)
                panel(c+[-0.145,0.153,-0.183*sign],c+[0.145,0.153,-0.183*sign],
                      eye+canopy+[0.145,0,0],eye+canopy+[-0.145,0,0],0xebe7da,0)
                for k in 0..<8 {
                    let a=Float(k)*Float.pi/4
                    oval(eye+[0.082*cos(a),0.082*sin(a),0.002*sign],[0.009,0.009,0.006],Hardware.rotor,0,6)
                }
                pipe(c+[0,0.065,-sign*0.118],c+[0,0.216,-sign*0.155],[x,high-0.098,0],0.012,Hardware.rubber,0)
            }
        }
    }
}
extension FootTraffic {
    func roadsideCameras(_ grid:WatchGrid,_ cars:MotorPool) {
        for q in grid.posts where q.camera {
            let size=cars.visible(q.position+[0,3,0],radius:4.2)
            if size<0.81 {continue}
            let level=size>72 ? 0:size>19 ? 1:size>4 ? 2:3
            let i=paint.count
            paint.append(BayTransform(p:q.position,x:xyz(-perp(q.axis),0),z:xyz(q.axis,0),off:false))
            groups[StreetMesh.trafficCamera.rawValue*4+level].append(Instance(index:0,mark:i))
            count+=1
        }
    }
}
