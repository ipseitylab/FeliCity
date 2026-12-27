import Foundation
import simd

extension Exterior {
    /// The material code holds face orientation, size, print seed and UV
    /// corner. Face neighbours are culled during stowage, before upload.
    mutating func freightPanel(_ a:V3,_ b:V3,_ c:V3,_ d:V3,face:Int,seed:Int) {
        let m = -Float(8_388_608+face*524288+(seed & 131071)*4)
        let array=[V4(a,m),V4(b,m-1),V4(c,m-3),V4(a,m),V4(c,m-3),V4(d,m-2)]
        switch tier {
        case 0:envelope+=array
        case 1:features+=array
        default:trim+=array
        }
    }
    /// A closed ISO box is modelled as a skin. Only exposed hardware is
    /// emitted in the near tier. The steel corrugation is evaluated in MSL.
    mutating func isoContainer(_ at:V3,seed:Int,metres:Float,high:Float,top:Bool,
                               port:Bool,starboard:Bool,door:Bool,back:Bool,details:Bool) {
        let a=metres*0.5,b:Float=1.219
        let x=at.x,z=at.z,y=at.y,roof=y+high
        if top {
            freightPanel([x-a,roof,z-b],[x+a,roof,z-b],[x+a,roof,z+b],[x-a,roof,z+b],
                         face:metres>7 ? 1:5,seed:seed)
        }
        let first=tier
        for sign:Float in [-1,1] {
            let west=sign<0
            if west ? port:starboard {
                let side=z+b*sign
                freightPanel([x-a*sign,y,side],[x+a*sign,y,side],[x+a*sign,roof,side],[x-a*sign,roof,side],
                             face:metres>7 ? 0:4,seed:seed)
                if details {
                    tier=2
                    let edge=side+sign*0.013
                    for dir:Float in [-1,1] {
                        block(x+(a-0.084)*dir,edge,roof+0.016,0.173,0.105,0.131,0x565e60)
                        block(x+(a-0.084)*dir,edge,y+0.123,0.17,0.105,0.13,0x474f50)
                    }
                    tier=first
                }
            }
            if west ? back:door {
                let side=x+sign*a
                let isDoor=(seed&4==0) != west
                freightPanel([side,y,z+sign*b],[side,y,z-sign*b],[side,roof,z-sign*b],[side,roof,z+sign*b],
                             face:isDoor ? 2:3,seed:seed)
                if isDoor && details {
                    tier=2
                    for dir:Float in [-1,1] {
                        for arm:Float in [0.224,0.946] {
                            let rod=z+dir*arm
                            tube([side+sign*0.046,y+0.091,rod],[side+sign*0.046,roof-0.096,rod],0.026,0.026,0x9b9f9b,sides:4)
                            block(side+sign*0.084,rod+dir*(arm<0.5 ? 0.121:-0.121),y+1.09,0.065,0.302,0.069,0x6b7374)
                        }
                    }
                    tier=first
                }
            }
        }
    }
    mutating func bayStowage(_ plan:LinesPlan,loaded:Bool,loadStep:Int=4) {
        let large=plan.ocean,h=plan.freeboard
        let n=large ? 15:7,rows=large ? 15:5
        let len:Float=large ? 12.19:6.058
        let pitch=len+(large ? 0.88:0.21)
        let offset:Float=large ? -77.5:-15.28
        let side=(rows-1)/2
        var heights=[Int](repeating:0,count:n*rows)
        func height(_ i:Int,_ j:Int)->Int {
            if i<0 || i>=n || abs(j)>side {return 0}
            return heights[i*rows+j+side]
        }
        for i in 0..<n {
            let x=offset+Float(i)*pitch
            let outline=plan.point(x+len/2,1)
            let within=clamp(Int((outline.z-1.76)/2.538),0,side)
            let maxTier:Int
            if large {
                maxTier=[5,6,5,6,5,5,6,6,5,5,4,5,4,3,2][i]
            }else{maxTier=[3,2,3,3,2,2,1][i]}
            for j in -within...within {
                let k=i*rows+j+side
                let step=abs(j)>within-2 && maxTier>3 ? 1:0
                let lower=hashF(k*479+33)>0.79 ? 1:0
                let reserve=hashF(k*339+127)
                let capacity=max(1,maxTier-step-lower)
                let amount=Float(capacity)*Float(loadStep)*0.25
                let partial=Int(amount)+(reserve<(amount-Float(Int(amount))) ? 1:0)
                heights[k]=loaded ? partial:(reserve<0.087 ? 1:0)
            }
            let width=Float(2*within+1)*2.536
            block(x,0,h+0.64,len+0.04,width,0.75,0x424d50,top:0x334346)
            tier=1
            for sign:Float in [-1,1] {
                let z=sign*(width/2-0.092)
                block(x,z,h+0.71,len-0.07,0.193,0.31,0x798381)
                if large {
                    let edge=x-len*0.5-0.36
                    let t:Float=loaded ? min(h+6.12,h+Float(maxTier)*2.41):h+2.78
                    let end=V3(edge,t,sign*width/2)
                    tube([edge,h,z],end,0.078,0.078,Finish.steel,sides:4)
                    tube([edge,h,z-sign*2.46],end,0.069,0.069,Finish.steel,sides:4)
                    block(edge,0,t-0.21,0.48,width,0.19,0x6d7779,soffit:true)
                }
            }
            tier=0
        }
        for i in 0..<n {for j in -side...side {
            let rowsHere=height(i,j)
            let x=offset+Float(i)*pitch,z=Float(j)*2.54
            for r in 0..<rowsHere {
                let roof=r==rowsHere-1
                let port=r>=height(i,j-1),starboard=r>=height(i,j+1)
                let front=r>=height(i+1,j),rear=r>=height(i-1,j)
                if !roof && !port && !starboard && !front && !rear {continue}
                let seed=i &* 70193 &+ j &* 2707 &+ r &* 73 &+ 15893
                let y=h+0.74+Float(r)*2.652
                if large && seed%9==0 {
                    for dir:Float in [-1,1] {
                        isoContainer([x+dir*3.065,y,z],seed:seed+Int(dir)*3,metres:6.04,high:2.595,
                                     top:roof,port:port,starboard:starboard,door:front && dir>0,back:rear && dir<0,details:true)
                    }
                }else{
                    isoContainer([x,y,z],seed:seed,metres:len,high:2.595,top:roof,port:port,starboard:starboard,
                                 door:front,back:rear,details:true)
                }
            }
        }}
        if large && loaded {
            tier=2
            for sign:Float in [-1,1] {
                for i in 0..<(n-2) {
                    let x=offset+Float(i)*pitch
                    for direction:Float in [-1,1] {
                        let a=V3(x+direction*(len/2+0.19),h+0.36,sign*(d-0.91))
                        let b=V3(x+direction*(len/2-0.09),h+min(5.8,Float(loadStep)*1.835),sign*min(18.92,plan.point(x+len/2,1).z-1.54))
                        tube(a,b,0.047,0.047,0x697270,sides:4)
                    }
                }
            }
            tier=0
        }
    }

