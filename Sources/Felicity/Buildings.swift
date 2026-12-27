import Foundation
import simd

extension Geometry {
  /// Footprints are oriented from the frontage tangent. No enclosed floor slabs.
  mutating func building(_ lot:Lot,hour:Int) {
    let position=lot.center
    let base=Land.sample(floor,position)+0.15
    let x=lot.tangent,z=perp(x)
    let seed=hashF(lot.id+10),s=lot.kind
    let tint=lot.tint==0 ? lot.id%5:lot.tint
    func mat(_ i:Int)->Int {-(128*Int((base+128)*10)+i)}
    func pt(_ u:Float,_ v:Float,_ y:Float)->V3 {xyz(position+x*u+z*v,base+y)}
    func box(_ cx:Float,_ cz:Float,_ lo:Float,_ top:Float,_ w:Float,_ d:Float,_ walls:Int,_ roof:Int) {
      let a=pt(cx-w/2,cz-d/2,lo),b=pt(cx+w/2,cz-d/2,lo),c=pt(cx+w/2,cz+d/2,lo),e=pt(cx-w/2,cz+d/2,lo)
      let up=V3(0,top-lo,0)
      if top-lo>0.005 {
        quad(a,b,b+up,a+up,walls);quad(b,c,c+up,b+up,walls)
        quad(c,e,e+up,c+up,walls);quad(e,a,a+up,e+up,walls)
      }
      quad(a+up,b+up,c+up,e+up,roof)
    }
    box(0,0,-3,0,21.9,22,mat(9),s == .park ? 0x638249:0xbbb5ac)
    if lot.damaged {
      for i in 0..<14 {
        let u=hashF(lot.id+i)*14-7,v=hashF(i+55)*12-6
        box(u,v,0,hashF(i+44)*4,3,3,mat(9),mat(10))
      }
      return
    }
    if hour-lot.born<3 {
      box(0,0,0,0.7,18,17,mat(9),mat(9))
      for i in -2...2 {for j in -2...2 {box(Float(i)*4,Float(j)*4,0.5,3.5,0.35,0.35,mat(9),mat(9))}}
      box(8,8,0,18,0.9,0.9,0xe5b240,0xe5b240);box(0,8,17,17.8,23,0.9,0xe5b240,0xe5b240);return
    }
    if let campus=lot.campus,!campus.sockets.isEmpty {facilityShell(lot,base:base);return}
    func canopy(_ u:Float,_ v:Float,_ h:Float) {
      let p=pt(u,v,0)
      forest.append(V4(p,h))
    }
    if s == .park {
      box(0,0,0,0.09,2,21,0xbeb5a0,0xbeb5a0)
      box(0,0,0,0.1,21,1.7,0xbeb5a0,0xbeb5a0)
      for i in 0..<12 {canopy(hashF(i+lot.id)*17-8.5,hashF(i*17)*17-8.5,5+hashF(i+3)*6)}
      post(position,base,base+1.1,2.1,0xb5b4ac);post(position,base+1.1,base+1.27,1.68,0x3e899b)
      return
    }
    if s == .stadium {
      box(0,0,0,0.09,13,16,0x587947,0x557b46)
      box(0,0,0.09,0.12,12,0.12,0xffffff,0xffffff)
      for dir:Float in [-1,1] {
        for k in 0..<6 {
          let w=Float(k)
          box(dir*(6.7+w*0.69),0,0,1+w*0.64,0.73,16,mat(9),k%2==0 ? 0x335276:0x9f392c)
        }
        for v:Float in [-8.8,8.8] {
          let p=pt(dir*9.6,v,0)
          post(p.plane,base,base+14,0.22,0x797d83)
          box(dir*9.6,v,13,14.6,2.4,0.55,0xf1ecd4,0x777977)
        }
      }
      return
    }
    if s == .garage && lot.parking?.type == .surfaceLot {
      box(0,0,0,0.05,21,21,0x474e53,0x474e53)
      for side:Float in [-1,1] {
        for j in 0...6 {
          let x=Float(j)*2.9-8.7
          stripe(pt(x,side*4,0.085),pt(x,side*9.4,0.085),0.12,0xe5e1d4)
          if j<6 {box(x+1.45,side*9,0.05,0.27,2.2,0.18,0xe7e4dc,0xe7e4dc)}
        }
      }
      box(9,2,0.04,1.2,0.7,0.9,0xe9ba3b,0x595651)
      canopy(-9.5,2,4.6);return
    }
    if s == .garage && lot.parking?.type == .underground {
      box(0,0,0,0.11,20,21,mat(9),0x6c834f)
      box(0,-2,0.1,3.95,9.8,14,mat(9),mat(10))
      box(0,5.03,0.1,3.08,8.2,0.19,0x232624,0x343636)
      box(0,5.48,3.1,3.7,10,1.3,0x296498,0x4b719d)
      for side:Float in [-1,1] {
         canopy(side*8,-4,6);canopy(side*8,4,8)
         box(side*4.5,8,0.11,0.57,0.35,5.7,0xe4c046,0xf1ce5e)
      }
      return
    }
    if s == .airport || s == .station || s == .garage {
      let tiers=s == .garage ? 3+lot.level:1
      for j in 0..<tiers{
        let h=Float(j)*3.5
        for x:Float in [-8,-3,3,8] {
          for v:Float in [-7,7] {box(x,v,h,h+3.2,0.63,0.63,mat(9),mat(9))}
        }
        box(0,0,h+3.2,h+3.52,20,18,mat(9),mat(10))
      }
      if s == .airport {
        post(pt(6,4,0).plane,base+3.5,base+25,1.58,0xb7b3a4)
        box(6,4,23,26.8,6,6,mat(8),mat(9));box(6,4,26.8,27.4,6.6,6.6,mat(9),mat(10))
      }
      box(-5,1,0,3.2,7,11,mat(8),mat(10))
      return
    }
    if s == .telecom || s == .wind {
      let h:Float=s == .wind ? 43:29
      post(position,base,base+h,0.83,0xaaa9a7)
      box(5,-4,0,3.6,6,7,mat(9),mat(10))
      if s == .wind {
        box(0,0,h-1.1,h+1.1,2.6,4.2,0xe0dfd6,0xe0dfd6)
        for i in 0..<3 {
          let a=Float(i)*2.094395
          func blade(_ d:Float,_ w:Float)->V3 {pt(cos(a)*d-sin(a)*w,2.3,h+sin(a)*d+cos(a)*w)}
          quad(blade(0,-0.6),blade(0,0.6),blade(17,0.35),blade(17,-0.12),0xe1ded8)
        }
      }else{
        for k in 0..<4 {
          let top=h-Float(k)*4
          post(position,base+top,base+top+0.38,2.23,0x636870)
          for dir:Float in [-1,1]{box(dir*2.1,0,top,top+2.4,0.47,1.2,0xdacfbf,0xdacfbf)}
        }
      };return
    }
    if s == .port || s == .transformer {
      if s == .port {
        for k in 0..<5 {for j in 0..<min(4,lot.level+1) {
          let col=[0x7a3b2e,0xa8aba8,0x425765,0x97513a][(k+j)%4]
          box(Float(k)*3-7,-2,Float(j)*2.55,Float(j+1)*2.55,2.46,11.8,col,col)
        }}
        for i:Float in [-1,1] {box(i*9,6,0,17,1,1,0xd49b39,0xe6b052)}
        box(0,6,17,18.5,22,2,0xd7a537,0xeabd62)
        box(6,6,14,17,2.1,2.1,mat(8),0x756941)
      }else{
        for k in -1...1 {
          let u=Float(k)*6
          box(u,0,0,4.2,4.6,7,0x676f68,0x868e8a)
          for z:Float in [-2,0,2] {post(pt(u,z,0).plane,base+4,base+6.9,0.38,0x4d4b47)}
        }
      };return
    }
    if s == .solar {
      for i in -3...3 {
        let offset=Float(i)*2.75
        for j in -2...2 {
          let u=Float(j)*3.82
          quad(pt(u-1.82,offset-1.1,0.47),pt(u+1.82,offset-1.1,0.47),pt(u+1.82,offset+1.1,1.9),pt(u-1.82,offset+1.1,1.9),mat(8))
          box(u,offset,0,1.2,0.18,0.18,mat(10),mat(10))
        }
      };return
    }
    if s == .waterworks {
      for j:Float in [-1,1] {
        let center=pt(j*5,2,0).plane
        post(center,base,base+3.6,4.55,0xacb9bc);post(center,base+3.61,base+3.65,4.08,0x416873)
        box(j*5,2,3.65,3.98,9.2,0.3,0x98a3a7,0x868c8f)
      }
      box(0,-6,0,4+Float(lot.level-1)*0.9,17,4,mat(2),mat(10));return
    }
    let industrial=s == .power || s == .works || s == .garbage || s == .warehouse
    let low=s == .cottage || s == .rowhouse || s == .eco
    let w:Float=low ? 11+seed*4:(industrial ? 19:16.5+seed*2.2)
    let d:Float=low ? 11.6:17
    let vertical=hashF(lot.id*211)
    let floors=lot.customization?.floors ?? (s.floors>12 ? Int(Float(s.floors)*(0.68+vertical*vertical*1.23)):max(1,s.floors+Int(Float(s.floors)*vertical*0.44)))
    let h=Float(floors)*3.28+(industrial ? 3.2:0)
    let office=[Use.office,.tech,.corporate,.finance,.hotel].contains(s)
    let facade=tint>100 ? tint:mat(office ? 4+(tint%3):industrial ? 3:tint%3)
    if low {
      box(0,-1,0,h,w,d,facade,mat(10))
      let e=h+2.75
      for i:Float in [-1,1] {
        let a=pt(i*(w/2+0.55),-7.3,h),b=pt(i*(w/2+0.55),5.3,h)
        quad(a,b,pt(0,5.3,e),pt(0,-7.3,e),mat(7))
        tri(pt(-w/2,-1+i*d/2,h),pt(w/2,-1+i*d/2,h),pt(0,-1+i*d/2,e),mat(9))
      }
      box(w/4,-2,h,h+2.2,0.88,0.75,mat(9),mat(10))
      box(0,5.2,2.6,2.85,5.2,2.1,mat(10),mat(10))
      canopy(-8,6,6);canopy(7,-8,5)
    }else {
      box(0,0,0,min(4.8,h),19.5,18.6,mat(4),mat(10))
      let articulated=floors>14 && seed>0.38
      if articulated {
        let mid=Float(floors*2/3)*3.28
        box(0,0,4.6,mid,w,d,facade,mat(10))
        box(0,0,mid,h,w-3.6,d-2.3,mat(office ? 6:2),mat(10))
        for side:Float in [-1,1] {
          box(side*(w-0.2)/2,0,mid,mid+1,0.16,d,mat(8),mat(8))
          box(0,side*(d-0.2)/2,mid,mid+1,w,0.16,mat(8),mat(8))
        }
      }else{box(0,0,4.6,h,w,d,facade,mat(10))}
      box(0,9.43,0,3.4,4.2,0.44,mat(8),mat(9))
      for i:Float in [-1,0,1]{box(i*2,9.69,0,3.42,0.12,0.18,0x504d49,0x484441)}
      box(0,0,4.5,4.92,20.2,19.2,mat(9),mat(9))
      if floors>6 {
        for f in stride(from:7,to:floors,by:office ? 6:3){
          let y=Float(f)*3.28
          let inset=articulated && f>floors*2/3
          box(0,0,y,y+0.24,w+(inset ? -3.3:0.48),d+(inset ? -2:0.48),mat(9),mat(10))
        }
        for side:Float in [-1,1] {
          let crown=articulated ? Float(floors*2/3)*3.28:h
          let ribs=office && seed<0.58 ? 5:2
          for j in 0..<ribs {
            let z=(Float(j)/Float(ribs-1)-0.5)*(d-0.6)
            box(side*w/2,z,4.8,crown+0.41,0.53,0.68,mat(9),mat(9))
          }
          if !office {box(side*w/2,0,4.8,crown+0.41,1.4,3.1,mat(1),mat(9))}
          if !office {
            for f in 2..<floors {
              let y=Float(f)*3.28
              if articulated && f>=floors*2/3 {continue}
              box(side*w*0.28,d/2+0.44,y,y+0.20,4,1.3,mat(9),mat(9))
              box(side*w*0.28,d/2+1.03,y+0.2,y+1.07,4,0.13,mat(8),mat(10))
            }
          }
        }
      }
      box(0,0,h,h+0.38,w+(articulated ? -3:0.55),d+(articulated ? -1.7:0.55),mat(9),mat(10))
      if office && vertical>0.59 {
        box(-2.3,-1,h+0.4,h+4.1,6.9,8.4,mat(3),mat(9))
        let antenna=pt(-2,-2,h)
        post(antenna.plane,base+h+4,base+h+11,0.25,0x655f57)
        post(antenna.plane,base+h+11,base+h+15.5,0.105,0xdfdcd1)
      }
      box(-2.5,-2,h+0.35,h+2.6,5.2,5.8,mat(9),mat(10))
      for j in 0...2 {
        let v=Float(j*3)-4
        box(4.1,v,h+0.35,h+1.6,2.1,2.1,0xa5a8a0,0x8c908b)
        post(pt(4.1,v,0).plane,base+h+1.6,base+h+1.74,0.76,0x555855)
      }
      for side:Float in [-1,1] {box(0,side*9.35,3.55,3.77,9.5,1.9,mat(10),mat(10))}
      if s == .clinic {
        box(0,1,h+0.43,h+0.54,7,1.6,0xc44735,0xc44735);box(0,1,h+0.44,h+0.55,1.6,7,0xc44735,0xc44735)
      }
      if industrial {
        for j:Float in [-1,1] {
          let location=pt(j*5,-4,0).plane
          post(location,base+h,base+h+10,1.1,0x8b8275)
          for k in 0...4 {
            let level=base+h+10+Float(k)*1.82
            post(location,level,level+1.82,0.83,k%2==0 ? 0xa75348:0xd3cdb9)
          }
        }
      }
      canopy(9.7,9.9,4.2);canopy(-9.7,9.9,5.5)
    }
    if lot.level>1 {
      for i in 1..<lot.level {box(Float(i)*3-8,5,h+0.4,h+2.5,2.6,4,mat(8),mat(8))}
    }
  }
}
