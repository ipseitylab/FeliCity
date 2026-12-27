import simd
import Foundation

/// Normalised design stations, with independent stem rake and flare. The
/// surface and attached fittings share stations. y=0 is the loaded waterline.
struct LinesPlan {
    let type:SeaHull
    var half:Float {0.5*type.length}
    var beam:Float {0.5*type.beam}
    var ocean:Bool {type == .oceanCarrier}
    var roRo:Bool {type == .vehicleShip}
    var freeboard:Float {
        switch type {
        case .oceanCarrier:12.8
        case .vehicleShip:5.37
        case .aggregateCarrier:3.71
        default:3.9
        }
    }
    var deckColor:Int {ocean ? 0x395955:roRo ? 0x45616b:0x586664}
    var paint:Int {ocean ? 0:roRo ? 3:type == .aggregateCarrier ? 4:5}
    func outline(_ u:Float,_ v:Float,_ sign:Float)->V3 {
        let t=clamp((u-(roRo ? 0.535:0.455))/(roRo ? 0.465:0.545),0,1)
        let end=clamp((-u-0.68)/0.32,0,1)
        let stern=end*end*end
        let side=smooth(clamp(v,0,1))
        let bottom=max(0,-v)
        let sheer=freeboard*(1+0.288*t*t*t+0.036*end*end)
        let stem=pow(t,3.2)
        let rake=(1-side)*(ocean ? 6.85:2.25)*stem
        let counter=(1-side)*(ocean ? 3.66:0.91)*stern+bottom*bottom*half*0.05*end
        let breadth=1-pow(t,2.06-0.24*bottom)
        let flare=pow(max(0.0005,breadth),1.14-0.4*side)
        let taper=1-(roRo ? 0.122:0.183)*stern-0.042*end*end-0.165*(1-side)*stern
        let width=beam*flare*taper*max(0.22,1-pow(bottom,2.67)*0.58)
        let y=v<0 ? type.draft*v:sheer*v
        return V3(u*half-rake+counter,y,width*sign)
    }
    func point(_ x:Float,_ sign:Float,_ rise:Float=0)->V3 {
        var v=outline(x/half,1,sign)
        v.y+=rise
        return v
    }
    func normal(_ u:Float,_ v:Float,_ sign:Float)->V3 {
        let tangent=outline(min(1,u+0.002),v,sign)-outline(max(-1,u-0.002),v,sign)
        let up=outline(u,v+0.003,sign)-outline(u,v-0.003,sign)
        let normal=cross(tangent,up)*sign
        return normal/max(0.000001,length(normal))
    }
    /// 9:9 components plus hemisphere and three material bits, still one
    /// 16 byte vertex. Unpack the normal before interpolation in the MSL.
    static func encoded(_ n:V3,_ kind:Int)->Float {
        let x=Int((clamp(n.x,-1,1)*255.5+255.5).rounded())
        let y=Int((clamp(n.y,-1,1)*255.5+255.5).rounded())
        return -Float(4194304+kind*524288+(n.z<0 ? 262144:0)+(x<<9)+y)
    }
}
extension Exterior {
    mutating func shipSurface(_ plan:LinesPlan) {
        let draft=plan.type.draft,h=plan.freeboard
        let bands:[Float]=[-0.78,-0.49,-0.23,0,(plan.ocean ? 0.67:0.295)/h,0.186,0.339,0.541,0.725,0.866,0.948,1]
        let count=plan.ocean ? 110:70
        for dir:Float in [-1,1] {
            let values=(0...count).map{j in -cos(Float.pi*Float(j)/Float(count))}
            let positions=values.map{u in bands.map{v in plan.outline(u,v,dir)}}
            let normals=values.map{u in bands.map{v in plan.normal(u,v,dir)}}
            for j in 1...count {
                for k in 1..<bands.count {
                    let style=k<=4 ? 1:k==11 ? 2:plan.paint
                    func vertex(_ i:Int,_ index:Int)->V4 {
                        V4(positions[i][index],LinesPlan.encoded(normals[i][index],style))
                    }
                    let a=vertex(j-1,k-1),b=vertex(j,k-1),c=vertex(j,k),d=vertex(j-1,k)
                    envelope += [a,b,c,a,c,d]
                }
                let a=positions[j-1].last!,b=positions[j].last!
                quad(a,b,[b.x,b.y,0],[a.x,a.y,0],plan.deckColor)
            }
        }
        for i in 1..<bands.count {
            let lo=bands[i-1],hi=bands[i]
            let a=plan.outline(-1,lo,-1),b=plan.outline(-1,lo,1),c=plan.outline(-1,hi,1),d=plan.outline(-1,hi,-1)
            let stamp=LinesPlan.encoded(normalize(cross(b-a,c-a)),i<=4 ? 1:plan.paint)
            envelope += [V4(a,stamp),V4(b,stamp),V4(c,stamp),V4(a,stamp),V4(c,stamp),V4(d,stamp)]
        }
        // Rounded bow bulb projecting ahead of the waterline, partially
        // visible at light displacement. The underwater keel stays open.
        var a=V3(plan.half*0.897,-draft*0.39,0)
        for i in 1...8 {
            let k=Float(i)/8
            let b=V3(plan.half*(0.897+0.102*k),-draft*(0.39+0.028*k),0)
            let r=Float(0.294)*draft
            tube(a,b,r*sqrt(max(0,1-(k-0.125)*(k-0.125))),r*sqrt(max(0,1-k*k)),0x733329,sides:9)
            a=b
        }
        height=plan.freeboard*1.3
    }

