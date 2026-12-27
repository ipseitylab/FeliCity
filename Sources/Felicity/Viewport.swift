import AppKit
import MetalKit
import SwiftUI
import simd

@MainActor
final class Surface:MTKView,MTKViewDelegate {
  let studio:Studio
  private var tracking:NSTrackingArea?
  var driveWhenOccluded=false
  private var rotating=false
  private var trafficModifierClick=false
  private var dragStart:NSPoint?
  private var hubRightClick=false
  init(_ s:Studio) {
    studio=s
    super.init(frame:.zero,device:s.renderer.device)
    colorPixelFormat = .bgra8Unorm
    // On M5 Pro, framebuffer-only drawables can show magenta tiles during
    // window composition even when the final fragment output is correct.
    // Use the same readable drawable for gameplay and captures.
    framebufferOnly=false;autoResizeDrawable=true
    preferredFramesPerSecond=NSScreen.main?.maximumFramesPerSecond ?? 60
    delegate=self
  }
  required init(coder:NSCoder){fatalError()}
  override var acceptsFirstResponder:Bool {studio.menuPage==nil && studio.desk==nil && !studio.loadingContent}
  override func hitTest(_ point:NSPoint)->NSView? {acceptsFirstResponder ? super.hitTest(point):nil}
  override func viewDidMoveToWindow(){
    super.viewDidMoveToWindow()
    (window as? GameWindow)?.surface=self
    window?.acceptsMouseMovedEvents=true;window?.makeFirstResponder(self)
  }
  override func updateTrackingAreas(){
    if let tracking {removeTrackingArea(tracking)}
    super.updateTrackingAreas()
    let t=NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect,.enabledDuringMouseDrag],owner:self,userInfo:nil)
    addTrackingArea(t);tracking=t
  }
  func endGesture(){trafficModifierClick=false;rotating=false;dragStart=nil;hubRightClick=false;if studio.hubResizing {studio.endHubResize()}}
  override func cancelOperation(_ sender:Any?){endGesture();studio.back()}
  override func resignFirstResponder()->Bool {studio.stopMoving();return super.resignFirstResponder()}
  func draw(in view:MTKView){if driveWhenOccluded || window?.occlusionState.contains(.visible) == true {studio.draw(self)}}
  func mtkView(_ view:MTKView,drawableSizeWillChange size:CGSize) {studio.version+=1}
  func locate(_ e:NSEvent,smooth:Bool=false,cameraMoved:Bool=false){
    if !acceptsFirstResponder || studio.watch != nil || studio.optionBook != nil {return}
    let p=convert(e.locationInWindow,from:nil)
    let mouse=V2(Float(p.x),Float(isFlipped ? p.y:bounds.height-p.y))
    let size=V2(Float(bounds.width),Float(bounds.height))
    if cameraMoved || (smooth && studio.tool == .road) {
      studio.motion=(mouse,size,e.modifierFlags.contains(.shift),cameraMoved)
    }else{
      studio.motion=nil
      studio.pointer(mouse,size:size,bypass:e.modifierFlags.contains(.shift))
    }
  }
  override func mouseMoved(with event:NSEvent){
    // During a gesture the ordinary hover events must not displace the
    // pending camera event or rebuild a construction draft on every sample.
    locate(event,smooth:true,cameraMoved:studio.gestures.pending || studio.cameraControls.holdingZoom)
  }
  override func mouseExited(with event:NSEvent){guard acceptsFirstResponder else{return};studio.motion=nil;if studio.anchors.isEmpty && studio.hub==nil && studio.rangeStart==nil && studio.alignment.stakes.isEmpty{studio.discardPreview();studio.draft=Draft();studio.draftID+=1}}
  override func mouseDown(with e:NSEvent){
    window?.makeFirstResponder(self)
    // Picking always refers to the frame under the pointer.
    studio.gestures=CameraGestures()
    studio.cameraControls.releaseAnchor()
    studio.cameraControls.glide=nil
    if studio.watch != nil || studio.eyeLevelActive {rotating=true;dragStart=nil;return}
    locate(e)
    if studio.samplingMap && !e.modifierFlags.contains(.control) {
      rotating=false;dragStart=nil;studio.click();return
    }
    if !e.modifierFlags.contains(.control),let mouse=studio.cursorScreen,studio.beginHubResize(mouse) {return}
    if studio.tool == .road && e.clickCount<2,let at=studio.cursorScreen,let index=studio.controlPoint(at:at) {
      if studio.usingProfile {studio.selectStake(index)}
      studio.dragHandle=index
      return
    }
    if e.modifierFlags.contains(.option) && studio.tool == .road {studio.pickStyle();return}
    trafficModifierClick=studio.tool == .traffic && studio.fleetPage == .controlRoom && e.modifierFlags.contains(.control)
    if !trafficModifierClick,let p=studio.draft.cursor,studio.trafficShortcut(p,flags:e.modifierFlags) {return}
    rotating=studio.tool == .camera || studio.tool == .survey || e.modifierFlags.contains(.control)
    dragStart = !rotating && studio.tool == .road && studio.anchors.isEmpty && [.straight,.parallel,.grid,.ramp].contains(studio.mode) ? e.locationInWindow:nil
    if !rotating && studio.tool == .workshop && [.relocate,.editDetails].contains(studio.craft) &&
       studio.detailing.pick == .detailMarquee && studio.anchors.isEmpty {dragStart=e.locationInWindow}
    if !rotating && studio.drawingDistrict,let p=studio.draft.cursor {studio.districtTrail=[p];return}
    if !rotating {studio.click(double:e.clickCount>=2)}
  }
  override func mouseDragged(with e:NSEvent){
    if studio.samplingMap && !rotating {return}
    trafficModifierClick=false
    if rotating {studio.orbitByMouse(dx:Float(e.deltaX),dy:Float(e.deltaY))}
    locate(e,cameraMoved:rotating)
    if !rotating && studio.tool == .workshop && [.relocate,.editDetails].contains(studio.craft) &&
       studio.detailing.pick == .detailMarquee && studio.anchors.isEmpty {dragStart=e.locationInWindow}
    if !rotating && studio.drawingDistrict,let p=studio.draft.cursor {studio.traceDistrict(p)}
  }
  override func mouseUp(with e:NSEvent){
    if trafficModifierClick {
      trafficModifierClick=false;rotating=false
      if let p=studio.draft.cursor {_=studio.trafficShortcut(p,flags:e.modifierFlags.union(.control))}
      return
    }
    if studio.samplingMap || studio.eyeLevelActive {rotating=false;dragStart=nil;return}
    if studio.hubResizing {locate(e);studio.endHubResize();return}
    if !rotating && studio.drawingDistrict && !studio.districtTrail.isEmpty {
      locate(e)
      if let p=studio.draft.cursor {studio.traceDistrict(p)}
      studio.applyDistrict(studio.districtTrail);studio.districtTrail=[];return
    }
    if studio.dragHandle != nil {locate(e);studio.dragHandle=nil;return}
    if !rotating && studio.tool == .terrain {locate(e);studio.endStroke()}
    if let start=dragStart,hypot(e.locationInWindow.x-start.x,e.locationInWindow.y-start.y)>7 {
      locate(e);studio.click()
    }
    dragStart=nil;rotating=false
  }
  override func rightMouseDown(with e:NSEvent){
    if studio.eyeLevelActive {hubRightClick=false;return}
    hubRightClick=(studio.usingHub && studio.hub != nil) || studio.rangeStart != nil || (studio.usingProfile && !studio.alignment.stakes.isEmpty)
    if !hubRightClick {super.rightMouseDown(with:e)}
  }
  override func rightMouseUp(with e:NSEvent){
    if hubRightClick && studio.usingProfile {studio.removeStake()}
    if hubRightClick && studio.rangeStart != nil {studio.cancel()}
    if hubRightClick && studio.usingHub {studio.stepBackHub()}
    hubRightClick=false
  }
  override func rightMouseDragged(with e:NSEvent){
    hubRightClick=false
    if studio.eyeLevelActive {studio.orbitByMouse(dx:Float(e.deltaX),dy:Float(e.deltaY));return}
    studio.leaveVehicle(restore:false)
    studio.gestures.pan=simd_clamp(studio.gestures.pan+V2(Float(e.deltaX),Float(e.deltaY)),V2(repeating:-900),V2(repeating:900))
    locate(e,cameraMoved:true)
  }
  override func otherMouseDragged(with e:NSEvent){studio.orbitByMouse(dx:Float(e.deltaX),dy:Float(e.deltaY));locate(e,cameraMoved:true)}
  private func acceptZoomPhase(_ phase:NSEvent.Phase)->Bool {
    if phase.contains(.began) || phase.contains(.cancelled) {
      studio.gestures.cancelZoom();studio.cameraControls.releaseAnchor()
    }
    return !phase.contains(.cancelled)
  }
  override func scrollWheel(with e:NSEvent){
    // AppKit keeps scrolling after fingers leave the trackpad, sometimes
    // even after Option changes. Never turn that inertia into a new zoom.
    guard e.momentumPhase.isEmpty,acceptZoomPhase(e.phase) else{return}
    if e.modifierFlags.contains(.option){
      studio.cameraControls.releaseAnchor()
      studio.orbitByMouse(dx:Float(e.scrollingDeltaX)*1.6,dy:Float(e.scrollingDeltaY)*1.6,
                          precise:e.hasPreciseScrollingDeltas)
    }
    else{zoom(e,by:-Float(e.scrollingDeltaY)*(e.hasPreciseScrollingDeltas ? 0.008:0.095),wheel:true)}
    locate(e,cameraMoved:true)
  }
  private func zoom(_ e:NSEvent,by amount:Float,wheel:Bool){
    let p=convert(e.locationInWindow,from:nil)
    let point=V2(Float(p.x),Float(isFlipped ? p.y:bounds.height-p.y))
    let precise = !wheel || e.hasPreciseScrollingDeltas
    if precise && (e.phase.contains(.began) || e.phase.contains(.changed)) {
      studio.cameraControls.holdingZoom=true
    }
    studio.queuePointerZoom(amount,point:point,viewport:[Float(bounds.width),Float(bounds.height)],
                            wheel:wheel,precise:precise)
    if e.phase.contains(.ended) {
      studio.cameraControls.holdingZoom=false
      if studio.gestures.zoom==0 {studio.cameraControls.releaseAnchor()}
    }
  }
  override func magnify(with e:NSEvent){
    guard acceptZoomPhase(e.phase) else{return}
    zoom(e,by:-Float(e.magnification),wheel:false);locate(e,cameraMoved:true)
  }
  override func rotate(with e:NSEvent){
    studio.orbitByMouse(dx:Float(e.rotation) * .pi/180/0.005,dy:0,precise:true)
    locate(e,cameraMoved:true)
  }
  override func keyUp(with e:NSEvent){
    if !studio.releaseKey(e.keyCode) {super.keyUp(with:e)}
  }
  override func keyDown(with e:NSEvent){
    guard studio.menuPage==nil else{return}
    if e.keyCode==53 {if !e.isARepeat {endGesture();studio.back()};return}
    if !studio.dispatchKey(e) {super.keyDown(with:e)}
  }
}
struct MetalStage:NSViewRepresentable {
  @ObservedObject var studio:Studio
  func makeNSView(context:Context)->Surface {Surface(studio)}
  func updateNSView(_ nsView:Surface,context:Context){
    guard !studio.isValidation else{return}
    let maxFPS=nsView.window?.screen?.maximumFramesPerSecond ?? NSScreen.main?.maximumFramesPerSecond ?? 60
    let fps=studio.frameLimit==0 ? maxFPS:min(studio.frameLimit,maxFPS)
    if nsView.preferredFramesPerSecond != fps {nsView.preferredFramesPerSecond=fps}
    let hide=studio.menuPage != nil
    if nsView.isPaused != hide {nsView.isPaused=hide}
  }
}
@MainActor
private final class LotOverlayCache {
  private var epoch:UInt64 = .max
  private var revision:UInt64 = .max
  private var lotCount = -1
  private var damaged=[Int]()
  private var block:Boundary?
  private var streetPosition:V2?
  func streetFace(_ point:V2,_ s:Studio)->Boundary? {
    sync(s)
    if let block,block.contains(point) {return block}
    if let previous=streetPosition,distance_squared(point,previous)<4 {return block}
    streetPosition=point
    block=s.built.net.blockBoundary(at:point,land:s.city.land)
    return block
  }
  private var licensedValid=false
  private var licensed=[Int]()
  private var siteID:Int?
  private var cachedSiteIndex:Int?
  private var precinctKey:Precinct?
  private var precinctLots=[Int]()
  private var plantKey:[Use]?
  private var plantLots=[Int]()
  private func sync(_ s:Studio) {
    let count=s.city.town.lots.count
    if epoch != s.modelEpoch || revision != s.revision || lotCount != count {
      epoch=s.modelEpoch;revision=s.revision;lotCount=count
      let lots=s.city.town.lots
      var dmg=[Int]()
      for i in lots.indices where lots[i].damaged {dmg.append(i)}
      damaged=dmg
      licensedValid=false;licensed.removeAll(keepingCapacity:true);block=nil;streetPosition=nil
      siteID=nil;cachedSiteIndex=nil
      precinctKey=nil;precinctLots.removeAll(keepingCapacity:true)
      plantKey=nil;plantLots.removeAll(keepingCapacity:true)
    }
  }
  func damagedIndices(_ s:Studio)->[Int] {sync(s);return damaged}
  func siteIndex(_ s:Studio)->Int? {
    sync(s)
    guard let id=s.siteID else{siteID=nil;cachedSiteIndex=nil;return nil}
    if siteID != id {
      siteID=id
      cachedSiteIndex=s.city.town.lots.firstIndex{$0.id==id}
    }
    return cachedSiteIndex
  }
  func licensedIndices(_ s:Studio)->[Int] {
    sync(s)
    if !licensedValid {
      let lots=s.city.town.lots
      for i in lots.indices where lots[i].license != nil {licensed.append(i)}
      licensedValid=true
    }
    return licensed
  }
  func precinctIndices(_ s:Studio,_ precinct:Precinct)->[Int] {
    sync(s)
    if precinctKey != precinct {
      precinctKey=precinct
      precinctLots.removeAll(keepingCapacity:true)
      let lots=s.city.town.lots
      for i in lots.indices where lots[i].precinct==precinct {precinctLots.append(i)}
    }
    return precinctLots
  }
  func plantIndices(_ s:Studio,_ plants:[Use])->[Int] {
    sync(s)
    if plantKey != plants {
      plantKey=plants
      plantLots.removeAll(keepingCapacity:true)
      let lots=s.city.town.lots
      for i in lots.indices where plants.contains(lots[i].kind) {plantLots.append(i)}
    }
    return plantLots
  }
}
struct Overlay:View {
  @ObservedObject var s:Studio
  @State private var cache=LotOverlayCache()
  init(s:Studio){self.s=s}
  private var active:Bool {
    if s.watch != nil {return false}
    let layer=s.activeLayer
    let pins=(layer != .normal && layer != .congestion && layer != .attainment && layer != .bikeHire && !layer.economic)
    if layer.economic || pins || s.onBikes || s.atPort || s.links {return true}
    if s.waterRole != nil && s.draft.flow != nil {return true}
    if s.tool == .camera {return false}
    // An empty Canvas still observes every camera pose. In plain inspection
    // let Studio changes bring it back when a marker or outline appears.
    if s.inspecting,layer == .normal,!s.panel,!s.engineer.tap,s.movingSite==nil,
       s.siteID==nil,s.trip==nil,!s.showDistrict,!s.planning.show,
       s.draft.cursor==nil,s.draft.preview==nil,s.city.town.setbacks.isEmpty {
      return !cache.damagedIndices(s).isEmpty
    }
    return true
  }
  var body:some View {
    if active {
      OverlayCanvas(owner:self,s:s,projection:s.projection,cache:cache)
    }
  }
}
private struct OverlayCanvas:View {
  let owner:Overlay
  @ObservedObject var s:Studio
  @ObservedObject var projection:MapProjection
  let cache:LotOverlayCache
  var body:some View {
    Canvas{ ctx,size in
      if s.watch != nil {return}
      let draft=s.draft
      let layer=s.activeLayer
      let hasPins=(layer != .normal && layer != .congestion && layer != .attainment && layer != .bikeHire && !layer.economic)
      if s.tool == .road && !layer.economic && !hasPins && !s.onBikes && !s.atPort && !s.links &&
         (s.waterRole == nil || draft.flow == nil) &&
         (draft.preview?.setbacks.after ?? s.city.town.setbacks).isEmpty &&
         s.anchors.isEmpty && draft.cursor == nil && draft.lock == nil &&
         draft.guides.isEmpty && draft.dots.isEmpty && draft.paths.isEmpty &&
         draft.survey.civil.lines.isEmpty && s.mode != .roundabout && !s.usingHub {
        return
      }
      let cam=s.city.rig.camera
      let lens=Projection(camera:cam,size:[Float(size.width),Float(size.height)])
      let terrain=s.built.geometry.floor
      let cyan=Color(red:0.42,green:0.99,blue:0.97)
      let color=s.mode == .erase || draft.problem != nil ? Color.orange:cyan
      func point(_ p:V3)->CGPoint? {
        let q=lens.clip(p)
        if q.w<0.1 {return nil}
        return CGPoint(x:CGFloat(q.x/q.w+1)*size.width/2,y:CGFloat(1-q.y/q.w)*size.height/2)
      }
      func plot(_ p:V2)->V3 {xyz(p,Land.sample(terrain,p)+0.5)}
      func poly(_ points:[V3],_ tint:Color,_ width:CGFloat,_ dash:[CGFloat]=[]) {
        var path=Path(),move=true
        for v in points {
          guard let q=point(v) else{move=true;continue}
          if move {path.move(to:q);move=false}else{path.addLine(to:q)}
        }
        ctx.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round,dash:dash))
      }
      func mark(_ v:V3,_ r:CGFloat,_ tint:Color) {
        if let p=point(v) {
          let box=CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)
          ctx.fill(Path(ellipseIn:box),with:.color(Color.black.opacity(0.58)))
          ctx.stroke(Path(ellipseIn:box),with:.color(tint),lineWidth:1.8)
        }
      }
      if layer.economic {
        if let spot=s.mapPin {mark(plot(spot),11,.white);mark(plot(spot),3,cyan)}
        if s.samplingMap {return}
      }else{
        ServicePins.draw(&ctx,s:s,size:size,project:point)
        if layer.survey,let p=s.mapPin {mark(plot(p),11,.white);mark(plot(p),3,cyan)}
        if s.samplingMap {return}
      }
      if s.onBikes || s.activeLayer == .bikeHire {BikeInk.draw(&ctx,s:s,size:size,project:point)}
      if s.atPort {HarborInk.draw(&ctx,s:s,project:point)}
      if s.tool == .road || s.inspecting {
        let review=draft.preview?.setbacks.after ?? s.city.town.setbacks
        if let changes=draft.preview?.setbacks.moves,!changes.isEmpty {
          let sites=Dictionary(uniqueKeysWithValues:s.city.town.lots.map{($0.id,$0)})
          for shift in changes {
            guard var item=sites[shift.id] else{continue}
            shift.new.install(on:&item)
            let outline=Plot(item).corners
            poly((outline+[outline[0]]).map(plot),cyan,2.1,[4,2])
            poly([plot(shift.old.center),plot(shift.new.center)],cyan,2.6)
            mark(plot(shift.new.center),4.5,cyan)
          }
        }
        if !review.isEmpty {
          for item in s.city.town.lots where review.contains(item.id) {
            let footprint=Plot(item)
            let edge=footprint.corners
            poly((edge+[edge[0]]).map(plot),StudioPalette.amber,2.7,[6,3])
            let pin=xyz(item.center,item.roof(on:s.city.land)+0.9)
            if let xy=point(pin),CGRect(origin:.zero,size:size).contains(xy) {
              mark(pin,8,StudioPalette.amber)
              ctx.draw(Text("!").font(.system(size:11,weight:.heavy)).foregroundColor(.white),at:xy)
            }
          }
        }
      }
      if s.tool == .traffic || s.tool == .manage || s.tool == .survey {
        for crash in s.city.town.accidents ?? [] where !crash.cleared {
          mark(crash.point,8,.orange)
          mark(crash.point,3,.white)
        }
      }
      if s.tool == .traffic && s.fleetPage == .homeDelivery,let line=s.trip {
        poly(line.points,.black.opacity(0.42),6);poly(line.points,StudioPalette.amber,3);poly(line.points,.white,1.3,[4,5])
      }
      if s.tool == .city || s.tool == .manage {
        let damaged=cache.damagedIndices(s)
        let selectedIndex=cache.siteIndex(s)
        let districtVisible=s.showDistrict || s.drawingDistrict
        let colors=(districtVisible || selectedIndex != nil || !damaged.isEmpty) ? s.city.town.districts.indices.map(districtColor):[]
        if districtVisible {owner.districts(&ctx,camera:cam,plot:plot,project:point)}
        if s.tool == .city && (s.planning.show || s.action == .zoneUpgrade || s.onCampus) {
          func boundary(_ ring:[V2],_ color:Color,_ bold:Bool,_ final:Bool=true) {
            let pts=ring.map(plot)
            let corners=pts.compactMap(point)
            if corners.count==pts.count && corners.count>=3 {
              var path=Path();path.addLines(corners);path.closeSubpath()
              ctx.fill(path,with:.color(color.opacity(bold ? 0.25:0.14)))
            }
            poly(pts+(pts.first.map{[$0]} ?? []),color,bold ? 2.5:1.5,final ? []:[4,3])
          }
          if s.onCampus {
            let control=s.campus
            let hue=swatch(control.kind.color)
            for group in s.city.town.estates {
              let shape=group.area.ring
              let focus=control.selected==group.id
              let tone=swatch(group.kind.color)
              if control.tool == .chooseGround {boundary(shape,tone,focus)}
              else if let first=shape.first {poly((shape+[first]).map(plot),tone,focus ? 2.6:1.5,[8,5])}
              if let flights=group.flights,focus,control.tool == .airsidePlan {
                let active=Set(flights.board.flatMap(\.links))
                for line in flights.pavements {
                  let ready=active.contains(line.id)
                  let width:CGFloat=line.kind == .runwayStrip ? 4.2:line.kind.stand ? 1.6:2.36
                  let route=[plot(line.a.plane),plot(line.b.plane)]
                  if cam.range>1700 {
                    poly(route,ready ? (line.kind == .runwayStrip ? .white:accent):.orange,width)
                  }else{
                    poly(route,ready ? accent:.orange,2.4,[6,4])
                    mark(route[0],4,.white);mark(route[1],4,.white)
                  }
                }
                let transfer=s.airportNetwork(group)
                if !transfer.accessible {
                  for (i,p) in transfer.roads.prefix(4).enumerated() {
                    let q=plot(p)
                    mark(q,6,StudioPalette.amber)
                    if let at=point(q) {
                      ctx.draw(Text("\(i+1)").font(.system(size:9,weight:.bold)).foregroundColor(.white),at:at)
                    }
                  }
                }
              }
            }
            if let layout=control.requestedPlan(draft.cursor) {
              let bad=control.pin != nil && control.offer==nil && !s.busy
              let color:Color=bad ? .orange:cyan
              boundary(layout.area.ring,color,true,false)
              for section in layout.segments {
                let runway=section.kind == .runwayStrip
                let guide:Color=runway ? .white:section.kind.freight ? StudioPalette.amber:color
                let line=[plot(section.a),plot(section.b)]
                if runway {poly(line,.black.opacity(0.42),8)}
                poly(line,guide,runway ? 4:section.kind.stand ? 2.6:1.65)
                if runway {poly(line,.black.opacity(0.45),1,[4,5])}
              }
              for (a,b,_) in layout.roads {
                poly([plot(a),plot(b)],StudioPalette.amber,2.45)
                if distance(a,b)>160 {mark(plot(a),5,StudioPalette.amber);mark(plot(b),5,StudioPalette.amber)}
              }
              for deck in layout.viaducts {
                poly(deck.road(id:1){_ in 0}.path.map{plot($0.plane)},.white,2,[6,3])
              }
              for part in layout.modules {boundary(part.plot.corners,part.unit.headhouse ? .white:hue,true)}
              mark(plot(layout.center),5,bad ? .orange:.white)
            }else if control.tool == .chooseGround {
              let shape=control.boundary(toward:draft.cursor)
              if shape.ring.count>=2 {boundary(shape.ring,hue,true,false)}
              for p in control.outline{mark(plot(p),4,hue)}
            }
            for road in draft.building?.accessRoads ?? [] {
              poly(road.path.map{plot($0.plane)},.white,2,[6,3])
            }
            if let path=draft.building?.lot.wing?.approach {
              poly(path,.black.opacity(0.51),7)
              poly(path,hue,4.5);poly(path,.white,1.4,[3,5])
            }
            if control.tool == .airsidePlan,let q=draft.cursor {
              if let proposal=draft.tarmac {boundary(proposal.plot.corners,cyan,true,false)}
              if let a=control.outline.first {poly([plot(a),plot(q)],draft.problem==nil ? cyan:.orange,3)}
              mark(plot(q),6,control.removeStrip ? .red:cyan)
            }
          }
          for region in s.city.town.regions where !s.onCampus {
            boundary(region.outline.ring,swatch(region.base.primary.colour),region.id==s.planning.selected)
          }
          if s.planning.show {
            let maxD=max(450*450,cam.range*cam.range*2.1)
            for i in cache.licensedIndices(s) {
              let lot=s.city.town.lots[i]
              if distance_squared(lot.center,cam.focus.plane)<maxD {
                mark(plot(lot.center),3,swatch(lot.kind.primary.colour))
              }
            }
          }
          if s.action == .zoneUpgrade,let p=draft.cursor {
            let tint=swatch(s.use.primary.colour)
            switch s.planning.method {
            case .zonePolygon:
              boundary(s.planning.outline+[p],tint,true,false)
              for q in s.planning.outline {mark(plot(q),4,.white)}
            case .zoneBrush:boundary(Boundary.disc(at:p,radius:s.radius).ring,tint,true,false)
            case .streetBlock:
              if let outline=cache.streetFace(p,s) {boundary(outline.ring,tint,true)}
              else{mark(plot(p),5,StudioPalette.coral)}
            default:
              if let i=s.city.town.lot(at:p,range:26) {
                let lot=s.city.town.lots[i],v=lot.tangent*(lot.footprint.x/2),u=perp(lot.tangent)*(lot.footprint.y/2),q=lot.center
                boundary([q+v+u,q+v-u,q-v-u,q-v+u],lot.kind.primary==s.use.primary ? tint:.red,true)
              }
            }
          }
        }
        if districtVisible {
          let maxDist=min(1600*1600,max(470*470,cam.range*cam.range*3))
          for lot in s.city.town.lots where lot.id==s.siteID || lot.damaged || distance_squared(lot.center,cam.focus.plane)<maxDist {
            let clr=lot.damaged ? Color.red:colors[lot.district%colors.count]
            let a=lot.tangent*(lot.footprint.x/2),b=perp(lot.tangent)*(lot.footprint.y/2),p=lot.center
            let sides=[p+a+b,p+a-b,p-a-b,p-a+b,p+a+b]
            poly(sides.map(plot),clr,lot.id==s.siteID ? 3:1.4)
          }
        }else if !damaged.isEmpty || selectedIndex != nil {
          let activeSiteID=s.siteID
          func outlineLot(_ lot:Lot) {
            let clr=lot.damaged ? Color.red:colors[lot.district%colors.count]
            let a=lot.tangent*(lot.footprint.x/2),b=perp(lot.tangent)*(lot.footprint.y/2),p=lot.center
            let sides=[p+a+b,p+a-b,p-a-b,p-a+b,p+a+b]
            poly(sides.map(plot),clr,lot.id==activeSiteID ? 3:1.4)
          }
          for i in damaged {outlineLot(s.city.town.lots[i])}
          if let si=selectedIndex,!s.city.town.lots[si].damaged {outlineLot(s.city.town.lots[si])}
        }
        if s.tool == .manage && s.page==1 {
          let system=s.city.town.rapid
          for line in s.city.town.lines {
            if let route=line.route {
              if !s.transit.draw {continue}
              let tint=swatch(line.paint)
              for id in route.links {
                guard let track=system.tracks[abs(id)] else{continue}
                let dark=track.a>0 && system.stations[track.a]?.tier.underground==true
                let path=track.path.map{plot($0.plane)}
                poly(path,.black.opacity(0.66),8)
                poly(path,track.available ? tint:.red,5,dark ? [10,3]:[])
              }
              if let yard=system.yards[route.yard] {
                if let head=system.stations[yard.platform] {poly([plot(head.center.plane),plot(yard.yard.plane)],tint,2,[3,2])}
                mark(plot(yard.yard.plane),5,.yellow)
              }
              for (j,id) in route.stops.enumerated(){
                guard let station=system.stations[id] else{continue}
                let selected=s.transitIndex.map{s.city.town.lines[$0].id==line.id && s.transit.station==j} ?? false
                let p=plot(station.center.plane)
                let circle:CGFloat=selected ? 9:6
                mark(p,circle,station.closed ? .red:.white)
                if selected {
                  for entrance in station.access{mark(plot(entrance),3,tint)}
                  if let q=point(p){
                    let title=station.title ?? ("#"+String(id))
                    let r=CGRect(x:q.x-54,y:q.y-35,width:108,height:20)
                    ctx.fill(Path(roundedRect:r,cornerRadius:6),with:.color(ink))
                    ctx.draw(Text(title).foregroundColor(.white).font(.system(size:12,weight:.semibold)),at:CGPoint(x:q.x,y:q.y-25))
                  }
                }
              }
              for train in line.positions(system,clock:s.city.traffic.simulationTime){
                let start=plot(train.point.plane-train.tangent*14),end=plot(train.point.plane+train.tangent*14)
                poly([start,end],.black.opacity(0.85),7)
                poly([start,end],.white,4)
                mark(end,2.5,tint)
              }
            }else{
              poly(line.stops.map(plot),swatch(line.paint),3)
              for stop in line.stops {mark(plot(stop),5,.white)}
            }
          }
          if s.transit.edit && s.trackEditing{
            let shade=s.transit.problem==nil ? cyan:.orange
            let marks=s.transit.anchors.map{plot($0.point)}
            if let plan=s.transit.proposal{
              for road in plan.accessRoads {poly(road.path.map{plot($0.plane)},.white,2,[6,3])}
              for edge in plan.tracks{poly(edge.path.map{plot($0.plane)},shade,4,[7,3])}
              for site in plan.stations where site.servesHouse && site.design.modern {
                let form=site.plot.corners
                poly((form+[form[0]]).map(plot),shade,2)
                poly([plot(site.center.plane),plot(site.home)],shade,1.5,[3,3])
              }
            }else{poly(marks,shade,3)}
            for item in marks{mark(item,6,shade)}
            if let p=marks.last,let next=draft.cursor{poly([p,plot(next)],shade,2,[6,4])}
          }
          poly(s.stops.map(plot),cyan,3,[5,4])
          for p in s.stops {mark(plot(p),5,cyan)}
        }
        if s.tool == .manage && s.page==7 && s.dispatcher.showRuns,let office=s.city.town.publicWorks {
          for task in office.operations.prefix(460) where task.kind==s.dispatcher.kind {
            let color:Color=task.kind.disaster ? .orange:cyan
            mark(plot(task.goal),4,color)
            if task.truck != nil {mark(plot(task.origin),5,.white)}
          }
        }
        if s.tool == .manage && s.page==6 {
          for gate in s.city.town.gateways ?? [] {
            if let key=gate.railGate,let entry=s.city.town.metro?.stations[key] {mark(entry.center,gate.id==s.merchants.gateway ? 9:6,gate.enabled ? cyan:.orange)}
            if let n=gate.node(s.built.streets) {mark(s.built.streets.nodes[n].xyz,gate.id==s.merchants.gateway ? 9:6,gate.enabled ? cyan:.orange)}
          }
        }
        if s.tool == .manage && s.page==2 {
          for i in cache.precinctIndices(s,s.precinct) {mark(plot(s.city.town.lots[i].center),6,accent)}
        }
        if s.tool == .manage && s.page==4 {
          for link in s.built.streets.routing.links {
            poly([plot(link.entry),plot(link.exit)],cyan,2,[3,5])
          }
          let plants=s.engineer.band.sourceKinds
          for i in cache.plantIndices(s,plants) {
            let lot=s.city.town.lots[i]
            mark(plot(lot.center),7,lot.inService && lot.reliability>0.3 ? cyan:.orange)
          }
        }
        if s.tool == .manage && (s.page==0 || s.page==4),let road=s.city.plan.roads.first(where:{$0.id==s.roadID}) {poly(road.path,cyan,3)}
        if let line=s.trip {poly(line.points,.orange,4);poly(line.points,.white,1.5,[3,5])}
        if let p=draft.cursor {
          if s.tool == .manage && s.page==2, let kind=s.rideTool {
            var found=false
            for i in cache.precinctIndices(s,s.precinct) {
              let site=s.city.town.lots[i]
              guard site.parkRide==nil,let ride=ParkRide.snap(kind,in:site,at:p) else{continue}
              let anchor=ride.anchors(site)
              poly([plot(anchor.entry),plot(anchor.pad)],accent,2.5)
              poly((0...24).map{j in
                let angle=Float(j)*Float.pi/12
                return plot(anchor.pad+V2(cos(angle),sin(angle))*kind.radius)
              },accent,2)
              mark(plot(anchor.pad),4,.white)
              found=true;break
            }
            if !found {mark(plot(p),5,.orange)}
          }else if s.drawingDistrict || (s.tool == .manage && (2...3).contains(s.page)) {
            poly((0...60).map{i in let v=Float(i)*Float.pi/30;return plot(p+V2(cos(v),sin(v))*s.radius)},s.armed || (s.drawingDistrict && s.eraseDistrict) ? .orange:districtColor(s.district),2)
          }else if s.showBuilding {
            if let proposal=draft.building {
              let plot=Plot(proposal.lot)
              let high=proposal.base+0.18
              let outline=plot.corners.map{xyz($0,high)}
              let c=proposal.valid ? accent:Color(red:1,green:0.36,blue:0.25)
              poly(outline+[outline[0]],c,2.5)
              let front=plot.center+plot.z*plot.half.y
              poly([xyz(front-plot.x*2,high),xyz(front+plot.z*1.45,high),xyz(front+plot.x*2,high)],c,3)
            }
          }else{mark(plot(p),5,cyan)}
        }
      }
      if let flow=draft.flow,s.waterRole != nil {owner.waterAnnotations(flow,&ctx,size:size,project:point)}
      if s.tool == .terrain && s.hydraulics.placing {
        for work in s.city.land.devices {
          let focus=s.hydraulics.id==work.id,clr:Color=focus ? .yellow:cyan
          if work.type == .spillway {
            poly([xyz(work.start,work.crest),xyz(work.end,work.crest)],clr,3)
            poly([plot(work.forebay),plot(work.tailrace)],.white,1.5,[4,3])
          }
          mark(plot(work.midpoint),focus ? 8:5,clr)
        }
        if let a=s.stroke,let b=draft.cursor,s.hydraulics.type == .spillway {
          poly([xyz(a,s.hydraulics.crest),xyz(b,s.hydraulics.crest)],cyan,4)
          let d=perp(unit(b-a))*(s.radius+12),mid=(a+b)/2
          poly([plot(mid+d),plot(mid-d)],.white,1.7,[3,4])
          mark(plot(mid+d),6,accent);mark(plot(mid-d),6,.orange)
        }
      }
      if s.tool == .traffic && s.fleetPage == .vehiclePool,let lot=s.customFleetSite {
        let a=lot.tangent*(lot.footprint.x/2),b=perp(lot.tangent)*(lot.footprint.y/2),p=lot.center
        let v=[p+a+b,p+a-b,p-a-b,p-a+b,p+a+b]
        poly(v.map(plot),s.duty.color,2.3)
        mark(xyz(p,lot.roof(on:s.city.land)+1.2),6,s.duty.color)
      }
      if s.pickingSection {
        if !s.choosingRights && !s.choosingSpeeds && !s.choosingParking,let part=s.rightSection {
          poly(part.limits.line(part.axis),.orange,5)
          for m in [part.limits.from,part.limits.to] {mark(part.axis.point(m),6,.orange)}
          for gap in part.road.openings ?? [] {mark(part.axis.point(gap.station),5,.white)}
        }
        if draft.workRanges?.first != s.rightSection?.limits {
          for path in draft.paths {poly(path,.white.opacity(0.85),4,[9,5])}
          for p in draft.dots {mark(p,5,.white)}
        }
      }else if s.tool == .traffic && s.fleetPage == .controlRoom {
        for node in s.built.net.junctions {
          if point(node.center) != nil {
            let linked=s.director.page == .phasing && s.director.signalGroup.contains(node.detectorKey)
            if linked {mark(node.center,11,StudioPalette.amber)}
            mark(node.center,node.center==s.director.center ? 8:4,node.center==s.director.center ? accent:.white.opacity(0.67))
          }
        }
        if let node=s.signalNode {
          for link in node.links {
            let active=link.from==s.director.source
            poly(link.points,active ? cyan:.white.opacity(0.38),active ? 3:1,active ? []:[3,6])
          }
          for p in node.inputs {mark(node.port(p),p==s.director.source ? 6:3,p==s.director.source ? .yellow:accent)}
          if let src=s.director.source {for target in node.choices(src) {mark(node.port(target),4,cyan)}}
        }else if let road=s.selectedRoad {
          let line=s.built.net.fitted(road)
          poly(line,cyan,2.5)
          if let edit=s.director.stack {
            let network=s.draft.preview?.candidate ?? s.city.plan
            for branch in network.roads {
              guard let link=branch.connector,edit.shows(branch) else{continue}
              poly(branch.path,link.climbing ? .mint:.orange,3)
              mark(branch.path[0],5,.white)
              mark(branch.path.last!,6,link.climbing ? .mint:.orange)
              if let host=s.director.pickRampHost,let q=draft.cursor,let r=network.roads.first(where:{$0.id==host}) {
                let axis=Chainage(r.path),m=axis.closest(q)
                let anchor=axis.point(m)
                mark(anchor,9,.yellow)
                let d=xyz(axis.normal(m)*(r.section.half+3),0)
                poly([anchor-d,anchor+d],.yellow,2,[4,4])
              }
            }
          }
          if road.openings != nil || s.director.turnSlot != nil {
            let rule=Chainage(line)
            for m in road.openings ?? [] where m.id != s.director.turnSlot?.id {
              mark(rule.point(m.station),6,.white)
            }
            if var m=s.director.turnSlot {
              if s.director.locating,let p=draft.cursor {
                let pos=rule.closest(p)
                if distance(rule.point(pos).plane,p)<road.section.half+16 {m.station=pos}
              }
              let valid=(try? road.validateOpening(m,s.built.net)) != nil
              let tone=valid ? StudioPalette.aqua:StudioPalette.coral
              let q=rule.point(m.station)
              mark(q,8,tone)
              for dir:Float in [-1,1] {
                let at=m.station+m.width*0.5*dir
                let p=rule.point(at),n=xyz(rule.normal(at)*road.section.half,0)
                poly([p-n,p+n],tone,2,[4,3])
              }
              if let site=road.borrowSite(m,net:s.built.net,axis:rule) {
                mark(site.origin+xyz(site.forward*site.length+site.shift,0.18),5,StudioPalette.amber)
              }
              if let node=Junction.atDivider(road,axis:rule,opening:m,terminal:nil){
                for link in node.links where node.turn(link) == .turnAround {
                  if let p=link.points.first {mark(p,4,tone)}
                  if let p=link.points.last {mark(p,4,tone)}
                }
              }
            }
          }
        }
      }
      if s.tool == .workshop {
        DetailPreview.draw(s,plot:plot,mark:mark,poly:poly)
        if s.craft == .sculpt,let p=s.focusPoint {
          mark(plot(p),6,.orange);poly([plot(p),plot(p+s.delta)+V3(0,s.rise,0)],.orange,2)
          if let r=s.selectedRoad {poly(r.path,cyan,2)}
        }
      }
      if s.links {
        for node in s.built.net.junctions {
          for link in node.links {poly(link.points,cyan.opacity(0.88),1.6)}
          mark(node.center,4,.white)
        }
        for item in s.built.net.piers {mark(item.top,4,.orange)}
        for item in s.built.net.unsupported {mark(item,7,.red)}
      }
      if s.usingHub {
        InterchangeInk.draw(&ctx,s:s,project:point,plot:plot)
      }else if s.usingProfile {
        for path in draft.paths {poly(path,.black.opacity(0.72),6);poly(path,color,2.5)}
        for (form,path) in draft.survey.civil.lines {
          poly(path,form == .tunnel ? .purple:StudioPalette.amber,3.5,form == .tunnel ? [7,4]:[])
        }
        let stakes=s.alignment.stakes
        for (i,stake) in (stakes+(s.dragHandle==nil ? draft.stake.map{[$0]} ?? []:[])).enumerated() {
          let p=stake.point,ground=plot(p.plane)
          let tint=stake.host != nil ? cyan:(i==s.selectedStake ? StudioPalette.amber:Color.white)
          if abs(p.y-ground.y)>1 {poly([ground,p],.white.opacity(0.85),1.2,[3,2]);mark(ground,2.5,.white)}
          guard let q=point(p) else{continue}
          mark(p,i==s.selectedStake ? 10:8,tint);mark(p,4,ink)
          let text=String(format:"%d  %.1f m",i+1,p.y)
          let rect=CGRect(x:q.x-36,y:q.y-34,width:72,height:19)
          ctx.fill(Path(roundedRect:rect,cornerRadius:6),with:.color(ink.opacity(0.9)))
          ctx.draw(Text(text).font(.system(size:11,weight:.medium,design:.monospaced)).foregroundColor(tint),at:CGPoint(x:q.x,y:q.y-24))
        }
      }else if s.usingRange {
        let tint=s.mode == .erase || draft.problem != nil ? StudioPalette.coral:StudioPalette.amber
        for p in draft.paths {
          poly(p,.black.opacity(0.68),8)
          poly(p,tint,4.2)
          if let a=p.first,let b=p.last {mark(a,5,tint);mark(b,5,tint)}
        }
        for p in draft.dots {mark(p,3.6,.white.opacity(0.91))}
        if let a=s.rangeStart {mark(a.point,8,cyan);mark(a.point,4,.white)}
        if let b=draft.workMark {mark(b.point,b.snapped ? 9:6,b.snapped ? cyan:tint);mark(b.point,3,.white)}
      }else if s.tool == .road {
        let level=s.cursorLevel(draft)
        let tip=draft.cursor.map{p -> V3 in
          guard s.mode.usesRoadLevels else{return plot(p)}
          if let i=s.dragHandle {return s.anchorPosition(i,p)}
          if let end=draft.paths.last?.last,distance(end.plane,p)<0.1 {return end}
          return xyz(p,level.height(p,s.section,s.city.land))
        }
        let placed=s.anchors.enumerated().map{s.anchorPosition($0.offset,$0.element)}
        if s.guides {
          if (s.mode == .arc || s.mode == .spline) && !s.anchors.isEmpty {
            let controls=placed+(s.dragHandle==nil ? tip.map{[$0]} ?? []:[])
            poly(controls,Color.white.opacity(0.66),1,[2,5])
          }
          for line in draft.guides {poly(line.map(plot),.white,1.3,[6,5])}
          for node in s.built.net.junctions where s.mode == .roundabout {mark(node.center,6,.yellow)}
        }
        if s.guides {
          for q in draft.dots {mark(q,3.3,.white.opacity(0.8))}
        }
        if s.mode != .roundabout && (s.guides || draft.preview==nil) {
          for line in draft.paths {poly(line,color.opacity(0.82),draft.preview==nil ? 2.5:1,[6,5])}
        }
        if s.guides && !draft.awaitingPreview {
          for (form,points) in draft.survey.civil.lines {
            let ink=form == .bridge ? cyan:StudioPalette.amber
            poly(points,.black.opacity(0.61),5.5)
            poly(points,ink,2.6,form == .tunnel ? [7,4]:[])
            if let first=points.first,let last=points.last {mark(first,4,ink);mark(last,4,ink)}
          }
        }
        for (i,anchor) in placed.enumerated() {mark(anchor,s.dragHandle==i ? 9:5,.white)}
        if let tip,s.mode.usesRoadLevels {
          let ground=xyz(tip.plane,s.city.land.h(tip.plane)+0.32)
          if abs(tip.y-ground.y)>0.3 {
            poly([ground,tip],color,1.5,[3,3]);mark(ground,3,.white)
          }
        }
        if let tip,let xy=point(tip),s.mode != .roundabout,
           draft.survey.meters>0 || (s.mode.usesRoadLevels && (level.offset != 0 || !placed.isEmpty)) {
          var label=draft.survey.meters>0 ? String(format:"%.1f m  ·  %.1f%%",draft.survey.meters,draft.survey.grade):""
          if s.mode.usesRoadLevels {
            let height=tip.y-s.city.land.h(tip.plane)-0.32
            let rise=abs(height)<0.05 ? "0.0 m":String(format:"%+.1f m",height)
            label=label.isEmpty ? rise:rise+"  ·  "+label
          }
          let column:CGFloat=s.panel ? min(378,size.width*0.38):14
          let laneRight=size.width - (xy.y<558 ? 229:16)
          let title=ctx.resolve(Text(label).font(.system(size:12,weight:.medium,design:.monospaced)).foregroundColor(color))
          let width=title.measure(in:size).width+22,margin=width/2+8
          let at=CGPoint(x:min(laneRight-margin,max(column+margin,xy.x)),y:min(size.height-182,max(112,xy.y-36)))
          ctx.fill(Path(roundedRect:CGRect(x:at.x-width/2,y:at.y-13,width:width,height:26),cornerRadius:8),with:.color(ink.opacity(0.92)))
          ctx.draw(title,at:at)
          let civil=draft.survey.civil
          if civil.present && !draft.awaitingPreview {
            var rows=[(String,Color)]()
            if civil.bridgeMeters>0 {
              let gap=civil.waterClearance.isFinite ? "   ·   "+s.text("soffit")+String(format:" %.1f m",civil.waterClearance):""
              rows.append((s.text(s.section.profile == .automatic ? "autoSpan":"bridge")+" \(Int(civil.bridgeMeters.rounded())) m"+gap,cyan))
            }
            if let main=civil.openings.max(by:{$0.width<$1.width}){
              rows.append((s.text(main.form.rawValue)+String(format:" %.0f m  ·  ",main.width)+s.text("mainHeight")+String(format:" %.1f m",main.designGap),cyan))
              rows.append((s.text("mainWaterWidth")+String(format:" %.1f m  ·  ",main.clearWidth)+s.text("permanentPassage"),cyan))
            }
            if civil.tunnelMeters>0 {
              let gap="   ·   "+s.text("boreCover")+String(format:" %.1f m",civil.cover)
              rows.append((s.text(s.section.profile == .automatic ? "autoBore":"tunnel")+" \(Int(civil.tunnelMeters.rounded())) m"+gap,StudioPalette.amber))
            }
            for (k,row) in rows.enumerated() {
              let text=ctx.resolve(Text(row.0).font(.system(size:12,weight:.semibold)).foregroundColor(row.1))
              let w=text.measure(in:size).width+24
              let dir:CGFloat=at.y>90+CGFloat(rows.count)*28 ? -1:1
              let pos=CGPoint(x:min(laneRight-w/2,max(column+w/2,at.x)),y:at.y+dir*CGFloat(30+k*28))
              ctx.fill(Path(roundedRect:CGRect(x:pos.x-w/2,y:pos.y-12,width:w,height:24),cornerRadius:7),with:.color(ink.opacity(0.94)))
              ctx.draw(text,at:pos)
            }
          }
        }
        if let lock=draft.lock {
          mark(lock.point,10,color);mark(lock.point,3,.white)
          if let q=point(lock.point),let cursor=s.cursorScreen {
            var lead=Path()
            lead.move(to:CGPoint(x:CGFloat(cursor.x),y:CGFloat(cursor.y)));lead.addLine(to:q)
            ctx.stroke(lead,with:.color(color),style:StrokeStyle(lineWidth:1,dash:[2,2]))
          }
          if let tip,abs(tip.y-lock.point.y)>0.3 {mark(tip,6,color)}
        }else if let tip {mark(tip,draft.active.isEmpty ? 4:7,color)}
      }else if s.tool == .terrain,let p=draft.cursor {
        let points=(0...80).map{i in
          let a=Float(i)*Float.pi/40
          return plot(p+V2(cos(a),sin(a))*s.radius)
        }
        poly(points,.black.opacity(0.42),3.5);poly(points,cyan,1.8)
        if let a=s.stroke {poly([plot(a),plot(p)],cyan,2,[6,4])}
      }
    }.allowsHitTesting(false)
  }
}
extension Verification {
  @MainActor static func controls(_ panel:NSView)->CGImage? {
    panel.layoutSubtreeIfNeeded()
    guard let image=panel.bitmapImageRepForCachingDisplay(in:panel.bounds) else{return nil}
    panel.cacheDisplay(in:panel.bounds,to:image)
    return image.cgImage
  }
}
