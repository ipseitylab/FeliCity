import Foundation
import simd

/// Derive short infill slabs from neighbouring parallel stands. These are
/// service surfaces only. Aircraft still follow their booked taxi route.
struct ApronSeam {
    let gate:Int,neighbor:Int
    let a,b,c,d:V3
    let area:Plot
    init?(_ first:Airside,_ other:Airside,sites:[Lot],pavements:[Airside]) {
        let along=first.axis,normal=perp(along)
        guard first.kind.stand,other.kind.stand,dot(along,other.axis)>0.9994 else{return nil}
        let sign:Float=dot(other.a.plane-first.a.plane,normal)>0 ? 1:-1
        let x=xyz(normal*(sign*first.kind.width*0.5),0)
        let y=xyz(perp(other.axis)*(sign*other.kind.width*0.5),0)
        let u=first.a+x,v=first.b+x,p=other.a-y,q=other.b-y
        let shift=dot((p-u).plane,along)
        let start=max(0,shift),end=min(first.span,dot((q-u).plane,along))
        guard end-start>32,abs(shift)<14 else{return nil}
        a=lerp(u,v,start/first.span)
        b=lerp(u,v,end/first.span)
        c=lerp(p,q,(end-shift)/(other.span*dot(along,other.axis)))
        d=lerp(p,q,(start-shift)/(other.span*dot(along,other.axis)))
        let left=dot((d-a).plane,normal)*sign,right=dot((c-b).plane,normal)*sign
        guard min(left,right)>0.1,max(left,right)<56,
              abs(a.y-d.y)<0.19+0.025*left,abs(b.y-c.y)<0.19+0.025*right else{return nil}
        let plot=Plot(center:(a.plane+b.plane+c.plane+d.plane)*0.25,axis:along,half:[(end-start)/2,max(left,right)/2])
        guard !sites.contains(where:{plot.overlaps(Plot($0),clearance:0.04)}),
              !pavements.contains(where:{s in s.id != first.id && s.id != other.id &&
                (s.kind != .taxiStrip || abs(dot(s.axis,along))>0.55) && plot.overlaps(s.plot,clearance:0.01)}) else{return nil}
        gate=first.id;neighbor=other.id;area=plot
    }
    func point(_ s:Float,_ t:Float)->V3 {
        lerp(lerp(a,b,s),lerp(d,c,s),t)
    }
}

