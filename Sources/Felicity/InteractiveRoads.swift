import Metal
import QuartzCore
import simd
import Foundation
import FelicityContracts

/// The UI owns a single active evaluation and a replaceable next request.
/// Only committed worlds can modify services, journeys, budgets or history.
struct RoadIntent:Sendable,Equatable {
    var points:[V2]
    var mode:DrawMode
    var section:Section
    var gap:Float,angle:Float,radius:Float
    var grid:Int
    var ignore:Bool
    var revision:UInt64
    var stack:StackChange?
    var hub:InterchangeDraft?
    var profile:EngineeredRoute?
    var selection:[RoadRange]?
    var keepProfile=true
    var turnBay:RightBay?
    var levels=[RoadLevel]()
    func guidePath(_ land:Land)->[V3] {
        if levels.isEmpty {return points.map{xyz($0,land.h($0)+section.elevation+0.32)}}
        if points.count>=2,levels.contains(where:{$0.offset != levels[0].offset}) {
            var heights=levels
            let path:[V2]
            if mode == .arc,points.count==3 {
                path=Alignment.quadratic(points[0],points[1],points[2])
                heights.remove(at:1)
            }else if mode == .spline {path=Alignment.spline(points)}
            else {path=Alignment.line(points[0],points[1])}
            if let line=try? Alignment.drawnGrade(path,section,land,anchors:points,levels:heights) {return line}
        }
        return zip(points,levels).map{xyz($0,$1.height($0,section,land))}
    }
    func evaluate(_ c:City,_ base:Network)throws->(Plan,RoadAmendment?) {
        var plan=c.plan
        if let selection {
            try turnBay?.configure(&plan,base)
            let change=try plan.edit(selection,mode:mode,style:section,land:c.land,net:base,town:c.town,preserveProfile:keepProfile)
            return (plan,change)
        }
        return (try proposed(c,base),nil)
    }
    func proposed(_ c:City,_ base:Network)throws->Plan {
        var plan=c.plan
        if selection != nil {return try evaluate(c,base).0}
        if let profile {
            try profile.apply(to:&plan,net:base,land:c.land,style:section,protecting:ignore ? nil:c.town)
            return plan
        }
        if let hub {
            try hub.apply(to:&plan,land:c.land,net:base,protecting:ignore ? nil:c.town)
            return plan
        }
        if let stack {
            try stack.apply(to:&plan,c.land,base,protecting:ignore ? nil:c.town)
            return plan
        }
        try plan.make(mode,points,section,c.land,gap:gap,grid:grid,radius:radius,gridAngle:angle * .pi/180,existing:base,waterTraffic:c.town.waterTraffic,protecting:ignore ? nil:c.town,levels:levels)
        return plan
    }
    func conflicts(_ town:Town,_ old:Network,_ graph:Network)->Bool {
        guard mode != .replace && mode != .erase && !ignore else{return false}
        for c in town.estates {
            for s in c.flights?.pavements ?? [] where s.plot.obstructed(by:graph) && !s.plot.obstructed(by:old) {return true}
        }
        if let rail=town.metro {
            for s in rail.stations.values where s.design.modern && s.servesHouse && s.plot.obstructed(by:graph) && !s.plot.obstructed(by:old) {return true}
        }
        return town.lots.contains{ lot in
            if lot.edition != nil {
                let site=Plot(lot)
                return site.obstructed(by:graph,except:lot.road) && !site.obstructed(by:old,except:lot.road)
            }
            return graph.occupied(lot.center,extra:10) && !old.occupied(lot.center,extra:10)
        }
    }
}
struct RoadResult:Sendable {
    var image:Preview?
    var failure:String?
    var elapsed:Double=0
}
struct Assembly:Sendable {
    let state:City,world:BuiltWorld,scene:BufferedScene
    var change:Edit
}
/// The device is safe for simultaneous creation of resources. None of these
/// operations encodes into the display's command buffer.
struct CityUploader:@unchecked Sendable {
    let device:MTLDevice
    let budget:Int
    let base:BufferedScene?
    var cached:Geometry?
    @MainActor init(_ renderer:Renderer,reuse:Geometry?=nil) {
        device=renderer.device;budget=(renderer.capacity[.meshes]<<20)/4
        base=renderer.scene;cached=reuse
    }
    func render(_ world:Geometry)throws->BufferedScene {
        try BufferedScene(device,world,budget:budget,reusing:base)
    }
    func preview(_ input:RoadIntent,_ c:City,_ base:Network)->RoadResult {
        let clock=CACurrentMediaTime()
        do{
            let (plan,amendment)=try input.evaluate(c,base)
            try Task.checkCancellation()
            var image=try Preview(city:c,next:plan,base:base,erase:input.mode == .erase,cached:cached,amendment:amendment,engineering:input.profile,hub:input.hub)
            let collision=input.conflicts(c.town,base,image.net)
            try Task.checkCancellation()
            image.prepared=try render(image.world)
            if collision {image.obstacle="plotOccupied"}
            if !c.town.unlimited && image.price>c.town.balance {image.obstacle="funds"}
            let issue=image.obstacle
            return RoadResult(image:image,failure:issue,elapsed:(CACurrentMediaTime()-clock)*1000)
        }catch{
            return RoadResult(failure:(error as? Violation)?.description ?? "invalidRoute",elapsed:(CACurrentMediaTime()-clock)*1000)
        }
    }
    func commit(_ input:RoadIntent,_ c:City,_ base:Network,_ ready:Preview?,previous:StreetGraph?=nil)throws->Assembly{
        let staged:Preview
        if let ready{staged=ready}
        else{
            let (plan,amendment)=try input.evaluate(c,base)
            staged=try Preview(city:c,next:plan,base:base,erase:input.mode == .erase,cached:cached,amendment:amendment,engineering:input.profile,hub:input.hub)
        }
        if let issue=staged.obstacle {throw Violation(issue)}
        if input.conflicts(c.town,base,staged.net){throw Violation("plotOccupied")}
        var next=c
        try next.town.pay(staged.price)
        var edit=Edit(c.plan,staged.candidate);edit.cashDelta=next.town.balance-c.town.balance
        edit.amendment=staged.amendment
        staged.amendment?.apply(to:&next.town)
        if staged.setbacks.changed {
            edit.setback=staged.setbacks
            staged.setbacks.apply(to:&next.town,reverse:false)
        }
        next.plan=staged.candidate
        try next.surveyPorts(staged.net)
        let world=BuiltWorld(network:staged.net,geometry:staged.world,streets:staged.streets ?? StreetGraph(next.plan,staged.net))
        try next.renew(world.streets,previous:previous,network:world.net)
        let scene=try staged.prepared ?? render(world.geometry)
        return Assembly(state:next,world:world,scene:scene,change:edit)
    }
}
extension City {
    mutating func renew(_ graph:StreetGraph,previous:StreetGraph?=nil,network:Network?=nil)throws {
        town.networkUpkeep=plan.upkeep
        town.exchange.invalidatePaths()
        town.connect(graph)
        guard reconcilePeople(graph) else {throw Violation("populationDrift")}
        validateTrips(graph,previous:previous,network:network)
    }
}
extension Studio {
    var largeEdit:Bool {built.streets.nodes.count>1700 || city.town.lots.count>96 || built.geometry.verts.count>950000}
    func intent(_ points:[V2],guide:Draft?=nil)->RoadIntent{
        if usingRange,let rightBay {
            return .init(points:[],mode:.replace,section:rightBay.style,gap:0,angle:0,radius:0,grid:1,
                          ignore:false,revision:revision,selection:[rightBay.range],turnBay:rightBay)
        }
        let stack=tool == .traffic ? director.stack:nil
        if tool == .road,mode == .adaptiveHub,let hub {
            return RoadIntent(points:[],mode:mode,section:.preset(.avenue),gap:0,angle:0,radius:hub.radius,grid:1,
                              ignore:overrideCollision,revision:revision,hub:hub)
        }
        let levels=levels(for:points,guide:guide ?? draft)
        var style=section
        if let end=levels.last {style.elevation=end.offset}
        return .init(points:points,mode:stack==nil ? mode:.replace,section:style,gap:gap,angle:angle,radius:radius,grid:grid,
              ignore:overrideCollision,revision:revision,stack:stack,
              profile:usingProfile ? (guide?.profileProposal ?? alignment):nil,
              selection:usingRange ? (guide ?? draft).workRanges:nil,keepProfile:keepProfile,
              levels:levels)
    }
    func discardPreview(){
        editSerial &+= 1
        pendingRoad=nil;previewWork?.cancel()
        shownRoad=nil;activeRoad=nil
    }
    func queuePreview(_ points:[V2],_ view:Draft){
        let query=intent(points,guide:view)
        var guide=view
        if let previous=shownRoad,previous==query,let scene=draft.preview {
            pendingRoad=nil
            guide.preview=scene;guide.survey=scene.survey;if !usingRange {guide.paths=scene.paths}
            guide.problem=draft.problem
            draft=guide
            return
        }
        // A mesh at the previous elevation is misleading during a held key.
        // Show the new grade immediately while the full proposal catches up.
        let regrading = !query.levels.isEmpty && (shownRoad?.levels != query.levels || shownRoad?.section.profile != query.section.profile)
        guide.preview=regrading ? nil:draft.preview
        guide.awaitingPreview=true
        if points.count>=2 {
            let path=query.guidePath(city.land)
            guide.paths=[path];guide.survey=Survey(path)
        }
        draft=guide
        if activeRoad==query {pendingRoad=nil;return}
        if pendingRoad != nil {roadSuperseded+=1}
        pendingRoad=query
        startPreviewJob()
    }
    func startPreviewJob(){
        guard previewWork==nil,let query=pendingRoad,!busy else{return}
        pendingRoad=nil
        let state=city,base=built.net,uploader=CityUploader(renderer,reuse:built.geometry)
        let ticket=editSerial
        activeRoad=query;roadJobs+=1
        let work=Task.detached(priority:.userInitiated){
            uploader.preview(query,state,base)
        }
        previewWork=work
        Task{[weak self] in
            let outcome=await work.value
            guard let self else{return}
            previewWork=nil;activeRoad=nil
            defer{startPreviewJob()}
            guard ticket==editSerial,!busy,tool == .road || (tool == .traffic && director.stack != nil),
                  !work.isCancelled,draft.awaitingPreview else{return}
            if query.revision != revision {
                if director.stack != nil || hub != nil || usingProfile || usingRange {queuePreview([],draft)}
                return
            }
            if let next=pendingRoad,!next.levels.isEmpty,
               next.levels != query.levels || next.section.profile != query.section.profile {return}
            var guide=draft
            lastDraftMS=outcome.elapsed
            guide.preview=outcome.image
            guide.awaitingPreview=pendingRoad != nil
            shownRoad=query
            guide.problem=outcome.failure
            if let p=outcome.image{
                if !guide.awaitingPreview {if !usingRange {guide.paths=p.paths};guide.survey=p.survey}
                if !city.town.unlimited && p.price>city.town.balance {guide.problem="funds"}
            }
            draftID &+= 1;draft=guide
        }
    }
    func accept(_ staged:Assembly,history restored:History?=nil)throws {
        if let restored {history=restored}else{try history.push(staged.change,nextLotID:staged.state.town.nextID)}
        let rig=city.rig
        var updated=staged.state
        updated.rig=rig;city=updated;built=staged.world
        alignTrafficSelection()
        city.checkBays(built)
        trip=nil;revision &+= 1;waterRevision &+= 1;dirty=true;version &+= 1
        canUndo=history.canUndo;canRedo=history.canRedo;cancel()
        renderer.scene=staged.scene;renderer.sceneVersion=revision
        renderer.last=nil;renderer.shadowDirty=true
    }
    func commitLarge(_ points:[V2]){
        let query=intent(points),ready=shownRoad==query ? draft.preview:nil
        let state=city,graph=built.net,previous=built.streets,epoch=modelEpoch,upload=CityUploader(renderer,reuse:built.geometry)
        let running=previewWork,canUse=activeRoad==query
        if !canUse {discardPreview()}else{pendingRoad=nil}
        busy=true
        Task{
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){
                    let prior=await running?.value
                    let loaded=ready ?? (canUse ? prior?.image:nil)
                    return try upload.commit(query,state,graph,loaded,previous:previous)
                }.value
                guard query.revision==revision,epoch==modelEpoch else{throw Violation("staleWork")}
                try accept(result)
                continueRoad(points,firstID:state.plan.nextID,level:query.section.elevation)
            }catch{refreshNeeded=true;toast(local(error))}
        }
    }
}
/// Conservative screen-space rejection, including segments touching the near
/// plane. Passing groups still run the original perspective-correct distance test.
struct RoadCluster:Sendable {
    let from:Int,to:Int,center:V3
    let radius:Float
    init(_ path:[V3],from:Int,to:Int) {
        self.from=from;self.to=to
        var a=path[from],b=a
        for k in from+1...to {a=simd_min(path[k],a);b=simd_max(path[k],b)}
        center=(a+b)*0.5;radius=distance(a,b)*0.5+0.02
    }
    @inline(__always) func touches(_ screen:V2,_ lens:Projection,_ scale:Float)->Bool {
        let q=lens.clip(center)
        if q.w+radius<0.18{return false}
        if q.w<radius+0.19{return true}
        let uv=(screen-lens.half)/lens.half
        let error=abs(V2(q.x,-q.y)-uv*q.w)*lens.half
        let bound=radius*(scale+abs(screen-lens.half))+(q.w+radius)*32
        return error.x<=bound.x && error.y<=bound.y
    }
}
extension Network {
    func nearest(_ p:V2,limit:Float,skip:Int=0)->Hit?{
        let k=Self.key(p)
        let reach=min(128,max(1,Int(ceil((limit+15.5)/32))))
        var best=limit*limit
        var result:Hit?
        for y in -reach...reach {for x in -reach...reach {
            guard let row=cells[k+2048*y+x] else{continue}
            for item in row where item.road != skip {
                let v=(item.b-item.a).plane
                let t=clamp(dot(p-item.a.plane,v)/max(1e-5,length_squared(v)),0,1)
                let q=lerp(item.a,item.b,t)
                let d=distance_squared(p,q.plane)
                if d<best || (d==best && item.road<(result?.road ?? -1)) {
                    best=d;result=Hit(road:item.road,i:item.i,t:t,point:q,tangent:unit(v),dist:sqrt(d))
                }
            }
        }}
        return result
    }
}
struct PausedPicture:Equatable {
    var camera:Camera
    var revision,water,preview:UInt64
    var clouds,sun:Float
    var tick:UInt64
    var display:Upscale
    var low,contours:Bool
    var size:CGSize
    var version:Int
}
@MainActor enum RoadLatency {
    static func run(_ d:MTLDevice,blocks:Int)async throws {
        let s=try Studio(d)
        let spec=try MapCatalogue.standard(blocks)
        let setup=try await Task.detached(priority:.userInitiated){
            try MetropolitanSession(project:MapProject(spec))
        }.value
        s.install(setup);s.paused=true
        let sheet=Subdivision(spec)
        let aim=sheet.point(Float(blocks)+2.5,Float(blocks)/2)
        s.viewRig.camera=Camera(focus:xyz(aim,s.city.land.h(aim)),yaw:0,pitch:0.82,range:380)
        s.changeTool(.road);s.changeMode(.straight);s.section=Section.preset(.street)
        let size=V2(1440,840)
        let start=V2(590,420)
        let pre=Soak.rss()
        s.pointer(start,size:size,bypass:true);s.click()
        guard s.anchors.count==1 else{throw Violation("cad anchor")}
        var taps=[Double](),worstGap=0.0
        let before=CACurrentMediaTime()
        for i in 0..<120{
            let clock=CACurrentMediaTime()
            s.pointer(V2(732+Float(i)*1.3,490-0.55*Float(i)),size:size)
            taps.append((CACurrentMediaTime()-clock)*1000)
            try await Task.sleep(for:.milliseconds(8))
            worstGap=max(worstGap,CACurrentMediaTime()-clock)
        }
        let last=CACurrentMediaTime()
        while s.previewWork != nil || s.pendingRoad != nil {
            try await Task.sleep(for:.milliseconds(2))
            guard CACurrentMediaTime()-last<24 else{throw Violation("cad timeout")}
        }
        taps.sort()
        print("CAD • \(s.city.town.population) residents / \(s.city.town.lots.count) lots / \(s.built.streets.nodes.count) samples. Input handler, background evaluation, no display.")
        print(String(format:"120 cursor samples in %.1f ms • p50 %.3f p95 %.3f max %.3f ms • main actor longest interval %.3f ms with 8 ms sleep",
                     (last-before)*1000,taps[60],taps[114],taps[119],worstGap*1000))
        print(String(format:"%d submitted, %d superseded • last evaluation %.3f ms, after last input %.3f ms • RSS %llu→%llu MiB",
            s.roadJobs,s.roadSuperseded,s.lastDraftMS,(CACurrentMediaTime()-last)*1000,pre>>20,Soak.rss()>>20))
        guard let preview=s.draft.preview,!s.draft.awaitingPreview,s.draft.problem==nil else{throw Violation("cad \(s.draft.problem ?? "missing")")}
        let commit=CACurrentMediaTime()
        s.click()
        let inputTime=CACurrentMediaTime()-commit
        while s.busy {try await Task.sleep(for:.milliseconds(2))}
        print(String(format:"Commit handler %.3f ms, complete including topology and residents %.3f ms",inputTime*1000,(CACurrentMediaTime()-commit)*1000))
        guard preview.candidate==s.city.plan,s.canUndo,s.city.people.count==s.city.town.population else{throw Violation("cad commit \(s.message)")}
        print("Exact submitted preview recovered at commit, population and history verified.")
    }
}
extension Studio {
    /// Revision and epoch are checked after suspension. The camera is independent
    /// and is merged by accept, so orbiting during a commit never rolls it back.
    func rebuildLarge(_ snapshot:City,change:Edit,history:History?=nil){
        guard !busy else{return}
        let upload=CityUploader(renderer),token=revision,epoch=modelEpoch,previous=built.streets
        discardPreview();busy=true
        Task{
            defer{busy=false}
            do{
                let staged=try await Task.detached(priority:.userInitiated){
                    var next=snapshot
                    let world=try BuiltWorld(snapshot)
                    try next.renew(world.streets,previous:previous,network:world.net)
                    return Assembly(state:next,world:world,scene:try upload.render(world.geometry),change:change)
                }.value
                guard token==revision,epoch==modelEpoch else{throw Violation("staleWork")}
                try accept(staged,history:history)
            }catch{toast(local(error))}
        }
    }
    func waitForEdits(timeout:Double=30)async throws{
        let end=CACurrentMediaTime()+timeout
        while busy || previewWork != nil || pendingRoad != nil {
            if CACurrentMediaTime()>end{throw Violation("Edit did not settle")}
            try await Task.sleep(for:.milliseconds(2))
        }
    }
}