    mutating func mooringGear(_ p:LinesPlan) {
        let h=p.freeboard,large=p.ocean
        let scale:Float=large ? 1:0.59
        let steel=Finish.steel,ink=0x303739
        let distance:Float=large ? 3.38:2.66
        let steps=Int(2*w/distance)
        for side:Float in [-1,1] {
            for k in 0..<steps {
                let a=p.point((Float(k)*2/Float(steps)-1)*w,side)
                let b=p.point((Float(k+1)*2/Float(steps)-1)*w,side)
                let above=V3(0,large ? 1.19:0.78,0)
                let inset=V3(0,0,-0.21*side)
                tier=1
                tube(a+inset+above,b+inset+above,0.058,0.058,0xd8dcd7,sides:4)
                tier=2
                tube(a+inset,a+inset+above,0.053,0.053,steel,sides:4)
                tube(a+inset+above*0.54,b+inset+above*0.54,0.026,0.026,steel,sides:3)
                if k%5==0 {
                    let n=V3(0,0,-1.04*side)
                    post(a.x,a.z+n.z,a.y-0.11,a.y+scale,scale*0.23,ink)
                    post(a.x,a.z+n.z,a.y+scale*0.84,a.y+scale*1.1,scale*0.35,ink)
                }
            }
            tier=1
            let location=p.outline(0.891,0.75,side)
            let heading=p.normal(0.891,0.75,side)
            let body=location+heading*0.21
            let opening:Float=large ? 1.35:0.71
            tube(body-heading*0.46,body+heading*0.21,opening,opening*0.93,0x626565,sides:14,cap:ink)
            let hinge=body+heading*0.62+V3(0,-1,0)*scale
            tube(body+heading*0.34,hinge,0.21*scale,0.27*scale,Finish.graphite)
            let shaft=unit2(heading)
            tube(hinge-xyz(shaft*1.87,-0.12)*scale,hinge+xyz(shaft*1.87,0.12)*scale,0.23*scale,0.24*scale,ink)
            for dir:Float in [-1,1] {
                let a=hinge+xyz(shaft*(1.67*dir),0)*scale
                tube(a,a+xyz(shaft*(0.62*dir),1.41)*scale,0.43*scale,0.034,ink,sides:5)
            }
            // Paired windlasses, brakes, lines and mooring bitts.
            for u:Float in [0.802,0.86,-0.94] {
                let q=p.point(w*u,side),z=q.z*(u<0 ? 0.65:0.44)
                block(q.x,z,q.y+0.48*scale,3.3*scale,2.28*scale,0.81*scale,0x495f62)
                let y=q.y+1.25*scale
                tube([q.x,y,z-1.18*scale],[q.x,y,z+1.18*scale],0.68*scale,0.68*scale,0x817162,sides:10,cap:steel)
                for sign:Float in [-1,1] {
                    post(q.x+1.71*scale,z+sign*0.64*scale,q.y,q.y+1.16*scale,0.23*scale,ink)
                    let a=V3(q.x,y,z+0.75*sign*scale)
                    tube(a,a+[0,0,0.15*scale],0.88*scale,0.88*scale,0x617379,sides:12,cap:steel)
                }
            }
            if large {
                tier=2
                let line=p.outline(-0.072,0.21,side)
                for i in 0..<22 {
                    block(line.x,side*(p.beam+0.04),0.94+Float(i)*0.2,i%5==0 ? 0.86:0.43,0.083,0.087,0xe5e3d7)
                }
                for i in [-1,1] {
                    let x=Float(i)*0.517*w
                    block(x,side*(p.beam+0.058),h-1.22,2.06,0.32,0.57,ink)
                }
                for x:Float in [-60,48,62] {
                    block(x,side*(p.beam+0.033),h-2.79,2.04,0.075,2.92,0x2f4250)
                    for j in -1...1 {block(x+Float(j)*0.48,side*(p.beam+0.128),h-3,0.075,0.08,2.43,0xa6b0ac)}
                }
            }
        }
        tier=0
        let nose=p.point(w*0.925,1)
        post(nose.x,0,nose.y,nose.y+5.87*scale,0.148*scale,Finish.white)
        block(nose.x,0,nose.y+5.61*scale,0.21,2.1*scale,0.22,Finish.steel)
        for side:Float in [-1,1] {
            let at=p.point(w*0.848,side)
            tube([nose.x,nose.y+4.78*scale,0],[at.x,at.y,at.z*0.8],0.026,0.026,Finish.steel,sides:3)
        }
    }
    private func unit2(_ v:V3)->V2 {perp(unit(v.plane))}
}
extension Exterior {
    mutating func cargoHull(_ type:SeaHull,loaded:Bool,stow:Bool=true){
        let plan=LinesPlan(type:type)
        shipSurface(plan)
        if plan.roRo {
            let h=plan.freeboard
            block(-w*0.136,0,10.95,w*1.64,d*1.741,11-h,0xcfcec4,top:0x838f86)
            block(-w*0.16,0,11.2,w*1.56,d*1.63,0.28,0xdadbd5,top:0x949f98)
            for s:Float in [-1,1] {
                let z=d*0.877*s
                block(-w*0.136,z,h+2.13,w*1.62,0.11,1.31,0x147676)
                block(-w*0.136,z,h+1.18,w*1.62,0.15,0.18,Finish.white)
                tier=1
                for i in 0..<17 {
                    let x=Float(i)*3.24-w*0.888
                    block(x,z,10.26,2.6,0.14,0.12,Finish.steel)
                    block(x,z,9.96,2.18,0.11,0.59,Finish.louvers)
                    block(x+1.48,z,10.89,0.074,0.12,4.2,0xa1a498)
                }
                tier=0
                for i in 0..<8 {
                    let x=Float(i)*5.42-24
                    block(x,4*s,11.31,5.08,3.7,0.213,Finish.solar)
                }
                let p=V3(-w+0.53,3.91,s*5.67)
                tube(p,p+[0.81,7.55,0],0.41,0.5,0x909997,sides:5)
            }
            block(-w+0.69,0,10.1,1.41,10.66,8.35,Finish.graphite)
            for i in -3...3 {block(-w+0.05,Float(i)*1.56,10.04,0.21,0.33,7.97,0x73817b)}
        }else if type == .aggregateCarrier {bulkDeck(plan,loaded:loaded)}
        else if stow {bayStowage(plan,loaded:loaded)}
        deckhouse(plan)
        mooringGear(plan)
        if plan.ocean {
            poopDeck(plan)
            for sign:Float in [-1,1] {
                // The vessel operator and flag are fictional.
                tier=0
                shipLettering("C A P E   W E S T",x:-14,z:(d+0.038)*sign,y:6.49,side:sign,height:5.18)
                tier=1
                let x=w*0.56
                let pos=plan.outline(x/w,0.797,sign)
                shipLettering("PETREL  07",x:pos.x,z:pos.z+sign*0.38,y:pos.y,side:sign,height:0.875)
                for j in 0..<9 {
                    let port=plan.outline(0.78+0.016*Float(j),0.915,sign)
                    let facing=plan.normal(0.78+0.016*Float(j),0.915,sign)
                    tube(port-facing*0.08,port+facing*0.095,0.39,0.36,0xaeb2af,sides:8,cap:0x20282e)
                }
                tier=0
            }
        }
    }
    mutating func shipLettering(_ name:String,x:Float,z:Float,y:Float,side:Float,height h:Float){
        let letters=Array(name.utf8)
        for (i,b) in letters.enumerated(){
            let id:Int
            switch b {case 48...57:id=Int(b)-48;case 65...90:id=Int(b)-55;default:continue}
            let middle=V3(x+side*(Float(i)-Float(letters.count-1)*0.5)*h*0.827,y,z)
            let right=V3(side*0.354*h,0,0),up=V3(0,h*0.5,0)
            freightPanel(middle-right-up,middle+right-up,middle+right+up,middle-right+up,face:7,seed:id<10 ? (id==0 ? 128:256):id)
        }
    }
}
