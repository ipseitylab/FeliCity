import Foundation
import simd

extension Geometry {
    /// A service compound occupies its surveyed parcel. The primary building is
    /// narrowed to leave two usable side courts and an independent roof socket.
    mutating func facilityShell(_ l:Lot,base:Float) {
        let lot=l.center,along=l.tangent,back=perp(along),building=l.civic
        let concrete=0xb3b0a5,metal=0x69777b,cap=0x879393,shadow=0x394749
        func panel(_ finish:Int)->Int {-128*Int((base+128)*10)-finish}
        func p(_ x:Float,_ z:Float,_ height:Float)->V3{xyz(lot+x*along+z*back,base+height)}
        func strip(_ a:V3,_ b:V3,_ w:Float,_ material:Int){stripe(a,b,w,material)}
        func roof(_ x:Float,_ z:Float,_ h:Float,_ w:Float,_ d:Float,_ rgb:Int){
            let a=x-w/2,b=x+w/2,c=z-d/2,e=z+d/2
            quad(p(a,c,h),p(a,e,h),p(b,e,h),p(b,c,h),rgb)
        }
        func side(_ u:Float,_ v:Float,_ y0:Float,_ y1:Float,_ w:Float,_ d:Float,_ wall:Int,_ upper:Int,
                  skip:Int=0){
            let a=u-w/2,b=u+w/2,c=v-d/2,e=v+d/2
            quad(p(a,c,y0),p(b,c,y0),p(b,c,y1),p(a,c,y1),wall)
            quad(p(b,e,y0),p(a,e,y0),p(a,e,y1),p(b,e,y1),wall)
            if skip != 1 {quad(p(b,c,y0),p(b,e,y0),p(b,e,y1),p(b,c,y1),wall)}
            if skip != -1 {quad(p(a,e,y0),p(a,c,y0),p(a,c,y1),p(a,e,y1),wall)}
            if upper != 0 {roof(u,v,y1,w,d,upper)}
        }
        let h=max(5.4,Float(l.customization?.floors ?? l.kind.floors)*3.28)
        let wall=panel(l.kind.serviceTint==0x508185 ? 5:1)
        side(0,0,0,3.3,11.8,16, panel(5),0)
        side(0,0,3.3,h,11.8,16,wall,panel(10))
        side(0,0,h,h+0.22,12.1,16.3,concrete,cap)
        for sign:Float in [-1,1] {
            side(5.72*sign,0,h+0.22,h+0.54,0.20,16.2,metal,concrete)
            side(0,7.95*sign,h+0.22,h+0.54,11.28,0.18,metal,concrete)
            side(sign*2,8.8,0,3.2,0.24,1.55,metal,concrete)
            for k in 1...4 {
                let u=sign*Float(k)*1.36
                side(u,8.05,3.5,h,0.14,0.25,concrete,concrete)
            }
        }
        side(0,8.9,3.10,3.36,4.65,2.2,l.kind.serviceTint,cap)
        let pad=building.sockets[4]
        if pad == .helipad {
            let y=h+0.57
            side(0,0,h+0.22,y,11.2,11.2,concrete,0x576966)
            for i in 0..<36 {
                let angle=Float(i)*Float.pi/18,b=angle+Float.pi/18
                strip(p(4.38*cos(angle),4.38*sin(angle),y+0.018),p(4.38*cos(b),4.38*sin(b),y+0.018),0.22,0xe1d4a5)
                if i%6==0 {
                    let v=p(5.0*cos(angle),5.0*sin(angle),y)
                    post(v.plane,v.y,v.y+0.125,0.115,0x8ddcc7)
                }
            }
            for s:Float in [-1,1] {strip(p(1.2*s,-2.5,y+0.03),p(1.2*s,2.5,y+0.03),0.51,0xebeae5)}
            strip(p(-1.3,0,y+0.03),p(1.3,0,y+0.03),0.54,0xebeae5)
        }else if pad == .solarRoof {
            for i in -2...2 {for j in -2...2 {
                let a=Float(i)*1.98,b=Float(j)*2.78
                quad(p(a-0.94,b-1.21,h+0.50),p(a-0.94,b+1.21,h+1.06),
                     p(a+0.94,b+1.21,h+1.06),p(a+0.94,b-1.21,h+0.50),0x32454f)
            }}
        }else{
            for sideSign:Float in [-1,1] {
                side(sideSign*2.6,-4,h+0.22,h+1.34,3,3.7,cap,concrete)
                let at=p(sideSign*2.6,-4,h+1.34)
                post(at.plane,at.y,at.y+0.23,1.0,shadow)
            }
        }
        for position in 0..<4 {
            let s:Float=position%2==0 ? -1:1
            let x=s*8.3,z:Float=position<2 ? -4.5:4.5
            guard let element=building.sockets[position] else{
                roof(x,z,0.02,3.9,7.8,0x626e55)
                forest.append(V4(p(x,z,0.02),5.6+hashF(l.id*71+position)*2.7))
                continue
            }
            switch element {
            case .vehicleBay:
                side(x,z,0,4.15,4.8,8.1,panel(9),0,skip:Int(-s))
                side(x,z,4.15,4.48,4.93,8.29,l.kind.serviceTint,cap)
                let j=z+(position<2 ? -4.07:4.07)
                quad(p(x-1.85,j,0.12),p(x+1.85,j,0.12),p(x+1.85,j,3.56),p(x-1.85,j,3.56),shadow)
                for i in 0..<7 {
                    let u=0.48*Float(i)+0.38
                    strip(p(x-1.8,j,u),p(x+1.8,j,u),0.058,cap)
                }
            case .silo:
                for a:Float in [-2,2] {
                    let at=p(x,z+a,0)
                    post(at.plane,base,base+8.5,1.74,0xadaca6)
                    for k:Float in [2.4,5.6,8.35] {post(at.plane,base+k,base+k+0.16,1.78,metal)}
                }
            case .playground:
                roof(x,z,0.04,4.3,7.9,0x97705a)
                for v:Float in [-1,1] {
                    let a=p(x+v*1.48,z-1.5,0)
                    post(a.plane,base,base+2.35,0.09,0x547781)
                    for k:Float in [-1,1] {side(x+k*0.74,z+v*2.9,0,0.58,0.56,0.55,0x8f7660,0xc1a05d)}
                }
                side(x,z-1.5,2.35,2.49,3.24,0.19,0xb07740,0xb07740)
            case .deck:
                for k in 0..<4 {
                    let level=Float(k)*2.85
                    for a:Float in [-1,1] {for b:Float in [-1,1] {
                        side(x+1.9*a,z+3.4*b,level,level+2.50,0.30,0.37,concrete,0)
                    }}
                    side(x,z,level+2.50,level+2.85,4.53,8.1,cap,concrete)
                }
            case .backupPower,.switchRoom:
                side(x,z,0,3.4,4.2,7.5,metal,concrete)
                for k in 0..<8 {
                    let y=Float(k)*0.27+0.68
                    side(x+s*2.12,z,y,y+0.12,0.19,5.6,shadow,cap)
                }
            default:
                let height:Float=element == .patientWing ? 9.84:element == .annex ? 6.56:3.28
                side(x,z,0,height,4.8,8.1,panel(element == .patientWing ? 2:0),cap,skip:Int(-s))
                side(x,z,height,height+0.26,4.9,8.25,concrete,metal)
            }
        }
    }
}
extension Use {
    var serviceTint:Int {
        switch self {
        case .clinic,.hospital,.traumaBase:return 0x508185
        case .fire,.fireBase,.disasterResponse:return 0xb55242
        case .police,.policeHQ,.jail:return 0x435e7e
        case .kindergarten,.school,.middleSchool,.seniorHigh,.university,.college:return 0xa89368
        default:return 0x666f6d
        }
    }
}
