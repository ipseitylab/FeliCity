import simd
import Foundation

extension Exterior {
    mutating func culturalPavilion() {
        let xscale=w*0.912,zscale=d*0.792
        let center=V2(0,-d*0.067)
        let local=edition == .local,regional=edition == .regional
        let height:Float=edition.choose(10.8,16.1,21.7)
        let podium:Float=local ? 3.4:5.28
        let n=regional ? 72:52
        let footprint=Loop(center,[xscale,zscale],zscale*0.544,segments:8)
        let court=Loop(center,[xscale*0.73,zscale*0.768],zscale*0.44,segments:7)
        volume(footprint,0,0.68,Finish.pale,roof:Finish.concrete)
        volume(court,0.68,podium,Finish.curtain,roof:Finish.roof)
        fins(court,from:0.9,to:podium,spacing:1.45,width:0.094,depth:0.29,material:Finish.alloy)
        for i in 0..<5 {
            let z=center.y+zscale+Float(i)*0.384+0.18
            block(0,z,0.68-Float(i)*0.129,1.03*xscale,0.399,0.68-Float(i)*0.129,Finish.limestone)
        }
        let front=center.y+zscale*0.768
        door(0,front+0.12,4.91,0.68)
        for sign:Float in [-1,1] {
            tree(sign*(w-2.04),d-2.6,5.37)
            tree(sign*(w-2.04),-d+2.33,6.75)
            glow(sign*xscale*0.42,front+0.2,3.31)
        }
        switch type {
        case .operaHouse:
            // Thin swept shells rise independently from a shared podium.
            // Each has its own crown line, rib spacing and reveal.
            let sails=edition.choose(2,3,5)
            let shell=Loop(count:n){t in center+V2(xscale*0.78*cos(t),zscale*0.787*sin(t))}
            loft(shell,podium-0.36,shell.scaled(0.93),height*0.549,Finish.curtain,top:Finish.seam)
            for wing in 0..<sails {
                let dx=2*xscale/Float(sails)
                let offset=dx*(Float(wing)+0.5)-xscale
                let phase=Float(wing)*1.47+0.16
                let finish=wing%2==0 ? Finish.ceramic:(regional ? Finish.brass:Finish.white)
                func shell(_ s:Float,_ t:Float)->V3 {
                    let f=s*2-1
                    let arch=sqrt(max(0,1-f*f))
                    let z=zscale*(t*1.75-0.87)
                    let rise=0.45+0.28*sin(t*Float.pi)+0.18*cos(phase+t*3.14)
                    let h=height*rise+arch*dx*0.45
                    let lift=max(h,podium+0.74)
                    let x=offset+f*dx*0.49+sin(t*Float.pi+phase)*0.52
                    return V3(x,lift,z+center.y+t*arch*1.15)
                }
                var rim=[V3]()
                for i in 0..<12 {
                    for j in 0..<16 {
                        let a=Float(i)/12,b=Float(i+1)/12,u=Float(j)/16,v=Float(j+1)/16
                        let p=shell(a,u),q=shell(b,u),r=shell(b,v),s=shell(a,v)
                        quad(p,q,r,s,finish)
                        if i==0 || i==11 {
                            let end=i==0 ? p:q,last=i==0 ? s:r
                            let p0=xyz(end.plane*0.76,podium-0.51),p1=xyz(last.plane*0.76,podium-0.51)
                            quad(p0,end,last,p1,Finish.seam)
                        }
                        if j==0 || j==15 {
                            let edge=j==0 ? p:s,last=j==0 ? q:r
                            let p0=xyz(edge.plane*0.79,podium-0.49),p1=xyz(last.plane*0.79,podium-0.49)
                            quad(p0,edge,last,p1,Finish.jade)
                            tier=2
                            tube(edge,last,0.122,0.122,Finish.pale,sides:5)
                            tube(edge,p0,0.061,0.082,Finish.brass,sides:4)
                            tier=0
                            if j==15 {rim.append(edge)}
                        }
                        if i%3==0 {
                            tier=1
                            tube(p,s,0.045,0.046,Finish.steel,sides:4)
                            tier=0
                        }
                    }
                }
                if let p=rim.first {glow(p.x,p.z,p.y-0.35)}
            }
        case .publicLibrary:
            let count=edition.choose(2,3,5)
            for i in 0..<count {
                let t=Float(i)/Float(count-1)
                let base=podium+t*(height-podium)*(1-1/Float(count))
                let top=base+(height-podium)/Float(count)
                let direction=Float(i%2)*2-1
                let ctr=center+V2(direction*w*0.086,-t*d*0.115)
                let loop=Loop(ctr,[xscale*(0.866-t*0.153),zscale*(0.913-t*0.17)],1.54,rotation:direction*0.154)
                let glass=loop.scaled(0.945)
                volume(glass,base,top,Finish.curtain)
                frame(loop,glass,base-0.18,base+0.33,Finish.cedar,top:Finish.timber,bottom:Finish.cedar)
                volume(loop,top-0.41,top+0.06,Finish.limestone,roof:Finish.planted)
                fins(glass,from:base,to:top,spacing:1.18,width:0.137,depth:0.61,material:Finish.timber,slant:0.19)
                if i==count-1 {
                    gardenEdge(loop.scaled(0.941),top+0.06,trees:true)
                    lantern(ctr,top,top+1.06,[w*0.39,d*0.19])
                }
            }
        default:
            let radius=min(xscale,zscale)*0.837
            let x=regional ? -0.18*xscale:0
            let c=center+V2(x,0)
            let base=Loop(count:n){t in c+V2(cos(t),sin(t))*radius}
            volume(base,podium-0.2,podium+0.6,Finish.steel,roof:Finish.graphite)
            let rings=local ? 8:12
            for i in 0..<rings {
                let a=Float(i)*Float.pi/Float(2*rings),b=Float(i+1)*Float.pi/Float(2*rings)
                let y=podium+0.58
                let lo=base.scaled(cos(a)),hi=base.scaled(max(0.0001,cos(b)))
                let y0=y+radius*sin(a),y1=y+radius*sin(b)
                loft(lo,y0,hi,y1,i%5==2 ? Finish.jade:Finish.alloy)
                tier=2
                for j in stride(from:0,to:n,by:3){
                    let k=(j+((i%2==0) ? 1:n-1))%n
                    tube(xyz(lo.v[j],y0),xyz(hi.v[k],y1),0.064,0.044,Finish.white,sides:4)
                }
                tier=0
            }
            if !local {
                let ring=Loop(count:56) {t in center+V2(xscale*cos(t),zscale*sin(t))}
                frame(ring,ring.scaled(0.78),podium+1.4,podium+2.14,Finish.white,top:Finish.pale,bottom:Finish.jade)
                colonnade(ring.scaled(0.907),podium+1.43,4.84)
            }
            if regional {lantern([w*0.51,center.y],podium,height*0.73,[w*0.206,d*0.268])}
        }
        datum=self.height
    }
}
