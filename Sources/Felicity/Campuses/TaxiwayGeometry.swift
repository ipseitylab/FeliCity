import Foundation
import simd

extension Geometry {
    mutating func aviationGround(_ city:City,_ footprint:inout Set<Int>,_ net:Network) {
        for group in city.town.estates {
            guard let air=group.flights else{continue}
            let sites=city.town.members(group.id)
            let tipClearance=max(18,air.stands.map{$0.kind.width*0.5}.max() ?? 0)
            joinAprons(air,city:city,net:net,area:group.area,footprint:&footprint)
            for s in air.pavements {
                let form=s.plot
                let count=max(1,Int(ceil(s.span/32)))
                let obstacleMargin:Float=s.kind.stand ? form.half.y+2:s.kind == .taxiStrip ? tipClearance+4:max(tipClearance+14,51)
                for j in 0..<count {
                    let a=lerp(s.a,s.b,Float(j)/Float(count)),b=lerp(s.a,s.b,Float(j+1)/Float(count))
                    let pad=form.half.y+26
                    func grade(_ p:V2,_ value:Float)->Float {
                        let surface=s.projection(p).y-0.195
                        let shoulder=clamp(abs(surface-value)*4.2+5,7,23)
                        return mixF(surface,value,smooth((form.distanceToBoundary(p)-1.5)/shoulder))
                    }
                    floor.region.edit(a.plane,b.plane,pad,core:city.land.bed){q,y in grade(q,y)}
                    Land.box(a.plane,b.plane,pad){i,q in
                        if form.contains(q,extra:6) {footprint.insert(i)}
                        floor[i]=grade(q,floor[i])
                    }
                    cache.estates.clearPath(Plot(center:(a.plane+b.plane)/2,axis:s.axis,half:[18,obstacleMargin]))
                }
                if s.kind.stand {serviceApron(s,sites:sites,land:city.land,footprint:&footprint)}
                airPavement(s)
                if s.kind.stand {groundHandling(s)}
                if clipped{return}
            }
        }
    }
    private mutating func airPavement(_ s:Airside) {
        let n=perp(s.axis),radius=s.kind.width/2
        let tone=s.kind == .runwayStrip ? 0x494e50:s.kind.stand ? 0x9b9d99:0x666c6d
        let base:Float=s.kind == .runwayStrip ? 0.059:s.kind.stand ? 0.017:0.036
        let white=0xe7e5df,gold=0xe9b337
        func p(_ d:Float,_ z:Float,_ y:Float=0)->V3 {lerp(s.a,s.b,d/s.span)+xyz(n*z,base+y)}
        func rect(_ a:Float,_ b:Float,_ x:Float,_ w:Float,_ paint:Int,_ h:Float=0.047){
            quad(p(a,x-w/2,h),p(b,x-w/2,h),p(b,x+w/2,h),p(a,x+w/2,h),paint)
        }
        let count=Int(ceil(s.span/24))
        for i in 0..<count {
            let a=Float(i)*24,b=min(s.span,a+24)
            rect(a,b,0,radius*2,tone,0)
            for sign:Float in [-1,1] {
                let z=sign*radius
                quad(p(a,z),p(b,z),p(b,z,-1.54),p(a,z,-1.54),0x686b6a)
                if !s.kind.stand {
                    rect(a,b,z-sign*0.42,0.226,s.kind == .runwayStrip ? white:gold)
                    if s.kind == .runwayStrip {rect(a,b,z-sign*1.73,0.139,0x777d7e,0.022)}
                    let v=p(a+0.32,z-sign*0.65)
                    post(v.plane,v.y,v.y+0.283,0.117,s.kind == .runwayStrip ? 0xe8f8ff:0x3776c9)
                    if i%2==0 {lamps.append(v+[0,0.48,0])}
                }
            }
        }
        if s.kind == .runwayStrip {
            for i in stride(from:Float(69),through:s.span-79,by:31){rect(i,min(s.span-62,i+17.8),0,0.738,white)}
            let heading=Int((atan2(s.axis.x,-s.axis.y)*18/Float.pi).rounded())
            for rev in [false,true] {
                func end(_ t:Float)->Float {rev ? s.span-t:t}
                func point(_ u:Float,_ v:Float)->V3 {p(end(v),rev ? u:-u,0.071)}
                for sign:Float in [-1,1] {
                    for k in 0..<6 {rect(end(9),end(32),sign*(3+Float(k)*3.08),1.66,white)}
                    rect(end(0.83),end(2.35),sign*10.87,21.53,white)
                    rect(end(186),end(212),sign*9.7,5.47,white)
                    for k in 0..<3 {rect(end(108),end(124),sign*(8+Float(k)*2.89),1.52,white)}
                    for i in 0..<24 {
                        let a=Float(i)*8.73+61,dx=sign*(3.8+hashF(i*61)*0.28)
                        rect(end(a),end(a+7.21),dx,0.418,0x3f4245,0.023)
                    }
                    for i in 0...6 {
                        let q=point(sign*Float(2+i*3),1.65)
                        post(q.plane,q.y+0.035,q.y+0.159,0.188,0x29d897)
                    }
                }
                let figures=[0x3f,6,0x5b,0x4f,0x66,0x6d,0x7d,7,0x7f,0x6f]
                let bars:[(V2,V2)]=[([-1,1],[1,1]),([1,1],[1,0]),([1,0],[1,-1]),([1,-1],[-1,-1]),([-1,-1],[-1,0]),([-1,0],[-1,1]),([-1,0],[1,0])]
                let number=(heading+35+(rev ? 18:0))%36+1
                for (j,v) in [number/10,number%10].enumerated(){
                    for (k,bar) in bars.enumerated() where (figures[v]>>k)&1==1 {
                        let off=V2(Float(j)*6.45-3.225,50)
                        let a=bar.0*V2(2.25,8.13)+off,b=bar.1*V2(2.25,8.13)+off
                        let u=perp(unit(b-a))*0.553
                        quad(point(a.x-u.x,a.y-u.y),point(a.x+u.x,a.y+u.y),point(b.x+u.x,b.y+u.y),point(b.x-u.x,b.y-u.y),white)
                    }
                }
            }
        }else{
            let end=s.kind.stand ? s.span*0.79:s.span
            rect(0,end,0,0.346,0x333836,0.076)
            rect(0,end,0,0.173,gold,0.084)
            if s.kind.stand {
                for t:Float in [0.63,0.72,0.793] {rect(t*s.span,t*s.span+0.185,0,4.85,gold)}
                for sign:Float in [-1,1] {
                    rect(2,s.span-3,sign*(radius-2),0.318,0xb73a35)
                    // A striped equipment exclusion box alongside each
                    // stand keeps baggage traffic clear of the wing arc.
                    let lo=s.span*0.71,hi=s.span*0.93
                    let inner=sign*(radius-8),outer=sign*(radius-2)
                    for edge in [lo,hi] {rect(edge,edge+0.18,(inner+outer)*0.5,6.08,white)}
                    rect(lo,hi,inner,0.16,white)
                    for k in stride(from:lo+0.3,through:hi-2.3,by:1.94) {
                        quad(p(k,inner,0.045),p(k+0.19,inner,0.045),p(k+2.14,outer,0.045),p(k+1.95,outer,0.045),white)
                    }
                    for k in stride(from:Float(10),through:s.span-6,by:4.6) {
                        rect(k,k+2.18,sign*(radius-1.17),0.115,white)
                    }
                }
                for k in stride(from:Float(-radius+2),through:radius-1,by:6.25) {
                    rect(0,s.span,k,0.047,0x676c69,0.012)
                }
                for j in stride(from:Float(0),to:s.span,by:6.25) {rect(j,j+0.041,0,2*radius,0x676c69,0.013)}
                rect(s.span-3.3,s.span-3,0,2*radius-4,0xb73a35)
            }else{
                for sign:Float in [-1,1]{
                    let k=sign>0 ? s.span-6.5:6.5
                    rect(k-0.31,k+0.31,0,13,0xe7b742)
                    rect(k+0.98,k+1.43,0,13,0xe7b742)
                }
            }
        }
    }
}