    mutating func bulkDeck(_ plan:LinesPlan,loaded:Bool) {
        let h=plan.freeboard
        for j in 0..<3 {
            let x=Float(j)*11.47-9.85
            let paint=0x914635
            block(x,0,h+0.82,10.77,8.98,0.96,paint,top:0x2a3332)
            if loaded {
                let center=V3(x,h+2.83,0)
                for i in 0..<18 {
                    let a=Float(i)*Float.pi/9
                    func p(_ b:Float)->V3 {[x+4.8*cos(b),h+1+hashF(i)*0.21,3.88*sin(b)]}
                    tri(p(a),p(a+Float.pi/9),center,0x57493c)
                }
            }
            for sign:Float in [-1,1] {
                block(x,4.51*sign,h+1.36,10.81,0.36,1.58,paint)
                block(x+5.26*sign,0,h+1.36,0.39,9,1.59,paint)
                tier=1
                for i in -3...3 {
                    block(x+Float(i)*1.51,4.71*sign,h+1.28,0.14,0.37,1.46,0x6a473c)
                }
                tier=0
            }
        }
        for x:Float in [-15.62,7.35] {
            post(x,0,h,h+5.89,0.84,0xb78033,sides:14)
            post(x,0,h+5.11,h+5.83,1.03,Finish.steel,sides:14)
            block(x,0,h+7.8,2.68,2.06,2.04,0xd69d40,soffit:true)
            block(x+0.54,1,h+8.1,1.89,1.06,1.21,0x304858,top:Finish.white,soffit:true)
            for sign:Float in [-1,1] {
                let a=V3(x,h+6.24,sign*0.72),b=V3(x+10.66,h+7.83,sign*0.18)
                tube(a,b,0.37,0.15,0xd2a345,sides:5)
                tube(a,[x-0.75,h+9.7,sign*0.48],0.17,0.14,0xb88838,sides:4)
                tube([x-0.75,h+9.7,sign*0.48],b,0.052,0.051,Finish.graphite,sides:4)
            }
            tube([x+10.66,h+7.83,0],[x+10.66,h+5.62,0],0.044,0.042,Finish.steel,sides:4)
        }
    }
}
