import simd
import Foundation

extension CoachMesh {
    init(equipment model:VehicleModel,lod:Int) {
        self.model=model;self.lod=lod
        vertices.reserveCapacity(lod>0 ? 4600:12560)
    }
    mutating func fireBody(_ h:Float) {
        let metal=AutoFinish.alloy,dark=AutoFinish.trim,red=AutoFinish.paint
        let ladder=model == .ladderTruck
        let z:Float=ladder ? -3.19:-0.67
        let root=V3(0,ladder ? 3.54:3.45,z)
        tube(root-[0,0.51,0],root,ladder ? 0.822:0.38,dark,sides:middle ? 16:8,cap:true)
        tube(root-[0,0.15,0],root,ladder ? 0.845:0.417,red,sides:middle ? 18:8,cap:true)
        if ladder {
            joint=12
            _=boom(root,axis:[0,0,1],crossbar:[1,0,0],reach:8.24)
            joint=0
        }else{
            box([0,3.19,0.89],[1.84,0.12,0.86],metal)
            for sign:Float in [-1,1] {
                box([0.916*sign,3.16,-1.11],[0.446,0.312,5.18],dark,roof:AutoFinish.alloy)
                if middle {
                    for j in 0...2 {
                        let x=sign*(0.785+Float(j)*0.129)
                        tube([x,3.406,-3.65],[x,3.406,1.27],0.059,metal,sides:8,cap:true)
                    }
                    for j in 0...6 {
                        let p=V3(sign*1.229,2.691,0.99-Float(j)*0.682)
                        box(p,[0.048,0.085,0.412],AutoFinish.reflector)
                    }
                }
            }
            joint=12
            monitor(root+V3(0,0.27,0),axis:normalize(V3(0,0.128,1)))
            joint=0
        }
        if !medium {return}
        for side:Float in [-1,1] {
            for end:Float in [-1,1] {
                let pos=V3(side*1.163,0.84,end*(ladder ? 2.388:1.541)-1.141)
                box(pos,[0.354,0.362,0.641],dark)
                box(pos+[side*0.144,0,0],[0.093,0.338,0.524],AutoFinish.amber)
                if middle {
                    for i in -1...1 {
                        let a=pos+V3(side*0.195,-0.15,Float(i)*0.152-0.074)
                        tube(a,a+[0,0.301,0.134],0.026,dark,sides:5)
                    }
                }
            }
            for n in 0..<2 {
                let x=side*(0.329+0.287*Float(n))
                let p=V3(x,1.028,-h-0.038)
                tube(p,p-[0,0,0.122],0.102,metal,sides:10,cap:true)
                tube(p,p-[0,0,0.152],0.072,dark,sides:10,cap:true)
                if detail {
                    tube(p-[0.079,0,0.159],p+[0.079,0,-0.159],0.014,AutoFinish.chrome,sides:6)
                    let q=p+[0,0.29,0]
                    tube(q,q-[0,0,0.068],0.069,AutoFinish.chrome,sides:12)
                    tube(q,q-[0,0,0.071],0.057,AutoFinish.ceramic,sides:10,cap:true)
                    tube(q-[0,0,0.073],q+[0.021,0.027,-0.073],0.0045,dark,sides:4)
                }
            }
            if middle {
                let x=0.98*side
                tube([x,0.61,-h-0.131],[x,3.151,-h-0.131],0.032,metal,sides:6)
                for j in 0...7 {
                    let p=V3(x,0.65+Float(j)*0.341,-h-0.131)
                    tube(p,p-[side*0.286,0,0],0.019,metal,sides:5)
                    tube(p-[side*0.286,0,0],p-[side*0.286,0,-0.124],0.018,metal,sides:5)
                }
            }
        }
        box([0,1.171,-h-0.025],[1.454,0.687,0.081],dark)
    }
    mutating func monitor(_ p:V3,axis:V3) {
        tube(p-[0,0.317,0],p,0.114,AutoFinish.paint,sides:9)
        bead(p,[0.182,0.18,0.181],AutoFinish.alloy,steps:9)
        tube(p,p+axis*0.441,0.129,AutoFinish.paint,other:0.101,sides:10)
        tube(p+axis*0.36,p+axis*0.66,0.115,AutoFinish.trim,other:0.062,sides:10,cap:true)
        tube(p+axis*0.49,p+axis*0.551,0.109,AutoFinish.chrome,sides:10)
    }
/// Retracted sections nest on the chassis. In use, telescoping sections
    /// overlap by a full rung bay. The work basket remains level.
    mutating func boom(_ anchor:V3,axis:V3,crossbar:V3,reach:Float)->V3 {
        let vertical=V3(0,1,0),up=normalize(cross(axis,crossbar))
        let rail=AutoFinish.alloy,red=AutoFinish.paint
        let sections=medium ? clamp(Int(ceil(reach/7.71)),1,5):1
        let unit=reach/Float(sections)
        for k in 0..<sections {
            let base=anchor+axis*(Float(k)*unit-(k==0 ? 0:0.711))
            let end=anchor+axis*(Float(k+1)*unit)
            let r=0.499-Float(k)*0.046
            let h=up*(0.472-Float(k)*0.051)
            let count=max(2,Int(length(end-base)/(detail ? 0.383:0.669)))
            for sign:Float in [-1,1] {
                let a=base+crossbar*(r*sign),b=end+crossbar*(r*sign)
                tube(a,b,medium ? 0.051:0.136,rail,sides:medium ? 6:4)
                if !medium {continue}
                tube(a+h,b+h,0.043,k==0 ? red:rail,sides:5)
                tube(a,a+h,0.046,red,sides:5)
                tube(b,b+h,0.046,red,sides:5)
                if middle {
                    for j in 1...count {
                        let p=a+(b-a)*(Float(j-1)/Float(count))
                        let q=a+(b-a)*(Float(j)/Float(count))
                        tube(j%2==0 ? p:p+h,j%2==0 ? q+h:q,0.021,rail,sides:4)
                        if sign>0 {tube(q,q-crossbar*(r*2),0.029,rail,sides:5)}
                    }
                }
            }
            if medium {
                tube(base+up*0.059,end+up*0.059,0.11,0xc64424,sides:6)
            }
        }
        let tip=anchor+axis*reach
        let forward=normalize(cross(crossbar,vertical))
        let u=crossbar*0.624,v=forward*0.465
        let center=tip+forward*0.228-vertical*0.234
        quad(center-u-v,center-u+v,center+u+v,center+u-v,AutoFinish.trim)
        if medium {
            let ring=[center-u-v,center-u+v,center+u+v,center+u-v]
            for i in 0..<4 {
                let a=ring[i],b=ring[(i+1)%4]
                quad(a,b,b+vertical*0.37,a+vertical*0.37,red)
                tube(a,b,0.064,AutoFinish.reflector,sides:5)
                tube(a,a+vertical*0.954,0.047,rail,sides:6)
                for z:Float in [0.51,0.96] {tube(a+vertical*z,b+vertical*z,0.038,rail,sides:5)}
            }
        }
        return center+v+vertical
    }
}
