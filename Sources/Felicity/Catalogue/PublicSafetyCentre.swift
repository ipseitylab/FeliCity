import Foundation
import simd

extension Exterior {
    /// Public lobby facing the street, isolated drone garage on the east
    /// apron. The charging docks stay clear of any future roof platform.
    mutating func publicSafetyCentre() {
        let headquarters=type == .policeHQ
        let anchor=V2(0,-d*0.205)
        let lobby:Float=headquarters ? 4.88:4.17
        let roof=lobby+3.65*Float(max(1,spec.floors-1))
        let ground=Loop(anchor,[w*0.903,d*0.639],w*0.164,segments:6)
        let edge=ground.scaled(1.027)
        volume(ground,0.02,lobby-0.43,Finish.curtain,roof:Finish.seam)
        volume(edge,lobby-0.43,lobby,accent,roof:Finish.planted,bottom:Finish.timber)
        fins(ground,from:0.11,to:lobby-0.5,spacing:2.06,width:0.102,depth:0.181,material:Finish.steel)
        let front=anchor.y+d*0.639
        let gate = -w*0.16
        slab(gate,(front+d)*0.5,0.105,5.21,d-front,Finish.pale)
        door(gate,front,3.85)
        awning(gate,front,3.43,5.79,min(d-front-0.71,3.68),Finish.seam)
        let bays=edition == .regional ? 2:1
        let left = -w*0.68
        for i in 0..<bays {
            let x=left+3.2*Float(i)
            block(x,front+0.093,3.21,3.15,0.28,3.1,Finish.graphite)
            block(x,front+0.257,3.02,2.89,0.045,2.92,Finish.shutter)
            slab(x,(front+d)*0.5,0.071,3.22,d-front,Finish.asphalt)
            block(x,front+0.331,3.14,1.36,0.061,0.063,Finish.beacon)
            for side:Float in [-1,1] {
                slab(x+side*1.49,(front+d)*0.5,0.087,0.06,d-front-0.35,Finish.stripe)
            }
        }
        let wall=0x254360
        let trim=headquarters ? Finish.pale:Finish.ceramic
        let core=Loop([-w*0.057,anchor.y],[w*0.813,d*0.55],edition == .local ? 3.23:1.65)
        switch edition {
        case .local:
            volume(core,lobby,roof-0.23,Finish.jade)
            volume(core.scaled(1.028),roof-0.25,roof,trim,roof:Finish.roof)
            fins(core,from:lobby,to:roof-0.23,spacing:1.32,width:0.14,depth:0.34,material:Finish.alloy)
            let arc=core.scaled(1.042)
            frame(arc,core,lobby,lobby+0.74,trim,top:Finish.seam)
        case .district:
            let plan=Loop([-w*0.175,anchor.y],[w*0.659,d*0.546],1.94,rotation:-0.081)
            volume(plan,lobby,roof,Finish.glass,roof:Finish.roof)
            fins(plan,from:lobby,to:roof,spacing:1.496,width:0.14,depth:0.39,material:Finish.alloy)
            for i in 1..<max(2,spec.floors) {
                let level=lobby+Float(i)*3.65
                frame(plan.scaled(1.04),plan,level-0.58,level,trim,top:Finish.roof,bottom:Finish.timber)
            }
            let tower=Loop([w*0.609,anchor.y-0.49],[w*0.18,d*0.47],1.08)
            volume(tower,lobby,roof+0.51,wall,roof:Finish.seam)
            fins(tower,from:lobby+0.08,to:roof+0.41,spacing:0.72,width:0.156,depth:0.35,material:accent)
        case .regional:
            let south=Loop([-w*0.355,anchor.y],[w*0.483,d*0.559],w*0.22,rotation:0.085)
            let wing=Loop([w*0.521,anchor.y],[w*0.27,d*0.59],1.987,rotation:-0.154)
            let annexRoof=max(lobby+3.65,roof-3.65)
            volume(south,lobby,roof,Finish.glass,roof:Finish.roof)
            fins(south,from:lobby,to:roof,spacing:1.51,width:0.21,depth:0.51,material:trim)
            for i in 1..<max(2,spec.floors) {
                let y=lobby+Float(i)*3.65
                frame(south.scaled(1.06),south,y-0.67,y,trim,top:Finish.pale,bottom:Finish.timber)
            }
            volume(wing,lobby,annexRoof,Finish.curtain,roof:Finish.planted)
            fins(wing,from:lobby,to:annexRoof,spacing:0.889,width:0.153,depth:0.57,material:wall)
            frame(wing.scaled(1.116),wing,annexRoof-0.42,annexRoof,wall,top:Finish.pale)
            let link=Loop([w*0.212,anchor.y],[w*0.139,d*0.184],0.58)
            volume(link,annexRoof-3.26,annexRoof-0.17,Finish.jade,roof:Finish.seam,bottom:Finish.timber)
            for i in 0...1 {chiller(w*0.53,anchor.y-2.7+Float(i)*2.68,annexRoof,3.21)}
            panels([w*0.55,anchor.y+4.1],annexRoof,3)
        }
        let badgeX=w*0.214
        block(badgeX,front+0.16,lobby+0.24,1.86,0.65,lobby+0.26,wall)
        publicShield([badgeX,lobby-1.05,front+0.51],0.69)
        for i in 0...2 {
            block(badgeX,front+0.5,lobby-2.19-Float(i)*0.19,1.14,0.069,0.059,Finish.pale)
        }
        chargerCanopy(edition.choose(1,2,3))
        datum=roof
        if headquarters || spec.sockets[4] == .helipad {
            let dx:Float=edition == .regional ? -w*0.332:-w*0.071
            let y=max(height,roof)+1.47
            let cz = anchor.y
            let radius=min(8.15,w*0.898)
            post(dx,cz,roof-0.3,y-0.41,2.13,Finish.louvers,sides:20)
            for i in 0..<12 {
                let angle=Float(i)*Float.pi/6
                let radial=V3(cos(angle),0,sin(angle))
                tube(V3(dx,roof,cz)+radial*1.94,V3(dx,y-0.51,cz)+radial*(radius*0.86),0.145,0.112,Finish.steel)
            }
            pad(LandingCircle(p:[dx,y,cz],radius:radius))
        }else if spec.sockets[4] == nil {
            chiller(-w*0.31,anchor.y,roof)
            chiller(-w*0.31,anchor.y-2.14,roof,2.05)
            panels([1.37,anchor.y+1.18],roof,2)
        }
    }

