import Foundation
import Metal
import simd
import FelicityContracts

/// Shared meshes for roadside poles, optical heads, overhead masts
/// and reversible panels. State and lens glyphs are per-instance data.
final class TrafficHardware {
    private struct Scratch {
        var groups=Array(repeating:[V4](),count:RapidStation.lift+3)
        var boards=[Float]()
        var heads=[DirectionLight]()
        var mounts=[Float]()
        var taken=[Float]()
        var order=[Int]()
        var speeds=[(offset:Float,limit:Int)]()
    }
    private var scratch=Scratch()
    let vertices:MTLBuffer
    let sections:[Range<Int>]
    let pipeline:MTLRenderPipelineState
    static let maxCount=8192
    init(_ device:MTLDevice,library:MetalProgram)throws {
        var geometry=[V4]()
        func tri(_ a:V3,_ b:V3,_ c:V3,_ rgb:Int){
            geometry.append(V4(a,Float(rgb)));geometry.append(V4(b,Float(rgb)));geometry.append(V4(c,Float(rgb)))
        }
        func quad(_ a:V3,_ b:V3,_ c:V3,_ d:V3,_ rgb:Int){
            tri(a,b,c,rgb);tri(a,c,d,rgb)
        }
        func tube(_ start:V3,_ end:V3,_ radius:Float,_ rgb:Int){
            let axis=normalize(end-start)
            let side=normalize(cross(axis,V3(0,0,1))),up=cross(axis,side)
            func point(_ i:Int)->V3 {
                let t=Float(i)*Float.pi/4
                return (cos(t)*side+sin(t)*up)*radius
            }
            for i in 0..<8 {quad(start+point(i),end+point(i),end+point(i+1),start+point(i+1),rgb)}
        }
        let pole=0x596269
        tube(V3(0,0,0),V3(0,0.61,0),0.149,pole)
        tube(V3(0,0.61,0),V3(0,4.12,0),0.094,pole)
        tube(V3(0,3.97,0),V3(0.41,3.97,0),0.058,pole)
        tube(V3(0,2.95,0),V3(0.41,2.95,0),0.058,pole)
        let poleEnd=geometry.count
        // Rounded die-cast shell, edge seal and the removable back plate.
        // Keep the centre open behind all lenses. No internal electronics.
        func rim(_ x:Float,_ y:Float,_ r:Float,_ z:Float)->[V3] {
            (0..<16).map {i in
                let t=Float(i/4)*Float.pi/2+Float(i%4)*Float.pi/6
                let u:Float=i/4==0 || i/4==3 ? 1:-1,v:Float=i/4<2 ? 1:-1
                return V3(0.57+u*(x-r)+cos(t)*r,3.454+v*(y-r)+sin(t)*r,z)
            }
        }
        let rings=[rim(0.226,0.627,0.065,-0.151),rim(0.261,0.66,0.078,-0.102),
                   rim(0.269,0.67,0.082,0.083),rim(0.276,0.677,0.085,0.097),
                   rim(0.274,0.675,0.083,0.114),rim(0.251,0.651,0.072,0.125)]
        for i in 0..<16 {
            let next=(i+1)%16
            tri(V3(0.57,3.454,-0.151),rings[0][i],rings[0][next],0x232c32)
            tri(V3(0.57,3.454,0.125),rings[5][i],rings[5][next],0x151a20)
            for k in 0..<5 {
                quad(rings[k][i],rings[k+1][i],rings[k+1][next],rings[k][next],
                     [0x313b43,0x27313a,0x151c23,0x606770,0x323b44][k])
            }
        }
        for z:Float in [-0.152,0.126] {
            let side:Float=z<0 ? -1:1
            for x:Float in [0.361,0.779] {
                for y:Float in [2.889,3.251,3.652,4.019] {
                    let origin=V3(x,y,z)
                    let dx=V3(0.013,0,0),dy=V3(0,0.013,0)
                    quad(origin-dx-dy,origin+dx-dy,origin+dx+dy,origin-dx+dy,side>0 ? 0x767c81:0x4a5357)
                }
            }
        }
        for y:Float in [3.252,3.65] {
            let p=V3(0.57,y,-0.154),x=V3(0.172,0,0),t=V3(0,0.012,0)
            quad(p-x,p+x,p+x+t,p-x+t,0x11171b)
        }
        for bulb in 0...2 {
            let middle=V3(0.57,3.85-Float(bulb)*0.395,0.145)
            func edge(_ i:Int,_ r:Float,_ z:Float)->V3 {
                let theta=Float(i)*Float.pi/10
                return middle+V3(cos(theta)*r,sin(theta)*r,z)
            }
            for i in 0..<20 {
                let a=edge(i,0.162,0),b=edge(i+1,0.162,0)
                tri(middle,a,b,-1-bulb)
                let c=edge(i,0.181,0.006),d=edge(i+1,0.181,0.006)
                quad(a,b,d,c,0x3e4a50)
                quad(c,d,edge(i+1,0.187,-0.02),edge(i,0.187,-0.02),0x161e21)
                if i<11 || i==19 {
                    let r=i>17 ? i-20:i
                    let z:Float=0.20-0.0028*Float((r-5)*(r-5))
                    let t:Float=0.20-0.0028*Float((r-4)*(r-4))
                    quad(c,d,edge(i+1,0.183,t),edge(i,0.183,z),0x11191d)
                }
            }
        }
        let headEnd=geometry.count
        tube([0,0,0],[0,0.67,0],0.173,0x51595f)
        tube([0,0.65,0],[0,6.77,0],0.109,pole)
        tube([0,6.53,0],[1,6.53,0],0.099,pole)
        tube([0,6.264,0],[1,6.264,0],0.051,0x616972)
        tube([0,5.54,0],[0.41,6.51,0],0.066,pole)
        let mastEnd=geometry.count
        let dx=V3(0.69,0,0),dy=V3(0,0.589,0),dz=V3(0,0,0.128)
        let q=V3(0,5.82,0)
        let corners=[q-dx-dy,q+dx-dy,q+dx+dy,q-dx+dy]
        for i in 0..<4 {
            let a=corners[i],b=corners[(i+1)%4]
            quad(a-dz,b-dz,b+dz,a+dz,0x34454a)
        }
        for side:Float in [-1,1] {
            let z=dz*side
            quad(q-dx-dy+z,q+dx-dy+z,q+dx+dy+z,q-dx+dy+z,0x22282e)
        }
        let base=q+V3(0,0,0.134)
        let x=V3(0.548,0,0),y=V3(0,0.47,0)
        quad(base-x-y,base+x-y,base+x+y,base-x+y,-4)
        let reversibleEnd=geometry.count
        tube([0,0,0],[0,0.46,0],0.094,0x737877)
        tube([0,0.46,0],[0,3.12,0],0.056,0x999e9c)
        for y:Float in [2.38,2.81] {tube([0,y,0],[0,y+0.059,0],0.086,0x586266)}
        let postEnd=geometry.count
        var ranges=[0..<poleEnd,poleEnd..<headEnd,headEnd..<mastEnd,mastEnd..<reversibleEnd,reversibleEnd..<postEnd]
        // Static indexed sections with per-frame speed, allocation and facing.
        // 5 limit, 6 yield, 7 priority, 8 stop, 9 U-turn, 10 staging.
        for (kind,edges) in [32,3,4,8,4,4].enumerated() {
            let first=geometry.count
            let start:Float=kind==1 ? -.pi/2:kind==3 ? .pi/8:kind>=4 ? .pi/4:0
            let radius:Float=kind==1 ? 0.74:kind==2 ? 0.69:kind>=4 ? 0.84:0.6
            func point(_ i:Int,_ z:Float)->V3{
                let t=Float(i)*2*Float.pi/Float(edges)+start
                if kind==5 {return [cos(t)*1.38,sin(t)*0.746,z]}
                return [cos(t)*radius,sin(t)*radius,z]
            }
            for i in 0..<edges {
                let a=point(i,0.113),b=point(i+1,0.113),c=point(i+1,0.068),d=point(i,0.068)
                quad(a,b,c,d,0x687475)
                tri([0,0,0.068],c,d,0x69747b)
                tri([0,0,0.113],a,b,-5-kind)
            }
            if kind==0 || kind==4 {
                for h:Float in [-0.25,0.25] {
                    tube([-0.41,h,0.033],[0.41,h,0.033],0.035,0xa4abad)
                    for x:Float in [-0.312,0.312] {tube([x,h,0.041],[x,h,-0.012],0.034,0x464e51)}
                }
                tube([0,-0.31,0.005],[0,0.568,0.005],0.041,0x536269)
            }
            ranges.append(first..<geometry.count)
        }
        for shape in StopFurniture.geometry() {
            let begin=geometry.count
            geometry.append(contentsOf:shape);ranges.append(begin..<geometry.count)
        }
        for shape in SignalKit.shapes()+RapidStation.shapes(){
            let begin=geometry.count
            geometry.append(contentsOf:shape);ranges.append(begin..<geometry.count)
        }
        // A single grade-aligned decal is instanced per usable waiting box.
        // Draw the strip only while the same direction can take staged traffic.
        let decal=geometry.count
        quad([-1,0,0],[1,0,0],[1,0,1],[-1,0,1],-36)
        ranges.append(decal..<geometry.count)
        let truss=geometry.count
        tube([0,0,0],[0,0.46,0],0.174,0x656e75)
        tube([0,0.37,0],[0,6.374,0],0.125,0x778189)
        tube([0,6.338,0],[1,6.338,0],0.092,pole)
        tube([0,6.045,0],[1,6.045,0],0.069,pole)
        tube([0,5.27,0],[0.321,6.088,0],0.058,0x758087)
        for height:Float in [0.51,5.27,6.078] {tube([0,height,0],[0,height+0.056,0],0.149,0xa3acaf)}
        ranges.append(truss..<geometry.count)
        guard let data=verticesBuffer(device,geometry) else{throw Violation("gpu")}
        vertices=data;sections=ranges
        pipeline=try library.render("signalVertex",fragment:"streetLight",output:.lit)
    }
    static func makeItems(_ plan:RoadsidePlan,city:City,f:FrameData,chinese:Bool=true)->[[V4]]{
        var scratch=Scratch()
        _=fillItems(plan,city:city,f:f,chinese:chinese,into:&scratch)
        return scratch.groups
    }
    private static func fillItems(_ plan:RoadsidePlan,city:City,f:FrameData,chinese:Bool,into scratch:inout Scratch)->Int {
        for i in scratch.groups.indices {scratch.groups[i].removeAll(keepingCapacity:true)}
        var count=0
        let rules=city.town.rules
        let hasRules = !rules.isEmpty
        @inline(__always) func item(_ type:Int,_ p:V3,_ v:V2,_ a:SignalAspect = .off,_ b:Float=0,span:Float=0,width:Float=1) {
            guard count<maxCount else{return}
            scratch.groups[type].append(V4(p,v.x));scratch.groups[type].append(V4(v.y,(b == -33 || b == -36 || b == -37) ? width:Float(a.rawValue),b,span));count+=1
        }
        @inline(__always) func visible(_ p:V3)->Bool {
            let q=f.vp*V4(p,1)
            return q.w > -16 && q.w<550 && abs(q.x)<q.w+67 && abs(q.y)<q.w+67
        }
        for mast in plan.gantries where visible(mast.origin) {
            let n=mast.normal,dir = -perp(n)
            let rule=hasRules ? rules[mast.road]:nil
            item(2,mast.origin-xyz(n*mast.span,0),dir,span:mast.span+0.03)
            item(2,mast.origin+xyz(n*mast.span,0),-dir,span:mast.span+0.03)
            for slot in mast.slots {
                let flow=slot.flow(rule)
                let p=mast.origin+xyz(n*slot.offset,0)
                item(3,p,dir,LaneGantry.indication(flow:flow,observer:1),5)
                item(3,p,-dir,LaneGantry.indication(flow:flow,observer:-1),5)
                if flow != 0 {
                    let facing = -Float(flow)*dir
                    let gap:Float=slot.offset>=0 ? 1.39:-1.39
                    let limit=slot.limit(flow,rule)
                    item(5,p+xyz(n*gap+facing*0.044,5.71),facing,.off,Float(limit))
                }
            }
        }
        let time=city.traffic.simulationTime
        @inline(__always) func rank(_ turn:Maneuver?)->Int {
            switch turn {case .through:0;case .leftTurn:1;case .rightTurn:2;default:3}
        }
        for node in plan.junctions where node.paved {
            let clip=f.vp*V4(node.center,1)
            let margin=max(68,node.filletDistance*2.4)
            guard clip.w > -margin && clip.w<1375 && abs(clip.x)<clip.w+margin && abs(clip.y)<clip.w+margin else{continue}
            let far=clip.w>310
            let program=node.program(rules)
            if program==nil && clip.w>=550 {continue}
            let sensed:DetectorClock?=program != nil ? city.traffic.detector(node):nil
            let shown:Indications?=program.map{Indications($0,at:time,clock:sensed)}
            for a in node.arms {
                guard let mouth=a.mouth,count<maxCount else{continue}
                let dir=mouth.tangent,n=perp(dir)
                let span=a.style.half-a.style.sidewalk(-a.along)
                let p=xyz(mouth.stop-n*(span+0.46)+dir*0.87,node.center.y)
                guard let controller=program,let shown else{
                    let priority=node.entry(a.id).priority
                    if priority != .regular {
                        item(4,p,dir)
                        item(priority == .giveWay ? 6:priority == .priority ? 7:8,p+[0,2.6,0],dir)
                    }
                    continue
                }
                if !far && node.hasCrossing(a) {
                    let axis=mouth.stop-dir*2.1
                    let side=shown.aspect(a.id,.through,pedestrian:true)
                    let left=a.style.half-a.style.sidewalk(a.along)
                    item(16,xyz(axis-n*(span+0.61),node.center.y),n,side)
                    item(16,xyz(axis+n*(left+0.61),node.center.y),-n,side)
                }
                let layout=a.lampLayout ?? LampLayout(node,a,rules:rules)
                let mask=layout.movements
                if mask.isEmpty {continue}
                let requested=node.entry(a.id).heads ?? .adaptiveHeads
                controller.lamps(a.id,mask:mask,style:requested,shown:shown,into:&scratch.heads)
                controller.laneLamps(node,a,rules:rules,shown:shown,into:&scratch.heads)
                if scratch.heads.isEmpty {continue}
                var reach:Float=0
                scratch.boards.removeAll(keepingCapacity:true)
                let armRule=hasRules ? rules[a.road]:nil
                let pos=shown.position
                for lane in 0..<a.style.count where a.style.flow(lane,rule:armRule) == -a.along {
                    let key=a.id.end(lane)
                    guard let bay=node.activeBay(key,rules:rules,controller:controller) else{continue}
                    let stage=bay.policy
                    let decal=bay.origin+xyz(bay.axis*bay.begin,0.105)
                    item(RapidStation.lift+1,decal,bay.axis,.off,stage.turn == .leftTurn ? -36:-37,
                         span:bay.finish-bay.begin,width:bay.halfWidth)
                    let allowed=controller.offersStage(a.id,turn:stage.turn,position:pos)
                    let go=shown.aspect(a.id,stage.turn,lane:lane) == .green
                    let distance=span+0.46+a.style.offset(lane)*Float(a.along)
                    reach=max(reach,distance+1.04);scratch.boards.append(distance)
                    let board=p+xyz(n*distance+dir*0.067,5.75)
                    item(10,board,dir,allowed ? .amber:go ? .off:.red,chinese ? 0:1)
                }
                let wide=span>=5.75 || a.style.kind == .avenue || a.style.count>=3
                guard wide || scratch.heads.count>1 || scratch.heads[0].movement != nil || reach>0 else{
                    item(0,p,dir);item(far ? 15:1,p,dir,scratch.heads[0].aspect);continue
                }
                scratch.mounts.removeAll(keepingCapacity:true)
                if scratch.heads.count==1,scratch.heads[0].movement==nil,scratch.boards.isEmpty {
                    scratch.mounts.append(node.lightOffset(a,span:span,control:armRule) ?? span*0.51)
                }else{
                    for h in scratch.heads {
                        let x=h.lane.map{a.style.offset($0)*Float(a.along)} ?? layout.x(h.movement ?? .through)
                        scratch.mounts.append(span+0.46+x)
                    }
                    scratch.order.removeAll(keepingCapacity:true)
                    for idx in 0..<scratch.heads.count {scratch.order.append(idx)}
                    for k in 1..<scratch.order.count {
                        let key=scratch.order[k],rk=rank(scratch.heads[key].movement)
                        var m=k
                        while m>0 && rk<rank(scratch.heads[scratch.order[m-1]].movement) {
                            scratch.order[m]=scratch.order[m-1];m-=1
                        }
                        scratch.order[m]=key
                    }
                    scratch.taken.removeAll(keepingCapacity:true)
                    for i in scratch.order {
                        let right=scratch.heads[i].movement == .rightTurn
                        let position=LampLayout.freeMount(scratch.mounts[i],right:right,boards:scratch.boards,taken:scratch.taken)
                        scratch.mounts[i]=position;scratch.taken.append(position)
                    }
                }
                var maxMount=span
                if let first=scratch.mounts.first {
                    maxMount=first
                    for m in scratch.mounts.dropFirst() where m>maxMount {maxMount=m}
                }
                item(far ? 14:2,p,dir,span:max(reach,maxMount+0.47))
                for j in scratch.heads.indices {
                    let h=scratch.heads[j]
                    let q=p+xyz(n*(scratch.mounts[j]-0.57)+dir*0.155,2.41)
                    item(far ? 15:1,q,dir,h.aspect,h.code)
                    if clip.w<165,let turn=h.movement,scratch.heads.count>1 || turn == .rightTurn,
                       let seconds=controller.remaining(a.id,turn,at:time,lane:h.lane),seconds<=99 {
                        item(17,q-[0,2.41,0],dir,h.aspect,Float(seconds))
                    }
                }
            }
        }
        for stop in plan.stops where visible(stop.origin) {
            let facing=perp(stop.front)*(stop.rapid?.left==true ? 1:-1)
            let forward=perp(facing)
            let slope=stop.grade*(stop.rapid?.left==true ? -1:1)
            var p=stop.origin
            if let station=stop.rapid {
                item(RapidStation.canopy,p,facing,.off,-33,span:slope,width:station.moduleScale)
                let access=p-xyz(forward*station.exitAt,slope*station.exitAt)
                if station.raised,let width=station.landing {
                    let height:Float=station.overpass ? 6.21:0.132
                    let q=access-xyz(facing*width,-height)
                    let drop=q.y-city.land.h(q.plane)+0.04
                    if drop>1.4 {
                        let start:Float=station.overpass ? min(station.width/2,1.68):2.14
                        if station.overpass {
                            item(RapidStation.lift,access-xyz(facing*start,0),facing)
                        }
                        let span=max(0,width-start)
                        item(RapidStation.link,access-xyz(facing*(start+span/2),-height),forward,.off,-32,span:span)
                        item(RapidStation.stairs,q,facing,.off,-31,span:clamp(drop/10.5,0.15,6))
                    }
                }
                p+=xyz(forward*9.26-facing*0.733,0.163+slope*9.26)
            }
            item(11,p,facing,.off,stop.rapid==nil ? 0:1)
            let services=stop.services
            for (k,line) in services.prefix(12).enumerated() {
                let column=Float(k/4),row=Float(k%4)
                if k>0 && k%4==0 {item(11,p+xyz(forward*column*1.056,0),facing,.off,stop.rapid==nil ? 0:1)}
                let board=p+xyz(forward*column*1.056,2.696-row*0.356)+xyz(facing*0.075,0)
                item(12,board,facing,.off,Float(line.line%1000),span:-Float(max(1,line.paint)))
                item(12,board-xyz(facing*0.215,0),-facing,.off,Float(line.line%1000),span:-Float(max(1,line.paint)))
            }
            if stop.canopy && stop.rapid==nil {item(13,p-xyz(stop.front*3.52,stop.grade*3.52),facing,.off,-33,span:stop.grade,width:stop.coverScale)}
        }
        for site in plan.borrowPosts where visible(site.mast) && plan.junctions.indices.contains(site.junction) {
            let node=plan.junctions[site.junction]
            let lane=plan.borrowControls[BorrowKey(road:site.road,cut:site.cut)]
            let lamp=lane?.light(city.traffic,node:node,town:city.town,time:time) ?? .red
            // Median-side pre-signal. The main left arrow remains the only
            // indication which can release the vehicle into the junction.
            item(0,site.mast,-site.forward)
            item(1,site.mast,-site.forward,lamp,1)
        }
        for guide in plan.guides where visible(guide.pole) && plan.junctions.indices.contains(guide.junction) {
            let dir=guide.direction,n=perp(dir)
            item(RapidStation.lift+2,guide.pole,dir,span:guide.length)
            for face in guide.faces {
                let arrows=guide.arrows(face,node:plan.junctions[guide.junction],rules:rules)
                let d=guide.pole+xyz(n*face.offset,0)
                if arrows.isEmpty {item(3,d,dir,.red,5);continue}
                let code:Float=face.role == .brtLane ? 33:face.role == .bus ? 32:16+Float(arrows.rawValue)
                item(9,d+[0,5.715,0],dir,.off,code)
            }
        }
        for sign in plan.turnSigns where visible(sign.position) && sign.visible(rules[sign.road]) {
            item(4,sign.position,sign.facing)
            item(9,sign.position+[0,2.63,0],sign.facing)
        }
        for mount in plan.limits where visible(mount.origin) {
            let control=hasRules ? rules[mount.road]:nil
            scratch.speeds.removeAll(keepingCapacity:true)
            for lane in mount.lanes {
                let flow=lane.reversible ? (control?.directed?[lane.index] ?? lane.base):lane.base
                if flow != mount.sign && flow != 0 {continue}
                if flow==0 || lane.closed {scratch.speeds.append((lane.offset,0));continue}
                scratch.speeds.append((lane.offset,PostedLimit.value(lane.posted,category:mount.category,control:control,template:mount.template)))
            }
            guard let first=scratch.speeds.first else{continue}
            let v = -mount.heading,n=mount.outward
            var uniform=first.limit != 0
            if uniform {
                for slot in scratch.speeds where slot.limit != first.limit {uniform=false;break}
            }
            if uniform {
                item(4,mount.pole,v)
                item(5,mount.pole+[0,2.65,0],v,.off,Float(first.limit))
            }else{
                item(2,mount.pole,v,span:mount.supportLength)
                for slot in scratch.speeds {
                    let pos=mount.origin+xyz(n*slot.offset,0)
                    if slot.limit>0 {item(5,pos+[0,5.71,0],v,.off,Float(slot.limit))}
                    else {item(3,pos,v,.red,5)}
                }
            }
        }
        return count
    }
    func draw(_ plan:RoadsidePlan,city:City,encoder enc:DrawPass,slot:FrameSlot,frame:inout FrameData,chinese:Bool){
        guard Self.fillItems(plan,city:city,f:frame,chinese:chinese,into:&scratch)>0 else{return}
        enc.gpu.setRenderPipelineState(pipeline)
        enc.uniform(frame,0,.vertex)
        enc.buffer(vertices,1)
        var offset=0
        let dst=slot.signals.contents()
        for j in scratch.groups.indices where !scratch.groups[j].isEmpty {
            let span=sections[j],batch=scratch.groups[j],bytes=batch.count*MemoryLayout<V4>.stride
            guard offset+bytes<=slot.signals.length else{return}
            batch.withUnsafeBytes{source in dst.advanced(by:offset).copyMemory(from:source.baseAddress!,byteCount:bytes)}
            enc.buffer(slot.signals,2,offset:offset)
            enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:span.lowerBound,vertexCount:span.count,instanceCount:batch.count/2)
            offset+=bytes
        }
    }
}
private func verticesBuffer(_ d:MTLDevice,_ vertices:[V4])->MTLBuffer?{
    vertices.withUnsafeBytes{d.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}
}
