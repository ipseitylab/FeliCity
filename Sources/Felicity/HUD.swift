import SwiftUI
import simd

let accent=StudioPalette.aqua
let ink=StudioPalette.background
let dim=swatch(0xACBFCD)
private let sand=Color(red:1,green:0.79,blue:0.49)
extension View {
  func hud(_ radius:CGFloat=16)->some View {
    cockpit(radius)
  }
}
struct Press:ButtonStyle {
  let selected:Bool
  func makeBody(configuration:Configuration)->some View {
    configuration.label.foregroundStyle(selected ? ink:.white)
      .background(selected ? accent:(configuration.isPressed ? .white.opacity(0.22):.white.opacity(0.065)),in:RoundedRectangle(cornerRadius:8))
      .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.72:1)
  }
}
struct HUD:View {
  @ObservedObject var s:Studio
  let icons:[DrawMode:String]=[.straight:"line.diagonal",.arc:"point.topleft.down.to.point.bottomright.curvepath",.spline:"scribble",.parallel:"road.lanes",.grid:"square.grid.3x3",.roundabout:"arrow.triangle.2.circlepath",.ramp:"arrow.triangle.branch",.replace:"arrow.up.square",.erase:"eraser",.adaptiveHub:"road.lanes.curved.right",.engineered:"point.topleft.down.to.point.bottomright.curvepath"]
  func t(_ key:String)->String{s.text(key)}
  func value(_ num:Float,_ places:Int=1)->String {num.isFinite ? String(format:"%.*f",places,num):"—"}
  func icon(_ key:String,_ sf:String,on:Bool=false,_ action:@escaping ()->Void)->some View {
    Button(action:action){Image(systemName:sf).frame(width:30,height:30)}
      .buttonStyle(Press(selected:on)).help(t(key)).accessibilityLabel(t(key))
  }
  func title(_ key:String,_ sf:String)->some View {
    HStack(spacing:8){
      Image(systemName:sf).foregroundStyle(accent).frame(width:18)
      Text(t(key)).font(.system(size:14,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
      Spacer(minLength:0)
    }
  }
  func caption(_ key:String)->some View {
    Text(t(key)).font(.system(size:11,weight:.semibold)).foregroundStyle(dim)
  }
  func chip(_ name:String,_ on:Bool,_ action:@escaping ()->Void)->some View {
    chipButton(t(name),on,action)
  }
  // Each grid cell needs the current label and selection as values. The
  // Studio reference alone stays the same across tool and language changes.
  func optionChips<T:Hashable & RawRepresentable>(_ items:[T],selected:T,
      key:(T)->String = {$0.rawValue},action:@escaping (T)->Void)->some View where T.RawValue==String {
    let options=items.map{(item:$0,label:t(key($0)))}
    return ForEach(options,id:\.item){option in
      let on=selected==option.item
      chipButton(option.label,on){action(option.item)}
        .accessibilityAddTraits(on ? .isSelected:[])
    }
  }
  private func chipButton(_ label:String,_ on:Bool,_ action:@escaping ()->Void)->some View {
    Button(action:action){
      Text(label).font(.system(size:11.5,weight:.medium)).lineLimit(nil).multilineTextAlignment(.center)
        .fixedSize(horizontal:false,vertical:true).padding(.horizontal,5).padding(.vertical,2)
        .frame(maxWidth:.infinity,minHeight:30)
    }.buttonStyle(Press(selected:on))
  }
  func row(_ name:String,_ val:String,_ tone:Color = .white)->some View {
    PanelValue(title:t(name),value:val,tone:tone)
  }
  func slider(_ key:String,_ binding:Binding<Float>,_ bounds:ClosedRange<Float>,_ increment:Float,_ suffix:String=" m")->some View {
    VStack(spacing:3){
      row(key,value(binding.wrappedValue,increment>=1 ? 0:1)+suffix)
      StepSlider(value:binding,bounds:bounds,step:increment)
    }
  }
  func feature(_ name:String,_ b:Binding<Bool>)->some View {
    Toggle(t(name),isOn:b).toggleStyle(.checkbox).controlSize(.small).tint(accent).font(.system(size:12,weight:.medium))
  }
  var terrain:some View {
    VStack(alignment:.leading,spacing:11){
      HStack(spacing:5){
        chip("sculpt",!s.hydraulics.placing && !s.ground.active){s.hydraulics.placing=false;s.ground.active=false}
        chip("paintGround",s.ground.active && !s.hydraulics.placing){s.hydraulics.placing=false;s.ground.active=true}
        chip("hydraulicControls",s.hydraulics.placing){s.hydraulics.placing=true;s.ground.active=false}
      }
      if s.hydraulics.placing {hydraulicPanel}
      else if s.ground.active {surfacePanel}
      else {
        VStack(spacing:5){
          brushRow([.raise,.lower])
          brushRow([.level,.slope,.soften])
          brushRow([.flood,.drain])
        }
        slider("radius",$s.radius,5...160,1)
        if [.raise,.lower,.flood,.drain].contains(s.brush){slider("strength",$s.strength,0.5...20,0.5)}
        Divider()
        PanelRows {
          row("surface",String(Int(s.info.volume))+" m³")
          row("latency",String(s.info.steps))
        }
        Text(t("paint")).foregroundStyle(dim)
      }
    }
  }
  private func brushRow(_ brushes:[Brush])->some View {
    HStack(spacing:5){
      optionChips(brushes,selected:s.brush){s.brush=$0}
    }
  }
  var cameras:some View {CameraPanel(s:s)}
  var renderControl:some View {
    HStack{
      caption("upscale");Spacer()
      Picker("",selection:$s.scaler){
        ForEach(Upscale.allCases,id:\.self){m in Text(t(m.rawValue)).tag(m)}
      }.labelsHidden().frame(width:148,alignment:.trailing)
    }
  }
  var telemetry:some View{
    let n=s.built.net
    return VStack(alignment:.leading,spacing:11){
      Text(s.renderer.device.name).font(.title3.weight(.semibold)).foregroundStyle(accent)
      renderControl
      PanelRows {
        row("fps",String(s.info.fps));row("frame",String(format:"%.2f ms",s.info.gpu))
        row("memory","\(s.info.allocated) MiB");row("peak","\(s.info.peak) MiB")
        row("history",String(format:"%.2f MiB",Double(s.history.bytes)/1048576))
        row("batches","\(s.info.commands) / \(s.built.geometry.batches.count)")
        row("pressure",t(s.info.pressure),s.low ? .orange:accent)
      }
      Divider()
      title("survey","point.3.connected.trianglepath.dotted")
      PanelRows {
        row("roads",String(s.city.plan.roads.count));row("junctions",String(n.junctions.count))
        row("connectors",String(n.junctions.reduce(0){$0+$1.links.count}))
        row("piers",String(n.piers.count));row("moved",String(n.piers.filter{$0.shift>0.02}.count))
        row("unsupported",String(n.unsupported.count),n.unsupported.isEmpty ? accent:sand)
        row("wall",value(s.built.geometry.wallLength,0)+" m")
        row("quay",value(s.built.geometry.quayLength,0)+" m")
        row("fill",value(s.built.geometry.fillLength,0)+" m")
        row("surface",String(Int(s.info.volume))+" m³")
      }
      feature("links",$s.links)
    }
  }
  private var constructing:Bool {s.panel && s.tool == .city && s.action == .site}
  private func panelWidth(_ w:CGFloat)->CGFloat {
    switch s.tool {
    case .city,.manage,.traffic:return w<1190 ? 339:w>=1550 ? 378:362
    default:return w<1190 ? 318:340
    }
  }
  private var mapCards:some View {
    VStack(alignment:.trailing,spacing:10){
      if s.emergencyRadio,s.city.town.market.alert != nil,let notice=s.bulletin {
        Button{
          if let event=s.city.town.market.alert {s.jumpTo(event.point,range:max(240,event.reach*3))}
          s.changeManagement(3)
        }label:{
          Label(notice.transcript,systemImage:"exclamationmark.triangle.fill")
            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
            .padding(12).frame(width:248).hud(14).foregroundStyle(.orange)
        }.buttonStyle(.plain)
      }
      if s.showInformation || s.activeLayer != .normal {LayerPicker(s:s).id("layerLegend")}
      if let track=s.watch {WatchCard(s:s,track:track)}
      if s.panel && s.tool == .traffic && s.fleetPage == .controlRoom,let node=s.signalNode {
        SignalDiagram(s:s,node:node)
      }
      if s.panel && s.tool == .road {SnapPanel(s:s)}
    }
  }
  private var mapTools:some View {
    VStack(alignment:.trailing,spacing:10){
      MapButtons(s:s)
      ScrollViewReader{reader in
        PanelScroll(tint:s.activity.tint,floating:true) {mapCards}
          .onChange(of:s.activeLayer){_,layer in
            if layer != .normal {reader.scrollTo("layerLegend",anchor:.top)}
          }
      }.fixedSize(horizontal:true,vertical:false)
    }
  }
  private func toolLayers(_ size:CGSize)->some View {
    let side=s.panel && !constructing
    let width=size.width-28
    let left=side ? panelWidth(size.width):0
    let inset=side ? left+10:0
    let custom=side && s.tool == .road && s.section.custom && s.builder
    // Centre the readout on the map when possible. In a narrow window
    // use the space beside the inspector, keeping its controls clear.
    let readout=min(635,width-inset)
    let balance=min(inset,width-inset-readout)
    return VStack(spacing:10){
      GameBar(s:s,width:width)
      HStack(alignment:.top,spacing:10) {
        if side {ToolSheet(s:s,width:left)}
        VStack(spacing:10) {
          HStack(alignment:.top,spacing:0) {
            if custom {SectionEditor(s:s)}
            Spacer(minLength:custom ? 10:0)
            mapTools
          }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing)
          if !custom || size.height>=865 {
            BuildReadout(s:s,limit:readout).padding(.trailing,balance)
              .fixedSize(horizontal:false,vertical:true)
          }
          if constructing {
            ConstructionTray(s:s,width:min(1155,width),compact:size.height<812)
              .fixedSize(horizontal:false,vertical:true)
          }
        }
      }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
      GameDock(s:s,width:width)
    }.padding(.horizontal,14).padding(.vertical,13)
  }
  var body:some View{
    GeometryReader{geo in
      ZStack {
        MetalStage(studio:s)
          .allowsHitTesting(s.menuPage==nil && s.desk==nil).accessibilityHidden(s.menuPage != nil || s.desk != nil)
        if let page=s.menuPage {
          GameMenu(s:s,page:page)
            .environment(\.layoutDirection,s.words.active(s.chinese).direction == .rtl ? .rightToLeft:.leftToRight)
            .transition(.opacity)
        }else{
          if s.eyeLevelActive && (s.tool != .camera || !s.panel) {
            WalkStrip(s:s)
          }else{
          Overlay(s:s)
          if s.choosingRights || s.choosingSpeeds || s.choosingParking {PermissionOverlay(s:s,projection:s.projection,size:geo.size,left:panelWidth(geo.size.width)+27)}
          toolLayers(geo.size)
            .environment(\.layoutDirection,s.words.active(s.chinese).direction == .rtl ? .rightToLeft:.leftToRight)
          }
          if s.showAtlas {Atlas(s:s)}
          if let item=s.exhibit {ModelBrowser(s:s,subject:item,screen:geo.size)}
          if let book=s.optionBook {
            ChoiceBrowser(s:s,book:book,size:geo.size).id(book.id).zIndex(10)
          }
        }
        if s.showMaps {MapStudio(s:s).zIndex(11)}
        if let desk=s.desk {
          CityOverview(s:s,desk:desk,size:geo.size)
            .environment(\.layoutDirection,s.words.active(s.chinese).direction == .rtl ? .rightToLeft:.leftToRight)
            .zIndex(12)
        }
      }.frame(width:geo.size.width,height:geo.size.height)
        .modifier(HUDGlassHost(glass:s.renderer.hudGlass,size:geo.size,playing:s.menuPage==nil))
        .disabled(s.loadingContent)
        .allowsHitTesting(!s.loadingContent)
        .accessibilityHidden(s.loadingContent)
        .overlay {if s.loadingContent {ContentProgress(s:s)}}
    }
    .font(.system(size:12)).foregroundStyle(StudioPalette.paper).preferredColorScheme(.dark)
    .frame(minWidth:1010,minHeight:700)
    .environment(\.locale,s.activeLocale)
    .onChange(of:s.preferences){_,updated in
      if s.usesPlayerSettings {updated.store(.standard)}
    }
    .task(id:s.words.source){await s.watchLanguage(s.words.source)}
  }
}
