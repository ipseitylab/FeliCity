import simd
import Foundation

extension Exterior {
    /// Exterior walkways, wing bridges, liferaft cradles, funnel and mast.
    /// The upper wheelhouse flares forward under an overhanging brow.
    mutating func deckhouse(_ plan:LinesPlan) {
        let large=plan.ocean
        let white=0xd7d9cf,base=0x7d9089,steel=0x899697,glass=0x253e48
        let x=w*(large ? -0.637:plan.roRo ? 0.312:-0.66)
        let foot=plan.roRo ? 10.6:plan.freeboard
        let breadth=d*(large ? 1.17:1.47)
        let depth:Float=large ? 14.5:6.49
        let height:Float=large ? 2.83:2.14
        let decks=large ? 8:plan.roRo ? 1:plan.type == .aggregateCarrier ? 3:4
        let top=foot+Float(decks)*height
        let cap=top+(large ? 3.46:2.42)
        let ledge:Float=large ? 1.32:0.79,wing=d*0.976
        let mid=depth*0.5
        let ybase=foot-0.21
        let shift:Float=large ? 1.68:0.59
        tier=0
        block(x,0,top,depth,breadth,top-ybase,white,top:Finish.roof)
        if large {
            block(x-3.72,0,foot+6.17,depth+8.9,breadth+8,6.78,0xe1e0d6,top:0x596e68)
            for side:Float in [-1,1] {
                block(x-10.84,side*4,top,4.89,6.23,top-ybase,white)
            }
        }
        for i in 0..<decks {
            let y=foot+Float(i)*height
            let ahead=x+mid
            let forward=y+height*0.709
            let n=max(4,Int(breadth/2.22))
            if large && i<2 {continue}
            for side:Float in [-1,1] {
                let z=side*breadth*0.5
                tier=0
                block(x,z,y+0.23,depth+2*ledge,2*ledge,0.27,white,top:0x65716f,soffit:true)
                block(x+0.18,z+ledge*side*0.57,forward,depth*0.48,0.27,0.2,0xa6afaa)
                tier=1
                for j in -1...1 {
                    let arm=Float(j)*depth*0.259
                    block(x+arm,z,forward,large ? 1.23:0.85,0.18,large ? 1.02:0.78,glass,top:0x454f4e)
                }
                block(x-mid*0.76,z,y+height*0.78,0.92,0.23,height*0.76,base)
                let start=V3(x-mid,z*0+y+0.23,z+side*ledge*0.85)
                tube(start,start+V3(min(3,depth*0.4),height,0),0.32,0.32,steel,sides:4)
                // Open railings only along exposed walkways.
                let up=V3(0,min(0.96,height*0.381),0)
                let finish=start+V3(depth+0.63,0,0)
                tube(start+up,finish+up,0.058,0.058,white,sides:4)
                tier=2
                for j in 0...6 {
                    let p=lerp(start,finish,Float(j)/6)
                    tube(p,p+up,0.045,0.045,steel,sides:4)
                }
                tier=1
            }
            for j in 0..<n where !large || (j != 2 && j != n-3) {
                let z=(Float(j)-Float(n-1)*0.5)*(breadth-0.95)/Float(n)
                block(ahead,z,forward,0.21,large ? 1.27:0.8,0.83,glass)
                tier=2
                block(ahead+0.07,z,forward+0.04,0.43,large ? 1.41:0.94,0.078,white,soffit:true)
                tier=1
            }
        }
        tier=0
        let station=x+shift
        block(station,0,top+0.31,depth+3.16,wing*2,0.58,white,top:0x526763,soffit:true)
        let deck=wing*0.77
        let baseX=station+mid*0.82,upperX=baseX+(large ? 0.61:0.27)
        let back=station-mid*0.69
        let below=top+1.04,lintel=cap-0.37
        block((baseX+back)*0.5,0,below,baseX-back,deck*2,0.87,white)
        block(back+0.22,0,lintel,0.54,deck*2,lintel-below,white)
        quad([baseX,below,-deck],[baseX,below,deck],[upperX,lintel,deck],[upperX,lintel,-deck],glass)
        for side:Float in [-1,1] {
            let z=side*deck
            quad([back,below,z],[baseX,below,z],[upperX,lintel,z],[back,lintel,z],glass)
            block(station,side*(wing-0.18),top+1.42,depth+2.8,0.45,1.17,white)
            block(baseX,side*wing*0.91,top+1.19,0.45,wing*0.218,1.09,white)
            tube([station-1.34,top,side*wing*0.94],[station-1.34,top-height*1.66,side*breadth*0.47],0.171,0.32,white)
            tier=1
            for j in 0...5 {
                let u=Float(j)/5
                tube([mixF(back,baseX,u),below,z],[mixF(back,upperX,u),lintel,z],0.083,0.081,white,sides:4)
            }
            tier=0
            block(station,side*(wing-0.28),top+1.6,0.46,0.81,0.48,side<0 ? 0x09784c:0xa7271c)
        }
        let frame=max(10,Int(deck*1.38))
        for j in 0...frame {
            let z=2*deck*Float(j)/Float(frame)-deck
            tube([baseX+0.037,below,z],[upperX,lintel,z],0.091,0.102,white,sides:5)
        }
        let roof=(upperX+back)*0.5
        block(roof,0,cap,upperX-back+1.57,2*deck+1.73,0.49,white,top:0x8c948a,soffit:true)
        block(upperX+0.68,0,cap-0.16,0.25,2*deck+1.79,0.17,0x34626c)
        let high=plan.type.mast
        post(roof,0,cap,high,large ? 0.229:0.12,white)
        let unit:Float=large ? 1:0.5
        for side:Float in [-1,1] {
            let a=V3(roof,cap+0.78,side*2.54*unit)
            let b=V3(roof,high-2*unit,side*0.43*unit)
            tube(a,b,0.148*unit,0.063,white,sides:5)
            tube(b+[0,0,0.35],a,0.043,0.059,steel,sides:4)
            let z=side*deck*0.73
            post(roof,z,cap,cap+unit*2,0.44*unit,white)
            tube([roof,cap+unit*1.81,z],[roof,cap+unit*2.36,z],unit*1,unit*1.18,white,sides:12)
            tube([roof,cap+unit*2.36,z],[roof,cap+unit*2.97,z],unit*1.18,unit*0.87,white,sides:12)
            tube([roof,cap+unit*2.97,z],[roof,cap+unit*3.22,z],unit*0.87,unit*0.26,white,sides:12,cap:white)
            post(roof+unit*2.2,side*deck*0.44,cap,cap+unit*4.84,0.085,Finish.steel,sides:5)
        }
        for j in 0..<3 {
            let y=cap+(high-cap)*Float(j+1)*0.226
            block(roof,0,y,1.12*unit,unit*(7.2-Float(j)),0.2,white,soffit:true)
            post(roof,0,y,y+0.63*unit,unit*0.5,base)
            block(roof,0,y+0.69*unit,4.9*unit,0.27,0.24,white)
        }
        tier=1
        post(roof,0,high-0.32,high+0.29,0.137,Finish.beacon)
        let fx=large ? x-21.8:plan.roRo ? -w*0.55:x-7.38
        let y=large ? foot+19:plan.roRo ? foot+3.9:foot+6.3
        let sx=large ? Float(7.4):3.7,sz=large ? Float(8.2):4.4
        tier=0
        block(fx,0,y,sx,sz,y-foot+0.68,0x263a4e,top:0x26282a)
        block(fx,0,y-1.6*unit,sx+0.11,sz+0.11,3.81*unit,0x278277)
        block(fx,0,y-5.45*unit,sx+0.12,sz+0.12,0.82*unit,0xc8d5cf)
        for j in -1...1 {
            let z=Float(j)*sz*0.29
            tube([fx,y,z],[fx-unit,y+2.98*unit,z],0.81*unit,0.86*unit,0x303434,sides:10,cap:0x16191a)
        }
        for sign:Float in [-1,1] {
            let cx=large ? x-17.7:x-1.5
            let z=(large ? d-3.15:wing-0.89)*sign
            let y=foot+unit*4.6
            tier=1
            let head=V3(cx+2.8*unit,y,z),tail=V3(cx-2.8*unit,y,z)
            tube(tail,head,1.61*unit,1.46*unit,0xe27026,sides:12)
            tube(head,head+[1.89*unit,0.17,0],1.46*unit,0.36,0xdc681e,sides:12,cap:0x9c582e)
            tube(tail,tail-[1.62*unit,0,0],1.61*unit,0.68,0xe97629,sides:12,cap:0xbd5121)
            block(cx,z,y+unit*1.78,2.57*unit,1.95*unit,0.68*unit,glass,top:0xec8637)
            for a:Float in [-1,1] {
                let start=V3(cx+a*2.7*unit,y-unit*3.86,z-sign*2.8*unit)
                let to=V3(start.x,y+2.88*unit,z)
                tube(start,to,0.24*unit,0.14*unit,white,sides:6)
                tube(to,to-V3(0,1.78*unit,0),0.056,0.051,inkColor,sides:4)
            }
        }
        tier=0
    }
    private var inkColor:Int {0x353e43}
}