    private mutating func publicShield(_ p:V3,_ scale:Float) {
        let edge:[V2]=[[0,1],[0.91,0.6],[0.76,-0.48],[0,-1.19],[-0.76,-0.48],[-0.91,0.6]]
        for i in edge.indices {
            let a=edge[i]*scale,b=edge[(i+1)%edge.count]*scale
            tri(p,p+V3(a,0),p+V3(b,0),Finish.pale)
            let q=p+V3(0,0,0.017)
            tri(q,q+V3(a*0.83,0),q+V3(b*0.83,0),accent)
        }
        for i:Float in [-1,1] {
            let q=p+V3(0,0,0.032)
            quad(q+V3(0,-0.21,0),q+V3(0,0.17,0),q+V3(i*0.37,0.33,0),q+V3(i*0.29,0,0),Finish.brass)
        }
    }

    private mutating func chargerCanopy(_ count:Int) {
        let x=w*0.603,z=d*0.756,h:Float=3.43
        let span=Float(count)*2.56+0.44
        let old=tier
        block(x,z,h,span,3.19,0.29,accent,top:Finish.roof,soffit:true)
        for side:Float in [-1,1] {
            let dx=x+side*(span*0.5-0.23)
            for sz:Float in [-1,1] {block(dx,z+sz*1.24,h-0.22,0.17,0.21,h-0.22,Finish.alloy)}
        }
        block(x,z+1.32,h-0.28,span-0.8,0.12,0.082,Finish.beacon)
        glow(x,z,h-0.44)
        tier=1
        for i in 0..<count {
            let cx=x+(Float(i)-Float(count-1)/2)*2.56
            let y=h+0.218
            stands.append(.init(p:[cx,y,z],radius:1.04))
            post(cx,z,h,y,1.057,Finish.alloy,sides:8,cap:Finish.graphite)
            ring(cx,z,y+0.018,0.807,0.08,0x8dd7d9,sides:20)
            block(cx,z-1.24,y+0.24,1.72,0.24,0.45,Finish.pale)
            for sign:Float in [-1,1] {
                slab(cx+sign*0.236,z,y+0.024,0.097,0.76,Finish.brass)
                block(cx+sign*0.932,z+1.064,y,0.122,0.14,0.16,Finish.beacon)
            }
        }
        tier=old
    }
}