extension Geometry {
    mutating func joinAprons(_ air:Airfield,city:City,net:Network,area:Boundary,footprint:inout Set<Int>) {
        let land=city.land,stands=air.stands
        let sites=city.town.lots.filter{area.contains($0.center)}
        for i in stands.indices {
            for j in stands.indices where j>i {
                guard let seam=ApronSeam(stands[i],stands[j],sites:sites,pavements:air.pavements) else{continue}
                let plot=seam.area
                guard area.encloses(plot),!plot.obstructed(by:net),
                      !city.town.rapid.stations.values.contains(where:{$0.servesHouse && plot.overlaps($0.plot)}),
                      (plot.corners+[plot.center]).allSatisfy({land.depth($0)<0.12 && abs(land.h($0)-seam.a.y)<5.4}) else{continue}
                let w=2*plot.half.y,l=2*plot.half.x
                let m=Int(ceil(w/6.25)),n=Int(ceil(l/6.25))
                func grade(_ q:V2,_ h:Float)->Float {
                    let p=q-plot.center
                    let x=clamp(0.5+dot(p,plot.x)/l,0,1)
                    let z=clamp(0.5+dot(p,plot.z)/w,0,1)
                    return mixF(seam.point(x,dot(plot.z,(seam.d-seam.a).plane)>0 ? z:1-z).y-0.18,h,smooth(plot.distanceToBoundary(q)/4))
                }
                let radius=length(plot.half)+6
                cache.estates.clearPath(plot)
                floor.region.edit(plot.center,plot.center,radius,core:land.bed){p,y in grade(p,y)}
                Land.box(plot.center,plot.center,radius){k,p in
                    if plot.contains(p,extra:4){footprint.insert(k);floor[k]=grade(p,floor[k])}
                }
                func mark(_ x:Float,_ y:Float,_ lo:Float,_ hi:Float,_ pigment:Int,_ bias:Float) {
                    let r=V3(0,0.017+bias,0)
                    quad(seam.point(x,lo)+r,seam.point(y,lo)+r,seam.point(y,hi)+r,seam.point(x,hi)+r,pigment)
                }
                for u in 0..<n {
                    let a=Float(u)/Float(n),b=Float(u+1)/Float(n)
                    for v in 0..<m {
                        let c=Float(v)/Float(m),d=Float(v+1)/Float(m)
                        let paint=[0x999d9a,0x9d9f9b,0x9c9e9b,0x9b9d99][(u*31+v*79+v*v)%4]
                        mark(a,b,c,d,paint,0)
                    }
                    mark(a,a+0.034/l,0,1,0x616964,0.018)
                    if w>12 {
                        mark(a,b,0.5-3.45/w,0.5+3.45/w,0x616569,0.025)
                        for side:Float in [-1,1] {
                            let line=0.5+side*3.22/w
                            mark(a,b,line-0.08/w,line+0.08/w,0xf2efe5,0.046)
                        }
                        mark(a,(a+b)/2,0.5-0.082/w,0.5+0.082/w,0xe8e5d9,0.047)
                    }
                }
                for v in 1..<m {let c=Float(v)/Float(m);mark(0,1,c,c+0.034/w,0x646765,0.013)}
            }
        }
    }
}
extension Geometry {
    /// Keep low stationary service equipment in the marked bays at the
    /// forward edge of the stand. Do not put vehicles on a live taxiway.
    mutating func groundHandling(_ gate:Airside) {
        let along=gate.axis,side=perp(along)
        let half=gate.kind.width/2,freight=gate.kind.freight
        func p(_ x:Float,_ z:Float,_ y:Float)->V3 {
            lerp(gate.a,gate.b,z/gate.span)+xyz(side*x,0.022+y)
        }
        // Base and roof are descriptors of the visible surfaces, in metres.
        func item(_ x:Float,_ z:Float,_ w:Float,_ l:Float,_ h:Float,_ top:Float,_ wall:Int,_ cap:Int) {
            let u=w/2,v=l/2
            let a=p(x-u,z-v,top),b=p(x+u,z-v,top),c=p(x+u,z+v,top),d=p(x-u,z+v,top)
            let dh=V3(0,top-h,0)
            quad(a,b,c,d,cap)
            quad(a-dh,b-dh,b,a,wall);quad(b-dh,c-dh,c,b,wall)
            quad(c-dh,d-dh,d,c,wall);quad(d-dh,a-dh,a,d,wall)
        }
        let column=half-4.54
        if gate.span>57 {
            let z=gate.span*0.942
            let light=p(-column,z,0)
            let height:Float=half>32 ? 19.2:13.4
            item(-column,z,1.13,1.13,0,0.52,0x85857b,0xa7a9a6)
            post(light.plane,light.y+0.52,light.y+height,0.137,0x858f92)
            item(-column,z,2.51,0.23,height-0.41,height-0.21,0x454f53,0x75858c)
            for j in -1...1 {
                let x = -column+Float(j)*0.84
                item(x,z-0.25,0.714,0.39,height-0.36,height+0.11,0x34434a,0x78888d)
                item(x,z-0.455,0.633,0.02,height-0.31,height+0.06,0xe4e8df,0x93a4ac)
            }
            lamps.append(light+V3(0,height-0.58,0))
        }
        let bay=half-5.03,head=gate.span*0.733
        let count=min(freight ? 4:3,max(1,Int((gate.span*0.17)/3.18)))
        for i in 0..<count {
            let z=head+Float(i)*3.18
            for mark:Float in [-1,1] {
                for axle:Float in [-0.73,0.73] {
                    let x=bay+mark*0.81
                    item(x,z+axle,0.225,0.44,0.033,0.43,0x222728,0x3a3c39)
                }
            }
            item(bay,z,1.92,2.53,0.35,0.57,0xc8a044,0x5c645f)
            if i>0 {item(bay,z-1.59,0.163,0.71,0.367,0.453,0x44484a,0xe1ab34)}
            if freight {
                // Foil-wrapped units, net bands and carrier skid.
                item(bay,z,1.74,2.24,0.57,0.73,0x51585a,0x7b8386)
                item(bay,z,1.69,2.18,0.73,2.32,0x929b9d,0xbbc2c1)
                for distance:Float in [-0.74,-0.31,0.31,0.74] {
                    item(bay,z+distance,1.726,0.065,0.7,2.347,0x426477,0x48677a)
                }
                item(bay,z-1.10,0.75,0.039,1.42,1.86,0xd6d9d2,0xa4a9a6)
            }else{
                item(bay,z,1.85,2.41,0.57,1.79,0x4c626d,0x83959d)
                item(bay,z,1.91,2.48,1.78,1.93,0x99a8ae,0xd1d4d3)
                for side:Float in [-1,1] {
                    for delta:Float in [-1.16,0,1.16] {
                        item(bay+side*0.935,z+delta,0.062,0.078,0.56,1.79,0xb0b3b1,0xdadbd9)
                    }
                }
            }
        }
        // Tow tractor. Low cab, broad windscreen, beacon, wheel arches.
        let z=head+Float(count)*3.18
        for side:Float in [-1,1] {
            for axle:Float in [-0.78,0.83] {
                item(bay+side*0.814,z+axle,0.268,0.628,0.012,0.62,0x262b2c,0x383c3c)
            }
        }
        item(bay,z,1.863,2.85,0.38,0.93,0xe3e4de,0xcdd2cf)
        item(bay,z+0.53,1.72,1.47,0.9,1.23,0xc78b29,0x9b793b)
        item(bay,z+0.55,1.67,1.423,1.23,1.94,0x253b47,0x40474a)
        item(bay,z+0.55,1.78,1.51,1.94,2.04,0xcdd0cb,0xe7e8e6)
        let beacon=p(bay,z+0.43,2.04)
        post(beacon.plane,beacon.y,beacon.y+0.196,0.08,0xdb801e)
    }
}
