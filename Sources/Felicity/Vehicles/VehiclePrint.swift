import Foundation
import simd

extension CoachMesh {
    /// Emergency light optics snap to the service livery, while ordinary
    /// rides retain the underlying glazing and roof moulding.
    mutating func lightBar(center c:V3,width:Float,onlyService:Bool=true) {
        let old=joint
        if onlyService {joint = -1}
        if !middle {
            box(c,[width,0.048,0.24],AutoFinish.trim)
            for sign:Float in [-1,1] {
                box(c+V3(width*sign*0.278,0.061,0),[width*0.419,0.087,0.215],AutoFinish.beacon)
            }
        }else{
            let w=width*0.427
            box(c+[0,0.073,0],[w*2,0.083,0.212],AutoFinish.lens,roof:AutoFinish.satin)
            for s:Float in [-1,1] {
                let p=c+V3(w*s,0.072,0)
                box(c+V3(width*s*0.329,-0.009,0),[0.154,0.118,0.187],AutoFinish.trim,base:true)
                tube(p-[0,0.049,0],p+[0,0.049,0],0.105,AutoFinish.blackGlass,sides:10,cap:true)
                box(c+V3(w*s*0.59,0.075,0),[w*0.728,0.072,0.225],AutoFinish.beacon)
                if detail {
                    box(c+V3(w*s*0.59,0.093,0),[w*0.728,0.003,0.229],AutoFinish.optic)
                    tube(c+V3(w*s,0.127,0),c+V3(w*s,0.111,0),0.066,AutoFinish.satin,sides:10,cap:true)
                    for i in 0..<8 {
                        let x=w*s*(0.239+Float(i)*0.102)
                        box(c+V3(x,0.074,0),[0.005,0.075,0.229],AutoFinish.lens)
                    }
                    for i in 0..<5 {
                        let angle=Float(i-2)*0.628
                        let radial=V3(s*cos(angle),0,sin(angle))
                        let along=V3(-s*sin(angle),0,cos(angle))
                        let b=p+radial*0.107
                        let a=along*0.027,d=V3(0,0.028,0)
                        quad(b+a+d,b+a-d,b-a-d,b-a+d,AutoFinish.beacon)
                    }
                }
            }
            box(c+[0,0.074,0],[width*0.106,0.053,0.22],AutoFinish.led)
            box(c+[0,0.034,0],[w*2,0.018,0.231],AutoFinish.trim)
            box(c+[0,0.12,0],[w*2,0.014,0.218],AutoFinish.satin)
        }
        joint=old
    }
    mutating func numberPlate(_ z:Float,_ y:Float,_ sign:Float) {
        let frame=V3(0,y,z)
        box(frame,[0.491,0.13,0.017],AutoFinish.trim)
        if !middle {return}
        skin(1,1,AutoFinish.plate){u,v in
            frame+V3((u-0.5)*0.47*sign,(0.5-v)*0.111,sign*0.0093)
        }
        if detail {
            for x:Float in [-0.21,0.21] {
                let bolt=frame+V3(x,0.036,sign*0.011)
                tube(bolt,bolt+V3(0,0,sign*0.003),0.005,AutoFinish.alloy,sides:6,cap:true)
            }
        }
    }
    mutating func agency(_ point:V3,side:Float,length:Float,height:Float,mat:Int=AutoFinish.lettering) {
        skin(1,1,mat){u,v in point+V3(0,(0.5-v)*height,side*(0.5-u)*length)}
    }
}
