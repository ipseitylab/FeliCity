import AppKit
import MetalKit
import simd
import FelicityContracts

/// Inspect an existing drawing in place. This never opens a document window,
/// ticks the game clock, edits the input file or writes the player's autosave.
@MainActor enum RoadSurvey {
    static func run(_ d: MTLDevice,_ args:[String]) throws {
        var city=try WorldFile.read(URL(fileURLWithPath:args[2]))
        let plan=city.plan
        let net=try Network(plan,land:city.land)
        func metric(_ x:Float)->String {String(format:"%.3f",x)}
        func pos(_ p:V3)->String {"(\(metric(p.x)),\(metric(p.z))) @ \(metric(p.y))"}
        print("\(plan.roads.count) roads, \(net.junctions.count) junctions | \(city.rig.camera)")
        let roads=Dictionary(uniqueKeysWithValues:plan.roads.map{($0.id,$0)})
        let detail=Set(args.dropFirst(4).compactMap(Int.init))
        for r in plan.roads where r.section.custom || detail.contains(r.id) {
            let p=net.fitted(r),s=Survey(p),layout=r.section.layout.map{"\($0.strip.kind.rawValue) \($0.strip.width) (\($0.strip.direction))"}
            print("#\(r.id) • \(r.section.kind) \(metric(2*r.section.half))m • \(p.count) samples • \(metric(s.meters)) m R≥\(metric(s.radius)) • \(pos(r.path[0])) ⇢ \(pos(r.path.last!)) • \(layout)")
            if detail.contains(r.id) {
                for i in p.indices {print("  \(i) \(pos(r.path[i])) → \(pos(p[i]))")}
            }
        }
        for (i,n) in net.junctions.enumerated() where n.arms.contains(where:{$0.style.custom || detail.contains($0.road)}) {
            let a=n.arms.map{"#\($0.road) \($0.along>0 ? "+":"-") \(metric($0.pos))" + ($0.mouth.map{" → \($0.index)"} ?? "")}
            print("J\(i) \(pos(n.center)) \(a.joined(separator:" / ")) \(n.links.count) connectors")
            if n.paved {
                for k in n.arms.indices {
                    let a=n.arms[k],b=n.arms[(k+1)%n.arms.count]
                    let u=a.mouth!,v=b.mouth!
                    let p=u.center+perp(u.tangent)*(a.style.half-a.style.sidewalk(a.along))
                    let q=v.center-perp(v.tangent)*(b.style.half-b.style.sidewalk(-b.along))
                    let det=cross2(u.tangent,v.tangent)
                    let x=cross2(p-q,v.tangent)/det,z=cross2(p-q,u.tangent)/det
                    print("   #\(a.road) × #\(b.road) curbs \(p) \(q), reach \(metric(u.reach)), ray \(metric(x)) / \(metric(z)), angle \(metric(atan2(det,dot(u.tangent,v.tangent))*180/Float.pi))")
                }
            }
            if n.arms.count==2 {
                var edge=[V3](),physical=[V3]()
                for arm in n.arms {
                    guard let r=roads[arm.road] else{continue}
                    let p=net.fitted(r),k=arm.along==1 ? 0:p.count-1
                    let direction=unit(p[k+arm.along].plane-p[k].plane)
                    let frame=net.normals(r,p.map(\.plane))[k]*Float(arm.along)
                    let half=(n.arms[0].style.half+n.arms[1].style.half)*0.5
                    physical.append(p[k]+xyz(frame*half,0));physical.append(p[k]-xyz(frame*half,0))
                    edge.append(p[k]+xyz(perp(direction)*arm.style.half,0))
                    edge.append(p[k]-xyz(perp(direction)*arm.style.half,0))
                }
                if edge.count==4 {
                    let angle=acos(clamp(-dot(n.arms[0].outward,n.arms[1].outward),-1,1))
                    print("  deflection \(metric(angle*180/Float.pi))° • setback \(metric(n.filletDistance)) • secant \(metric(max(distance(edge[0],edge[3]),distance(edge[1],edge[2]))))m • fitted edge mismatch \(metric(max(distance(physical[0],physical[3]),distance(physical[1],physical[2]))))m")
                }
            }
        }
        fflush(stdout)
        guard args.count>=4,args[3] != "-" else{return}
        let url=URL(fileURLWithPath:args[3],isDirectory:true)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        let g=try Geometry(city,net:net)
        let renderer=try Renderer(d)
        let view=MTKView(frame:NSRect(x:0,y:0,width:1040,height:700),device:d)
        view.framebufferOnly=false;view.isPaused=true;view.autoResizeDrawable=false
        view.releaseDrawables();view.drawableSize=CGSize(width:2304,height:1550)
        city.town.environment.solarClock=false
        var scenes=[("survey",city.rig.camera)]
        if let poses=ProcessInfo.processInfo.environment["FEL_POSES"] {
            for pose in poses.split(separator:";") {
                let floats=pose.split(separator:",").compactMap{Float($0)}
                guard floats.count==5 else{throw Violation("invalidRoute")}
                let p=V2(floats[0],floats[1])
                scenes.append(("view-\(scenes.count)", Camera(focus:xyz(p,g.floor.height(p)),yaw:floats[2],pitch:floats[3],range:floats[4])))
            }
        }
        for (name,camera) in scenes {
            city.rig.camera=camera
            for i in 0..<3 {
                let target=i==2 ? url.appendingPathComponent(name+".png"):nil
                guard try renderer.draw(view,city:city,geometry:g,revision:1,waterRevision:1,mode:.native,low:false,contours:false,sunAngle:0.91,capture:target) else{throw Violation("gpu")}
            }
            print("\(name) • \(renderer.visible) commands • \(renderer.used>>20) MiB")
        }
        guard renderer.lastError==nil,renderer.frame==scenes.count*3 else{throw Violation("gpu")}
    }
}
