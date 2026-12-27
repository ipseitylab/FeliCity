import AppKit
import MetalKit
import FelicityContracts

@MainActor
enum Verification {
  static func run(_ d:MTLDevice,at dir:URL)throws {
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:600),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    let view=MTKView(frame:window.contentView!.bounds,device:d)
    view.framebufferOnly=false;view.isPaused=true;view.autoResizeDrawable=true
    window.contentView=view;window.title="FeliCity";window.alphaValue=0;window.ignoresMouseEvents=true;window.orderBack(nil)
    view.releaseDrawables();view.drawableSize=CGSize(width:1920,height:1200)
    var city=try City.start(sample:true)
    let graph=try Network(city.plan,land:city.land)
    let geometry=try Geometry(city,net:graph)
    print("Network: \(city.plan.roads.count) alignments, \(graph.junctions.count) junctions, \(graph.junctions.flatMap(\.links).count) lane connectors, \(graph.piers.count) piers")
    print("Geometry: \(geometry.verts.count/3) faces, \(geometry.forest.count) trees")
    let renderer=try Renderer(d)
    let mode=Upscale.temporal
    for i in 0..<6 {
      if i<3 {city.rig.camera.yaw+=0.008}
      let url=dir.appendingPathComponent("temporal.png")
      guard try renderer.draw(view,city:city,geometry:geometry,revision:1,waterRevision:1,mode:mode,low:false,contours:false,sunAngle:0.78,capture:url) else{throw Violation("Missing drawable")}
      let tex=try Data(contentsOf:url)
      guard tex.count>120000,renderer.active==mode else{throw Violation("Unexpected image or scaler")}
    }
    guard renderer.visible>0 else{throw Violation("No indirect draws")}
    guard let frame=renderer.targets,frame.reconstructing else{throw Violation("MetalFX input not reduced")}
    print("Reconstruction \(frame.width) × \(frame.height) → \(frame.outputW) × \(frame.outputH)")
    print("Metal 4.1 / temporal | \(renderer.visible)/\(geometry.batches.count) indirect draws | \(renderer.used>>20) MiB allocated")
    city.rig.camera.focus=V3(-204,8,-60)
    city.rig.camera.range=145;city.rig.camera.pitch=0.92
    _=try renderer.draw(view,city:city,geometry:geometry,revision:1,waterRevision:1,mode:.temporal,low:false,contours:false,sunAngle:0.78,capture:dir.appendingPathComponent("junction.png"))
    city.rig.camera.focus=V3(-104,4,-37);city.rig.camera.yaw=1.74;city.rig.camera.pitch=0.19;city.rig.camera.range=65
    _=try renderer.draw(view,city:city,geometry:geometry,revision:1,waterRevision:1,mode:.temporal,low:false,contours:false,sunAngle:0.78,capture:dir.appendingPathComponent("approach.png"))
    city.town.environment.overcast=0.81
    guard try renderer.draw(view,city:city,geometry:geometry,revision:1,waterRevision:1,mode:.native,low:false,
         contours:false,sunAngle:0.78,capture:dir.appendingPathComponent("overcast.png")) else{throw Violation("photoError")}
    var empty=try City.start(sample:false)
    empty.rig.camera=Camera(focus:V3(-201,8,-41),yaw:0.32,pitch:0.72,range:193)
    let base=try Network(empty.plan,land:empty.land)
    let before=try Geometry(empty,net:base)
    var style=Section.preset(.avenue)
    style.customize()
    style.parts=[Strip(.sidewalk),Strip(.nonMotor,direction:-1),Strip(.green),Strip(.bus,direction:-1),Strip(.drive,direction:-1),Strip(.green),Strip(.drive),Strip(.bus),Strip(.green),Strip(.nonMotor),Strip(.sidewalk)]
    var proposal=empty.plan
    try proposal.make(.spline,[[-370,-118],[-245,-31],[-175,-45],[-82,14]],style,empty.land)
    let proposed=try Preview(city:empty,next:proposal,base:base,erase:false)
    _=try renderer.draw(view,city:empty,geometry:before,revision:2,waterRevision:2,mode:.temporal,low:false,contours:false,sunAngle:0.74,capture:dir.appendingPathComponent("before.png"))
    _=try renderer.draw(view,city:empty,geometry:before,revision:2,waterRevision:2,mode:.temporal,low:false,contours:false,sunAngle:0.74,capture:dir.appendingPathComponent("transition.png"),ghost:proposed,ghostID:1)
    Thread.sleep(forTimeInterval:0.17)
    let ok=try renderer.draw(view,city:empty,geometry:before,revision:2,waterRevision:2,mode:.temporal,low:false,contours:false,sunAngle:0.74,capture:dir.appendingPathComponent("preview.png"),ghost:proposed,ghostID:1)
    guard ok else{throw Violation("Preview not presented")}
    empty.plan=proposed.candidate
    let after=try Geometry(empty,net:proposed.net)
    _=try renderer.draw(view,city:empty,geometry:after,revision:3,waterRevision:2,mode:.temporal,low:false,contours:false,sunAngle:0.74,capture:dir.appendingPathComponent("boulevard.png"))
    Thread.sleep(forTimeInterval:0.15)
    _=try renderer.draw(view,city:empty,geometry:after,revision:3,waterRevision:2,mode:.temporal,low:false,contours:false,sunAngle:0.74,capture:dir.appendingPathComponent("boulevard.png"))
    empty.rig.camera=Camera(focus:V3(-212,9,-41),yaw:1.52,pitch:0.195,range:43)
    _=try renderer.draw(view,city:empty,geometry:after,revision:3,waterRevision:2,mode:.temporal,low:false,contours:false,sunAngle:0.74,capture:dir.appendingPathComponent("street.png"))
    print("Preview | \(proposed.vertices.count/3) faces | \(style.parts!.count) strips | \(style.half*2) m")
    print("Verified \(renderer.frame) presented frames. Allocation peak sampled \(renderer.high>>20) MiB.")
    let alder=try City.alder(),built=try BuiltWorld(alder)
    print("Alder | \(alder.town.lots.count) parcels | \(alder.town.population) residents | \(alder.town.employed) jobs | \(built.geometry.verts.count/3) faces")
    guard alder.town.population>100,alder.town.employed>10 else{throw Violation("settlement")}
    _=try renderer.draw(view,city:alder,geometry:built.geometry,revision:4,waterRevision:4,mode:.temporal,low:false,contours:false,sunAngle:0.86,capture:dir.appendingPathComponent("city.png"))
    var street=alder
    if let car=street.traffic.running.first(where:{$0.kind==0}) {
      street.rig.camera=Camera(focus:car.position+V3(0,1,0),yaw:0.64,pitch:0.24,range:22)
      _=try renderer.draw(view,city:street,geometry:built.geometry,revision:4,waterRevision:4,mode:.temporal,low:false,contours:false,sunAngle:1.12,capture:dir.appendingPathComponent("fleet.png"))
    }
    if let joint=built.net.junctions.first(where:{$0.active?.signal != nil}),let arm=joint.arms.first(where:{$0.mouth != nil}),let m=arm.mouth {
      let q=joint.center+V3(0,1.85,0)
      street.rig.camera=Camera(focus:q,yaw:atan2(-m.tangent.x,m.tangent.y),pitch:0.18,range:m.reach+22)
      _=try renderer.draw(view,city:street,geometry:built.geometry,revision:4,waterRevision:4,mode:.temporal,low:false,contours:false,sunAngle:0.97,capture:dir.appendingPathComponent("signals.png"))
    }
    street.rig=alder.rig;street.town.environment.solarClock=true;street.town.hour=21
    _=try renderer.draw(view,city:street,geometry:built.geometry,revision:4,waterRevision:4,mode:.temporal,low:false,contours:false,sunAngle:1.12,capture:dir.appendingPathComponent("night.png"))
    var coastal=try City.start(sample:false)
    let block=V2(-4243,-3574)
    try coastal.plan.make(.grid,[block,block+V2(340,312)],Section.preset(.street),coastal.land,grid:4)
    try coastal.plan.make(.spline,[block+V2(340,312),block+V2(650,420),block+V2(860,526)],Section.preset(.avenue),coastal.land)
    coastal.land.paint(.lower,from:block+V2(445,20),to:block+V2(490,120),radius:43,strength:9)
    coastal.land.paint(.flood,from:block+V2(445,20),to:block+V2(490,120),radius:37,strength:7.5)
    let coastNet=try Network(coastal.plan,land:coastal.land)
    let exterior=StreetGraph(coastal.plan,coastNet)
    for road in coastal.plan.roads.prefix(5) {
      for p in road.path {
        try? coastal.town.zone(p.plane+V2(0,18),as:.cottage,in:0,net:coastNet,streets:exterior,land:coastal.land,instant:true)
      }
    }
    let coastMesh=try Geometry(coastal,net:coastNet)
    coastal.rig.camera=Camera(focus:xyz(block+V2(230,156),12),yaw:0.68,pitch:0.61,range:620)
    _=try renderer.draw(view,city:coastal,geometry:coastMesh,revision:5,waterRevision:5,mode:.temporal,low:false,contours:false,sunAngle:0.76,capture:dir.appendingPathComponent("regional.png"))
    print("Regional \(renderer.drawnTiles) tiles / \(renderer.finePages) detail pages / \(coastal.town.lots.count) lots")
    // Exercise the regional page table and all optional lens stages inside
    // the same MetalFX flight, including the reverse-Z depth handoff.
    var journal=History()
    let a=block+V2(340,120),b=block+V2(382,255)
    try coastal.coat(.cover(.paving),from:a,to:b,radius:29,history:&journal)
    try coastal.coat(.deposit(.soil,220),from:a,to:b,radius:74,history:&journal)
    var look=VisualSettings()
    look.manualSun=true;look.elevation=26;look.occlusion=0.42;look.reflections=0.7
    look.bloom=0.12;look.aperture=0.19;look.tilt=0.27;look.air=0.4;look.particles=0.1
    coastal.rig.visual=look
    let painted=try Geometry(coastal,net:coastNet)
    for survey in [true,false] {
      let path=dir.appendingPathComponent(survey ? "resources.png":"studio.png")
      guard try renderer.draw(view,city:coastal,geometry:painted,revision:6,waterRevision:5,
          mode:.temporal,low:false,contours:false,sunAngle:0.76,capture:path,resources:survey)
          else{throw Violation("photoError")}
    }
    guard renderer.lastError==nil else{throw Violation("gpu")}
    print("Ground atlas, resources and studio optics verified")
    print("Transport | \(street.traffic.running.count) active agents | \(street.people.count) individual records")
    window.orderOut(nil)
  }
}
extension Verification {
  static func smoke(_ desktop:Desktop)async throws{
    let s=desktop.studio
    func render(_ sec:Double)async {try? await Task.sleep(for:.seconds(sec))}
    // Start just before a real hour boundary so the smoke test observes
    // the entire settlement without changing traffic or solar clock speed.
    let folder=ProcessInfo.processInfo.environment["FEL_UI_CAPTURE"].map{URL(fileURLWithPath:$0)}
    if let folder {try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)}
    func snapshot(_ label:String) throws {
      guard let folder,let panel=desktop.window.contentView else{return}
      guard let surface=locate(panel),let controls=Verification.controls(panel) else{throw Violation("photoError")}
      // This call runs outside MTKView.draw(in:). Request a separate drawable
      // so the next display callback never presents this snapshot a second time.
      let wasPaused=surface.isPaused
      surface.isPaused=true
      defer{surface.isPaused=wasPaused}
      let target=folder.appendingPathComponent(label+".png")
      let ok=try s.renderer.draw(surface,city:s.city,geometry:s.built.geometry,revision:s.revision,
          waterRevision:s.waterRevision,mode:s.scaler,low:s.low,contours:s.tool == .terrain,sunAngle:s.sun,
          capture:target,ui:controls,ghost:s.draft.preview,ghostID:s.draftID,site:s.showBuilding ? s.draft.building:nil)
      guard ok else{throw Violation("photoError")}
    }
    func locate(_ v:NSView)->Surface?{
      if let surface=v as? Surface{return surface}
      for sub in v.subviews {if let target=locate(sub){return target}}
      return nil
    }
    await render(0.8)
    guard let surface=locate(desktop.window.contentView!) else{throw Violation("No MTKView")}
    print("MTKView \(surface.bounds) drawable \(surface.drawableSize) paused \(surface.isPaused) visible \(desktop.window.occlusionState.contains(.visible)) delegate \(surface.delegate != nil), frames before tabs \(s.renderer.frame), wall \(s.wall)")
    surface.driveWhenOccluded=true
    surface.draw()
    s.browseMaps();await render(folder==nil ? 0.2:1.5)
    guard s.showMaps else{throw Violation("mapStudio")}
    try snapshot("maps");s.showMaps=false
    s.toggleMap();await render(folder==nil ? 0.18:0.5)
    try snapshot("survey");s.toggleMap()
    for tool in Tool.allCases {
      s.changeTool(tool)
      surface.draw()
      await render(0.15)
      if tool == .road {try snapshot("engineering")}
      if tool == .city {
        s.action = .zoneUpgrade;s.changeBase(.works);s.planning.focus = .industrialTech
        surface.draw();await render(0.21);try snapshot("zoning")
        s.action = .inspect
        if let first=s.city.town.lots.first {
          s.townClick(first.center);guard s.siteID==first.id else{throw Violation("Inspector selection")}
        }
      }
      if tool == .manage {
        for j in ManagementTabs.pages.indices {
          s.page=j;surface.draw();await render(0.18)
          if j==1 {
            guard s.city.town.rapid.tracks.count>=4 else{throw Violation("badMetro")}
            s.transit.fleetTab=1;await render(0.18);try snapshot("metro")
            s.transit.fleetTab=2;await render(0.15)
            s.transit.fleetTab=0
          }
          if j==6 {
            for mode in TradeSection.allCases {
              s.merchants.section=mode;surface.draw();await render(0.17)
              try snapshot(mode.rawValue)
            }
          }
          if j==7,let place=s.city.town.lots.first(where:{$0.kind == .clinic}) {
            s.serviceTarget(place.center)
            s.dispatcher.expansions=true
            s.civicChange{$0.sockets[4] = .helipad}
            try await s.waitForEdits()
            guard let index=s.siteIndex,s.city.town.lots[index].campus?.sockets[4] == .helipad else{throw Violation("extension site=\(s.siteID ?? -1) message=\(s.message) history=\(s.history.cursor) epoch=\(s.modelEpoch)")}
            surface.draw();await render(0.3)
            try snapshot("dispatch")
            s.move(true);try await s.waitForEdits()
            guard s.city.town.lots[index].campus?.sockets[4]==nil else{throw Violation("undo extension")}
          }
        }
        s.page=0
      }
      if tool == .traffic,let index=s.built.net.junctions.firstIndex(where:{$0.paved && $0.arms.count==4}) {
        s.selectJunction(index);s.signalEdit{$0.enabled=true;$0.group=4;$0.offset=3}
        for tab in TrafficPage.allCases {s.director.page=tab;surface.draw();await render(0.25)}
        try snapshot("signals")
        guard s.signalNode?.active?.signal?.offset==3 else{throw Violation("Signal edit")}
        s.move(true);try await s.waitForEdits();s.move(false);try await s.waitForEdits()
        guard s.signalNode?.active?.signal?.group==4 else{throw Violation("Signal redo")}
      }
      if tool == .workshop {
        s.workClick(s.city.plan.roads[0].path[0].plane)
        for item in Craft.allCases {s.craft=item;surface.draw();await render(0.12)}
      }
    }
    s.switchLanguage();s.changeTool(.road);await render(0.3)
    s.switchLanguage();s.changeTool(.manage)
    let prev=s.city.plan
    if let first=s.city.town.lots.first {s.townClick(first.center)}
    var large=try City.metropolis()
    let start=large.town.hour
    large.calendar.within=CityCalendar.units-15*large.calendar.rate.rawValue
    try s.changeCity(large)
    s.paused=false
    s.changeTool(.city);s.action = .inspect
    for _ in 0..<19 {surface.draw();await render(0.1)}
    let file=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
    defer{try? FileManager.default.removeItem(at:file)}
    try WorldFile.write(s.city,to:file)
    let result=try WorldFile.recover(file)
    print("Smoke status | renderer failure \(s.failed) frames \(s.renderer.frame) hour \(start) -> \(s.city.town.hour) population \(s.city.town.population) visible \(desktop.window.occlusionState.rawValue) data match \(result.0.people==s.city.people)")
    guard !s.failed,s.renderer.frame>10,s.city.town.hour==start+1,result.0.calendar==s.city.calendar,result.0.people==s.city.people,prev != s.city.plan,s.city.town.population>=10000 else{throw Violation("interactive smoke")}
    print("Native window | \(s.renderer.frame) draws | \(s.city.town.population) residents | \(s.city.town.balance) cents | \(s.city.tick) fluid steps | \(s.renderer.high>>20) MiB peak")
    print("Verified \(Tool.allCases.count) tabs, \(ManagementTabs.pages.count) management pages, station extension and undo, trade policies, inspector, workshop modes, UI language switching, metropolitan save and population.")
    var archives=Set<String>()
    for sample in PlayableCity.allCases {
      let city=try sample.read()
      try s.enterExample(sample,city)
      guard s.inspecting,!s.panel,s.autosaveLeaf != "Auto.fel",archives.insert(s.autosaveLeaf).inserted,
            s.marks.count==sample.views.count,city.town.campuses==s.city.town.campuses else{throw Violation("example")}
      let frame=s.renderer.frame
      for i in s.marks.indices {
        s.restore(i);surface.draw();await render(0.11)
        guard !s.failed,s.renderer.lastError==nil,s.viewLabel(i).contains(s.text(sample.views[i])) else{throw Violation("example view")}
      }
      guard s.renderer.frame>frame else{throw Violation("example frame")}
      print("\(sample.rawValue) • \(s.marks.count) viewpoints • \(s.renderer.frame-frame) draws • \(s.autosaveLeaf)")
    }
    desktop.window.orderOut(nil)
  }
}
