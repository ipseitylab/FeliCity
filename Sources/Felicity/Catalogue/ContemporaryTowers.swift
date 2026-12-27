import simd
import Foundation

extension Exterior {
    mutating func skyline() {
        let tall=type == .tower || type == .hotel
        let local=edition == .local,regional=edition == .regional
        let height=Float(spec.floors)*3.5
        let podium:Float=min(height*0.3,regional ? 8.54:5.38)
        let center=V2(0,-d*0.076)
        let base=Loop(center,[w*0.849,d*0.722],w*0.387,segments:6)
        volume(base.scaled(0.903),0,podium,Finish.lobby)
        let podiumGardens=regional && (type == .tower || type == .corporate || type == .hotel)
        volume(base,podium-0.32,podium+0.073,Finish.pale,roof:podiumGardens ? Finish.planted:Finish.deck,bottom:Finish.timber)
        colonnade(base.scaled(0.961),podium-0.34,4.65)
        if podiumGardens {gardenEdge(base.scaled(0.97),podium+0.08,ratio:0.89)}
        let front=center.y+0.653*d
        door(0,front,min(w*0.58,5.3))
        awning(0,front,3.41,w*0.94,1.83,Finish.steel)
        slab(0,(front+d)*0.5,0.08,w*0.775,d-front,Finish.deck)
        if type == .hotel {
            shopSign(edition.choose("INN","中央酒店","RESORT"),at:[0,3.799,front+0.565],width:min(5.2,w*0.86))
        }
        if type == .office || type == .corporate {
            let entry=edition.choose("STUDIO","城际大厦","ATRIUM")
            shopSign(entry,at:[0,3.81,front+0.534],width:4.072)
        }
        let count=regional && type != .tech ? 2:1
        let glass=type == .finance ? Finish.graphite:type == .tech ? Finish.jade:Finish.curtain
        let finish=type == .hotel || type == .finance ? Finish.brass:Finish.white
        let turn:Float=type == .tech ? edition.choose(-0.385,0.72,1.033):type == .corporate ? 0.215:type == .tower ? 0.16:0
        for index in 0..<count {
            let side:Float=index==0 ? -1:1
            let n=max(3,spec.floors-(index==0 ? 0:3))
            let start=V2(count==1 ? 0:side*w*0.398,center.y+side*d*0.07)
            let extents=V2((count==1 ? 0.641:0.337)*w,(count==1 ? 0.566:0.534)*d)
            let h=height*(index==0 ? 1:0.783)
            func profile(_ t:Float)->Loop {
                let twist=turn*(t*t*(3-2*t))
                let shift:V2=type == .tech ? V2(w*0.129*sin(t*4.71),d*0.075*t):V2(-w*0.027*t,0)
                let taper:Float=type == .corporate ? (t>0.79 ? 0.73:t>0.5 ? 0.89:1):
                    type == .tech ? 0.957-0.137*sin(t*Float.pi):type == .finance ? 1-0.232*t:1-0.083*t
                let radius=min(extents.x,extents.y)*(type == .tech ? 0.73:type == .tower ? 0.69:local ? 0.134:0.36)
                return Loop(start+shift,extents*taper,radius,rotation:twist,segments:type == .tech ? 5:3)
            }
            for k in 0..<n {
                let t=Float(k)/Float(n),end=Float(k+1)/Float(n)
                let a=profile(t),b=profile(end)
                let low=mixF(podium,h,t),high=mixF(podium,h,end)
                loft(a,low,b,high,glass,top:k==n-1 ? Finish.roof:nil)
                tier=1
                if tall {
                    let wave:Float=type == .tower ? sin(t*Float.pi*4)*0.034:0
                    balcony(a.scaled(1.113+wave),low,finish:finish)
                }else{
                    let skin=a.scaled(1.022)
                    let band:Float=type == .tech && k%4==0 ? 0.67:0.205
                    volume(skin,low,low+band,finish)
                }
                if type == .finance || type == .corporate || type == .tech || type == .office {
                    tier=2
                    for ix in a.v.indices {
                        let after=(ix+1)%a.v.count
                        let p=a.v[ix],q=b.v[ix]
                        let span=distance(p,a.v[after])
                        if span<1.45 {continue}
                        let steps=max(1,Int(span/1.93))
                        for j in 0...steps {
                            let f=Float(j)/Float(steps)
                            let v=lerp(p,a.v[after],f),u=lerp(q,b.v[after],f)
                            tube(xyz(v,low),xyz(u,high),0.117,0.117,finish,sides:4)
                        }
                    }
                }
                if type == .corporate && (k==n/2 || k==n*4/5) {gardenEdge(a.scaled(1.034),low,ratio:0.82,trees:true)}
                tier=0
            }
            let crown=profile(1)
            volume(crown.scaled(1.035),h-0.036,h+0.48,finish,roof:Finish.roof)
            frame(crown,crown.scaled(0.93),h+0.48,h+1.21,glass,top:finish)
            volume(crown.scaled(0.53),h+0.4,h+2.7,Finish.louvers,roof:Finish.alloy)
            let core=crown.center
            if extents.x>4.5 && extents.y>4.5 {
                if count==1 && extents.x>6.28 {
                    for dir:Float in [-1,1] {chiller(core.x+1.28*dir,core.y,h+2.7,2.45)}
                }else{chiller(core.x,core.y,h+2.7,2.32)}
            }
            if type == .finance || type == .corporate {
                let center=crown.center
                post(center.x,center.y,h+2.7,h+7.8,0.139,Finish.alloy)
                post(center.x,center.y,h+7.8,h+8.32,0.102,0xea453e)
            }
        }
        if count==2 {
            let loop=Loop(center,[w*0.213,2.17],1.662)
            let bridge=height*0.67
            volume(loop,bridge,bridge+3.64,Finish.curtain,roof:Finish.planted,bottom:Finish.timber)
            frame(loop.scaled(1.042),loop,bridge,bridge+0.255,finish,top:finish)
            gardenEdge(loop,bridge+3.68)
        }
        datum=height+0.49
        treesAtFront(regional ? 4:2)
    }

