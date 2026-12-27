import Foundation
import simd

/// Pad, tower and flight meshes all use the same local frame. A smaller
/// legacy lot scales the tower and vehicle without claiming nearby lots.
struct LaunchLayout {
    let heavy:Bool
    let scale:Float
    let pad:V2
    var deck:Float {heavy ? 10.4:5.6}
    init(_ half:V2,_ edition:BuildingEdition) {
        heavy=edition == .regional
        // Keep old saves on their own land. New sites have room for the
        // complete stack and tower at city scale, independently of lot width.
        scale=min(heavy ? 1.45:1.2,half.x/46,half.y/43)
        pad=half*V2(0.18,-0.23)
    }
}
struct LaunchSite:Sendable {
    let id,index:Int
    let site:LibrarySite
    let layout:LaunchLayout
}
enum LaunchDisplay {
    static let offset=ScenicBalloon.offset+ScenicBalloon.meshes.count
    // Dedicated paint codes select brushed alloy, thermal tiles and satin
    // enamel in the moving shader. Plain RGB also works in the catalogue.
    static let steel=0xb5c3ca,tile=0x232932,white=0xe8edee
    static func oriented(_ vertices:[V4],heavy:Bool)->[V4] {
        guard heavy else{return vertices}
        let angle:Float=1.47
        let c=cos(angle),s=sin(angle)
        return vertices.map{v in V4(c*v.x+s*v.z,v.y,c*v.z-s*v.x,v.w)}
    }
    static let meshes:[[V4]] = [false,true].map { heavy -> [V4] in
        var vehicle=Exterior(componentSize:[18,18])
        vehicle.launchModel(heavy)
        return oriented(vehicle.vertices,heavy:heavy)
    }
}

// One city event occupies the launch window. The environment renderer
// blends its translucent effects after solid geometry, outside shadow passes.
struct LaunchPlume:Sendable {
    let mount:V4
    let nozzle:V4
}

extension City {
    func drawLaunch(_ models:inout [[V4]],sites:[LaunchSite],matrix:simd_float4x4)->LaunchPlume? {
        var plume:LaunchPlume?
        for pad in sites {
            guard town.lots.indices.contains(pad.index) else{continue}
            let lot=town.lots[pad.index]
            guard lot.id==pad.id,lot.industry == .spaceport,lot.active else{continue}
            let event=town.market.performance
            let launching=event?.venue==lot.id && event?.kind == .orbitalLaunch && event?.launched==true
            let time=Float(town.hour-(town.market.festival ?? town.hour))+calendar.fraction
            if launching ? time>0.88:(lot.stock[.launchService] ?? 0)<1 {continue}
            let flight:Float=launching ? max(0,time-0.048):0
            let elevation=flight*flight*(207+2920*flight*flight)
            let layout=pad.layout
            let base=pad.site.world(xyz(layout.pad,layout.deck*layout.scale))
            let position=base+V3(0,elevation,0)
            let scale=layout.scale*pad.site.axis.z
            if launching,time>0.001 {
                let ground=pad.site.world(xyz(layout.pad,0))
                let size=scale*(layout.heavy ? 1:0.52)
                plume=LaunchPlume(mount:V4(ground,size),nozzle:V4(position,time))
            }
            let clip=matrix*V4(position+[0,30*scale,0],1)
            if clip.w < -95 || clip.w>4300 || abs(clip.x)>clip.w+240 || abs(clip.y)>clip.w+240 {continue}
            let i=LaunchDisplay.offset+(layout.heavy ? 1:0)
            models[i].append(V4(position,-pad.site.axis.y))
            models[i].append([pad.site.axis.x,-8192,scale,0])
        }
        return plume
    }
}

