import Foundation
import simd

extension Exterior {
    mutating func silkRoadCourt() {
        let sand=0xd7aa78, azure=0x077d92, indigo=0x184675
        slab(0,0,0.03,2*w-1,2*d-1,Finish.tile)
        block(0,-18,9.15,58,11,9.12,sand,top:Finish.limestone)
        block(0,-18,9.57,58.6,11.6,0.45,indigo,top:Finish.pale)
        for s: Float in [-1,1] {
            block(26*s,1,6.52,10,32,6.49,sand,top:Finish.planted)
            block(26*s,1,6.84,10.6,32.45,0.32,Finish.limestone)
            // The glazed drum and fluted dome cap each end of the caravanserai.
            let x = 24*s
            post(x,-18,9.55,11.68,4.86,indigo,sides:32)
            post(x,-18,11.67,12,5.07,Finish.brass,sides:32)
            for i in 0..<32 {
                func tile(_ j:Int,_ k:Int)->V3 {
                    let a=Float(j)*Float.pi/16
                    let t=Float(k)/10
                    let r=(4.87+1.36*sin(t*Float.pi))*cos(t * 1.535)
                    return [x+r*cos(a),12+7.5*t,-18+r*sin(a)]
                }
                for k in 0..<10 {
                    quad(tile(i,k),tile(i+1,k),tile(i+1,k+1),tile(i,k+1),i%4==0 ? 0x2aa4ad:azure)
                }
            }
            post(x,-18,19.45,21.3,0.21,Finish.brass)
            for i in 0..<4 {
                let z = Float(i)*7.9-10.7
                innArch([19*s,z],[0,1],span:7.9,y:6.44)
            }
            for i in 0..<3 {
                let x = s*(8.55+Float(i)*6.42)
                innArch([x,-10.6],[1,0],span:6.42,y:7.3)
            }
            for i in 0...6 {tree(33.15*s,Float(i)*6-16,6.72)}
            for i in 0..<3 {
                block((14+6.4*Float(i))*s,21,0.51,5.6,3.31,0.48,Finish.pale,top:Finish.planted)
                tree((14+6.4*Float(i))*s,21,5.8,0.51)
            }
        }
        block(0,-11.8,13.1,12.8,4.32,13,indigo)
        block(0,-9.51,12.64,11.94,0.31,12.61,azure)
        innArch([0,-9],[1,0],span:10.4,y:10.03)
        block(0,-8.78,11.83,9.46,0.48,1.99,indigo)
        notice("丝绸之路",at:[0,10.86,-8.5],height:1.52,paint:.cobalt)
        door(0,-9.26,6.5)
        // Two bronze strips share a circular pool and cross in projection.
        let pool=Loop([0,6],[15.62,8.27],5.9)
        volume(pool,0.03,0.44,Finish.limestone,roof:Finish.pool)
        frame(pool.scaled(1.035),pool,0.04,0.53,sand,top:Finish.pale)
        for s:Float in [-1,1] {
            func silk(_ i:Int, _ edge:Float) -> V3 {
                let t=Float(i)/44
                let phase = t * Float.pi
                let tilt=phase*2.15+s*0.7
                let lift=sin(phase)*(7.8+4.24*sin(phase*2.28*s))
                return [t*25.6-12.8,1.94+lift+edge*sin(tilt),6+s*3.14+edge*cos(tilt)]
            }
            for i in 0..<44 {
                let a=silk(i,-1.52),b=silk(i+1,-1.52)
                let c=silk(i+1,1.52),e=silk(i,1.52)
                quad(a,b,c,e,s<0 ? 0xd99a32:Finish.brass)
                tier=1
                tube(a,b,0.085,0.085,0xffda7a,sides:4)
                tube(e,c,0.085,0.085,0xffda7a,sides:4)
                tier=0
            }
            for k:Float in [-1,1] {
                post(k*12.8,6+3.14*s,0.44,1.95,0.49,Finish.brass)
                glow(k*12.8,0.6,6+3.14*s)
            }
        }
        datum=9.57
    }

    private mutating func innArch(_ at:V2,_ axis:V2,span:Float,y:Float) {
        let a = at-axis*(span/2),b=at+axis*(span/2)
        for p in [a,b] {
            block(p.x,p.y,y,0.72,0.72,y-0.03,Finish.limestone)
            block(p.x,p.y,0.77,1.04,1.04,0.74,Finish.slate)
        }
        func arc(_ i:Int)->V3 {
            let u=Float(i)/8-1
            return xyz(at+axis*(u*span/2),y-0.53-span*0.44*(1-sqrt(max(0,1-u*u))))
        }
        tier=1
        for i in 0..<16 {
            let p=arc(i),q=arc(i+1)
            quad(p,q,xyz(q.plane,y),xyz(p.plane,y),0xcf9967)
            tube(p,q,0.16,0.16,0x166981,sides:6)
        }
        tier=0
    }
}
