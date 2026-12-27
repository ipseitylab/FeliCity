import Foundation
import simd

extension Exterior {
    /// A low, continuous kindergarten building. The folded roof and timber
    /// bays face a protected play yard. No freestanding teaching modules.
    mutating func nursery() {
        let n=edition.choose(3,4,5),rise:Float=3.47
        let h=Float(spec.floors)*rise
        let width=w*1.736,depth=d*0.858
        let cz = -d*0.341
        let span=width/Float(n)
        let front=cz+depth*0.5
        let body=Loop([0,cz],[width*0.5,depth*0.5],1.25)
        volume(body,0.045,h,Finish.limestone,roof:Finish.roof)
        let palette=[0x508581,0xcd9144,0x9b866b,0x547b8c,0xc68960]
        slab(-w*0.231,d*0.295,0.042,w*1.387,d*1.366,Finish.pale)
        for level in 0..<spec.floors {
            let y=Float(level)*rise
            tier=1
            volume(body.scaled(1.008),y+0.57,y+rise-0.67,Finish.glass)
            let roof=Loop([0,cz+0.416],[width*0.5+0.318,depth*0.5+0.817],1.35)
            frame(roof,body.scaled(0.965),y+rise-0.27,y+rise+0.014,Finish.ceramic,top:Finish.pale,bottom:Finish.cedar)
            windowBays(0,cz-depth*0.5,width*0.458,y,rise,reverse:true,finish:Finish.limestone)
            for k in 0..<n {
                let xx=(Float(k)+0.5)*span-width/2,paint=palette[(k+level*2)%palette.count]
                let pz=front+0.63
                tier=1
                block(xx,pz,y+0.82,span-0.194,1.28,0.78,paint,top:Finish.cedar)
                block(xx,pz+0.202,y+rise-0.44,span-0.184,1.06,rise-1.274,Finish.jade)
                block(xx,pz+0.303,y+rise-0.094,span-0.142,1.51,0.354,Finish.pearl,soffit:true)
                tier=2
                for i in -2...2 {
                    let rail=xx+Float(i)*(span-0.218)/4
                    block(rail,pz+0.868,y+rise-0.13,abs(i)==2 ? 0.228:0.084,abs(i)==2 ? 0.626:0.454,rise-0.249,abs(i)==2 ? Finish.pale:Finish.cedar)
                }
                if level>0 {
                    block(xx,pz+1.147,y+1.19,span-0.173,0.062,0.072,Finish.white)
                }
            }
        }
        // Paired gables leave the roof readable at skyline distance.
        tier=0
        for k in 0..<n {
            let x=Float(k)*span-width*0.5
            let peak:Float=1.54+0.49*Float(k%2)
            let lead=V3(x,h+0.05,front+1.85)
            let up=V3(0,0.16,0)
            let tail=V3(0,0,-depth-2.11)
            let apex=lead+V3(span*0.44,peak,0)
            let end=lead+V3(span,0,0)
            tri(lead,apex,end,k%2==0 ? Finish.cedar:Finish.ceramic)
            tri(lead+tail,apex+tail,end+tail,Finish.limestone)
            for (a,b) in [(lead,apex),(apex,end)] {
                quad(a,b,b+tail,a+tail,Finish.pearl)
                quad(a+up,b+up,b+tail+up,a+tail+up,Finish.seam)
                quad(a,b,b+up,a+up,Finish.white)
            }
            tier=1
            let px=apex.x
            tube([px,h+peak*0.422,lead.z],[px,h+peak*0.422,lead.z+0.066],0.434,0.434,Finish.pale,sides:18,cap:Finish.jade)
            tier=0
        }
        // Integrated stair and arrival bay on the west, centred over
        // the service gate to keep all vehicle movements out of the yard.
        let x = -w*0.626
        let hall=Loop([x,d*0.262],[w*0.256,d*0.352],1.256)
        volume(hall,3.398,max(4.29,h+0.33),Finish.ceramic,roof:Finish.seam,bottom:Finish.pale)
        for sign:Float in [-1,1] {
            block(x+sign*(w*0.25-0.25),d*0.291,3.39,0.345,d*0.591,3.38,Finish.pale)
        }
        if h>4.9 {
            volume(hall.scaled(1.014),4.016,h-0.41,Finish.curtain)
            fins(hall.scaled(1.022),from:3.47,to:h+0.31,spacing:1.17,width:0.088,depth:0.32,material:Finish.cedar,slant:0.18)
        }
        tier=1
        let gate = -w*0.163
        let portal=front+1.457
        door(gate,portal,3.21,0.053)
        let porch=Loop([gate,portal+0.897],[w*0.202,1.92],1.12)
        volume(porch,3.021,3.593,0x547975,roof:Finish.roof,bottom:Finish.cedar)
        notice("NURSERY",at:[gate,3.32,portal+2.838],height:0.324)
        glow(gate,portal+1.94,2.83)
        slab(gate,d*0.682,0.087,4.6,d*0.635,Finish.deck)
        let tx=w*0.49,tz=d*0.556
        let yard=Loop([tx,tz],[w*0.421,d*0.346],3.286,segments:7)
        volume(yard,0.016,0.114,Finish.ceramic,roof:0xb5926c)
        volume(yard.scaled(0.884),0.114,0.142,0xb79870,roof:0x749b89)
        let r=w*0.23
        post(tx+r*0.14,tz,0.142,0.182,r,0xb8a270,sides:24,cap:0xe1c08a)
        for side:Float in [-1,1] {
            let x=tx+side*w*0.318
            let b=Loop([x,tz+0.467],[0.893,d*0.174],0.86)
            volume(b,0.127,0.46,Finish.concrete,roof:Finish.planted)
            tree(x,tz+0.46,4.08,0.452)
        }
        tier=2
        // Small play structure. The curved slide has rolled edges.
        let xx=tx+0.84
        block(xx,tz,1.47,1.61,1.54,0.143,Finish.cedar,soffit:true)
        for dx:Float in [-0.68,0.68] {for dz:Float in [-0.631,0.631] {
            post(xx+dx,tz+dz,0.18,2.71,0.062,Finish.cedar)
        }}
        let light=Loop([xx,tz],[0.98,0.927],0.163,segments:2)
        loft(light,2.641,light.scaled(0.4),3.04,0xc08a43,top:Finish.ceramic,bottom:Finish.cedar)
        for i in 0..<6 {
            let u=Float(i)/6,v=Float(i+1)/6
            let a=V3(xx-0.785-2.47*u,1.47-1.2*smooth(u),tz)
            let b=V3(xx-0.785-2.47*v,1.47-1.2*smooth(v),tz)
            beam(a,b,0.82,Finish.alloy,0.066)
            for side:Float in [-1,1] {
                let lift=V3(0,0.084,0.43*side)
                tube(a+lift,b+lift,0.086,0.086,0xbd8734,sides:5)
            }
        }
        for k in 0..<6 {
            let y=0.26+Float(k)*0.204
            block(xx,tz-1.61+Float(k)*0.183,y,0.835,0.237,0.116,Finish.cedar)
        }
        let border=yard.scaled(1.04)
        frame(border,border.scaled(0.991),0.034,0.276,Finish.white,top:Finish.pale)
        volume(border,1.163,1.215,Finish.steel)
        border.along(0.44){pt,_ in post(pt.x,pt.y,0.204,1.207,0.032,Finish.steel,sides:4)}
        datum=h+2.01;tier=0
    }
}