    mutating func terracedBlock() {
        let campus=type == .college || type == .university
        let planting=type == .eco
        let color=campus ? Finish.timber:edition.choose(Finish.cedar,Finish.white,Finish.limestone)
        let shared=edition == .regional
        let count=shared ? 2:1
        let height:Float=Float(spec.floors)*3.36
        let front=d*0.536
        let base=Loop([0,-0.067*d],[w*0.843,d*0.668],w*0.169)
        volume(base.scaled(0.921),0,3.86,Finish.curtain,roof:Finish.roof)
        volume(base,3.68,4.02,color,roof:planting ? Finish.planted:Finish.deck,bottom:Finish.timber)
        door(0,front)
        awning(0,front+0.02,3.55,6.13,1.54,color)
        slab(0,(d+front)/2,0.073,5.12,d-front,Finish.concrete)
        for k in 0..<count {
            let dx:Float=k==0 ? -1:1
            let n=max(1,spec.floors-1-k)
            let x=shared ? dx*w*0.412:0
            let z = -0.091*d
            let width:Float=shared ? w*0.335:w*0.763
            let rotation=shared ? dx*0.062:0
            for index in 0..<n {
                let base=4.02+Float(index)*3.36
                let taper=Float(index)/Float(n)
                let step=Float((index+1)/2)*min(1.46,d*0.75/Float(n))
                let cx=x
                let pos=V2(cx,z-0.68*step)
                let size=V2(width*(1-0.085*taper),d*0.591-step*0.49)
                let curve:Float=planting ? 2.67:0.48
                let plan=Loop(pos,size,curve,rotation:rotation,segments:4)
                let slab=Loop(pos,size+V2(0.48,0.62),curve+0.24,rotation:rotation,segments:4)
                volume(plan,base,base+3.36,campus ? Finish.curtain:Finish.living,roof:index==n-1 ? Finish.roof:nil)
                balcony(slab,base,lip:1.18,finish:color,glass:!campus)
                if index%2==0 || campus {
                    fins(plan,from:base,to:base+3.36,spacing:campus ? 1.68:3.21,width:0.18,depth:0.62,material:campus ? Finish.timber:Finish.white)
                }
                if planting && index%4==1 {
                    tier=1
                    let start=pos.y+size.y+0.23
                    block(pos.x,start,base+0.53,width*1.52,0.47,0.39,Finish.canopy)
                    tier=0
                }
                if index==n-1 {
                    volume(slab,base+3.36,base+3.72,color,roof:planting ? Finish.planted:Finish.roof)
                    if planting || (shared && k==0) {
                        gardenEdge(slab.scaled(0.937),base+3.72,ratio:0.79,trees:true)
                    }
                    panels(pos,base+3.72,min(4,max(2,Int(width*0.58))),rows:1)
                }
            }
        }
        if shared && campus {
            lantern([0,0],4,min(height,16),[w*0.17,d*0.35])
        }
        treesAtFront(shared ? 6:2)
        datum=height+1.13
    }
}