extension Exterior {
    /// Independent, closed hull bands keep the nose and the shoulder
    /// continuous under specular lighting. The heat shield faces the street.
    private mutating func skin(_ profile:[V2],_ paint:Int,shield:Bool=false) {
        let n=40
        for j in 0..<n {
            let a=Float(j)*2*Float.pi/Float(n)
            let b=Float(j+1)*2*Float.pi/Float(n)
            let left=V2(cos(a),sin(a)),right=V2(cos(b),sin(b))
            let coat=shield && (left.y+right.y)>0.39 ? LaunchDisplay.tile:paint
            for i in 1..<profile.count {
                let c=profile[i-1],d=profile[i]
                quad(xyz(left*c.y,c.x),xyz(right*c.y,c.x),xyz(right*d.y,d.x),xyz(left*d.y,d.x),coat)
            }
        }
    }
    private mutating func flap(_ outline:[V2],side:Float,depth:Float) {
        let skin=LaunchDisplay.steel,dark=LaunchDisplay.tile
        func point(_ i:Int,_ z:Float)->V3 {V3(side*outline[i].x,outline[i].y,z)}
        for i in 1..<(outline.count-1) {
            tri(point(0,depth),point(i,depth),point(i+1,depth),dark)
            tri(point(0,-depth),point(i+1,-depth),point(i,-depth),skin)
        }
        for i in outline.indices {
            let next=(i+1)%outline.count
            quad(point(i,depth),point(next,depth),point(next,-depth),point(i,-depth),0x657078)
        }
    }
    mutating func launchModel(_ heavy:Bool) {
        let steel=LaunchDisplay.steel,white=LaunchDisplay.white
        let dark=0x262d32
        let r:Float=heavy ? 3.18:1.48
        let base:Float=heavy ? 1.25:0.86
        post(0,0,base*0.83,base+0.3,r*0.97,dark,sides:36)
        for j in 0..<(heavy ? 14:8) {
            let a=Float(j)*2*Float.pi/Float(heavy ? 14:8)
            let u=cos(a)*r*0.793,v=sin(a)*r*0.793
            tube([u,0,v],[u,base,v],r*(heavy ? 0.168:0.204),r*0.098,0x383b3d,sides:9)
        }
        if heavy {
            for j in 0..<8 {
                let a=Float(j)*Float.pi/4
                let u=cos(a)*1.16,v=sin(a)*1.16
                tube([u,0,v],[u,base,v],0.43,0.236,0x34383a,sides:9)
            }
            tube([0,0,0],[0,base,0],0.45,0.25,0x38393a,sides:9)
            skin([[1.1,3.22],[2.6,3.22],[3.7,3.18],[45.8,3.18]],steel)
            post(0,0,45.8,48.39,3.13,0x20272c,sides:40)
            for j in 0..<28 {
                let a=Float(j)*Float.pi/14
                post(cos(a)*3.128,sin(a)*3.128,45.83,48.4,0.105,0x9ba5a7,sides:5)
            }
            for y:Float in [45.9,47.64,48.43] {
                post(0,0,y-0.184,y,3.24,0x999e9e,sides:40)
            }
            skin([[48.43,3.17],[66.9,3.17],[69,3.05],[72.4,2.68],[75.7,2.13],[78.51,1.47],[80.7,0.8],[81.87,0.28],[82,0.012]],steel,shield:true)
            for s:Float in [-1,1] {
                flap([[2.78,48.68],[6.72,49.23],[6.72,54.69],[3.05,61.07]],side:s,depth:0.377)
                flap([[2.79,69.8],[5.07,69.96],[5.07,71.81],[2.11,76.51]],side:s,depth:0.269)
                post(s*3.16,0,48.78,60.06,0.39,0x596266,sides:10)
                tube([s*3.05,69.91,0],[s*2.05,76.36,0],0.26,0.139,dark,sides:10)
            }
            for j in 0..<4 {
                let a=Float(j)*Float.pi*0.5+0.63
                let axis=V2(cos(a),sin(a)),right=perp(axis)
                for k in 0...7 {
                    let offset=right*(Float(k)-3.5)*0.259
                    beam(xyz(axis*3.17+offset,43.54),xyz(axis*5.28+offset,43.54),0.081,dark,0.69)
                    let p=axis*(3.24+Float(k)*0.285)
                    beam(xyz(p-right*0.91,43.54),xyz(p+right*0.91,43.54),0.085,0x3f474b,0.72)
                }
                let p=axis*3.17
                post(p.x,p.y,2.61,42.38,0.107,0xa4aaad,sides:7)
            }
            // Segmented service fairing, tank belts and access panels on
            // the reflective side. The dark face remains uninterrupted.
            for s:Float in [-1,1] {
                let x=s*2.35,z:Float = -2.184
                post(x,z,5.69,34.52,0.146,0x99a1a3,sides:7)
                post(x,z,37.28,42.26,0.158,0xb2b9bc,sides:7)
                for i in 0..<18 {
                    let y=6.02+Float(i)*1.66
                    post(x,z,y,y+0.127,0.186,0x546469,sides:6)
                }
                for y:Float in [50.31,52.03,61.61,64.03] {
                    block(s*1.43,-2.87,y,0.512,0.192,0.337,0x344347)
                }
                tube([s*2.39,54.24,-2.16],[s*2.39,64.29,-2.16],0.076,0.076,0xacb5b7,sides:6)
            }
            for y:Float in [3.4,6.4,13.4,26.71,41.59,45.39,48.65] {
                post(0,0,y-0.083,y,3.221,0x7a8689,sides:40,cap:0)
            }
            for j in 0..<38 {
                let a=Float(j)*Float.pi/19
                post(cos(a)*3.17,sin(a)*3.17,1.37,6.38,0.074,0x888e8e,sides:4)
            }
        }else{
            skin([[0.86,1.48],[25.6,1.48],[31.61,1.47]],white)
            post(0,0,31.6,36.12,1.48,0x222b31,sides:36)
            skin([[36.12,1.48],[46.47,1.48],[47.98,2.08],[53.4,2.08],[54.6,2],[55.7,1.73],[56.8,1.23],[57.82,0.546],[58.11,0.18],[58.16,0.022]],white)
            for y:Float in [1.33,30.91,36.39,46.56,48.13] {post(0,0,y-0.105,y, y>48 ? 2.1:1.51,0x969d9e,sides:32)}
            for j in 0..<4 {
                let a=Float(j)*Float.pi/2+0.53,axis=V2(cos(a),sin(a)),u=perp(axis)
                let foot=axis*1.64,tip=axis*1.53
                tri(xyz(foot+u*0.72,1.34),xyz(foot-u*0.72,1.34),xyz(tip,11.49),dark)
                tube(xyz(foot,1.35),xyz(tip,11.64),0.268,0.068,0x1b222a)
                post(tip.x,tip.y,12.8,31.5,0.048,0xa5b2b5,sides:5)
                beam(xyz(axis*1.57-u*0.43,30.01),xyz(axis*1.57+u*0.43,30.01),0.266,dark,1.46)
            }
            for j in 0...2 {
                let y=39.8+Float(j)*0.331
                tube([-0.47,y,1.486],[0.47,y+0.38,1.486],0.099,0.099,0x155a83,sides:5)
            }
        }
    }
}
