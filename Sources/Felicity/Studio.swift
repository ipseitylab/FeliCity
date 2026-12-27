import AppKit
import FelicityContracts
import MetalKit
import SwiftUI
import UniformTypeIdentifiers

enum Tool:String,CaseIterable {case road,city,manage,traffic,terrain,workshop,camera,survey}
struct BuiltWorld:Sendable {
  var net:Network
  var geometry:Geometry {
    didSet {
      if !geometry.roadside.borrowPosts.isEmpty && geometry.roadside.borrowControls.isEmpty {
        geometry.roadside.bindBorrowing(streets.lanes)
      }
    }
  }
  var streets:StreetGraph
  init(network:Network,geometry:Geometry,streets:StreetGraph){
    net=network;self.geometry=geometry;self.streets=streets
    self.geometry.roadside.bindBorrowing(streets.lanes)
  }
  init(network:Network,geometry:Geometry,plan:Plan){self.init(network:network,geometry:geometry,streets:StreetGraph(plan,network))}
  init(_ city:City,network:Network?=nil)throws {
    net=try network ?? Network(city.plan,land:city.land)
    geometry=try Geometry(city,net:net);streets=StreetGraph(city.plan,net)
    geometry.roadside.bindBorrowing(streets.lanes)
  }
}
struct Diagnostics {
  var fps=0,steps=0,commands=0,allocated=0,peak=0
  var gpu:Double=0,volume:Double=0
  var pressure="normal"
}
struct Draft {
  var preview:Preview?
  var building:BuildingProposal?
  var tarmac:Airside?
  var marine:HarborPreview?
  var bicycle:HireBay?
  var awaitingPreview=false
  var lock:Lock?
  var dots=[V3]()
  var cursor:V2?
  var guides=[[V2]]()
  var active=[Snap]()
  var paths=[[V3]]()
  var survey=Survey()
  var problem:String?
  var flow:FlowGuide?
  var workRanges:[RoadRange]?
  var workMark:RoadMark?
  var profileProposal:EngineeredRoute?
  var stake:SurveyStake?
}
@MainActor
final class Studio:ObservableObject {
  var words:Words
  let renderer:Renderer
  let solver:Solver
  let worker:SimulationWorker
  var latestTiming=PassTimes()
  var lastWorkerMS:Double=0
  var skippedEpochs=0
  var completedHours=0
  // Timestamp user edits. Camera moves are merged independently at publication.
  var city:City {
    didSet {if !updatingView {modelEpoch &+= 1}}
  }
  var modelEpoch:UInt64=0
  var timeSteps=FrameSchedule()
  var playback=PlaybackClock()
  var routePreparation:Task<Void,Never>?
  var updatingView=false
  var cameraInput=CameraInput()
  var cameraControls=CameraControls()
  var cameraCadence=CameraCadence(),gestures=CameraGestures()
  let projection=MapProjection()
  var lastCameraPick=0.0
  var coalescePreview=false
  var built:BuiltWorld
  var history=History()
  var revision:UInt64=1,waterRevision:UInt64=1
  var watch:VehicleWatch?
  @Published var showAtlas=false
  @Published var sampleMap=false
  @Published var mapPin:V2?
  @Published var information:ServiceLayer = .normal {didSet{version &+= 1}}
  @Published var showInformation=false
  @Published var hiddenSuggestion=false {didSet{version &+= 1}}
  @Published var menuPage:MenuPage?
  @Published var showCityTours=false
  @Published var settingsTab=0 {didSet {if oldValue != settingsTab {listen(for:nil)}}}
  @Published var guidePage:GuidePage = .district
  @Published var bindings=KeyBindings()
  @Published var listeningKey:GameKey?
  @Published var keyConflict:KeyStroke?
  @Published var reservedWarning=false
  var heldKeys=[UInt16:UInt16]()
  var aerialReturn:Camera?
  @Published var previewAssetID:String?
  var checkedPreview:String?
  var packLibrary = PackLibrary.shared
  @Published var recentSaves=[SavedCity]()
  @Published var explorationSaves=[SavedCity]()
  @Published var discoveringSaves=false
  var saveListRevision:UInt64=0
  var savedProgress=SaveProgress()
  @Published var frameLimit=0
  @Published var autosaveMinutes=3
  @Published var reduceMotion=false
  var hasSession=true
  var usesPlayerSettings=false
  var pendingMap:MapProject?
  @Published var showMaps=false {didSet{if !showMaps {pendingMap=nil}}}
  @Published var atlasPoint=V2.zero
  @Published var chinese=true
  #if FELICITY_PLAYER
  let trialLaunch=false
  #else
  let trialLaunch=CommandLine.arguments.dropFirst().first=="--playtest"
  #endif
  var generatedExample:GeneratedExample? {city.generatedExample}
  var resumedTrial=false
  @Published var example:PlayableCity?
  var retainsExampleViews=false
  var notedTrial=false
  @Published var tool:Tool = .road
  @Published var mode:DrawMode = .straight
  @Published var builder=false
  @Published var roadTab=0
  @Published var followProfile=false
  @Published var section=Section() {didSet {refreshNeeded=true}}
  @Published var hydraulics=HydraulicsSelection()
  @Published var ground=GroundSelection() {didSet{version &+= 1}}
  @Published var brush:Brush = .raise
  @Published var radius:Float=30 {didSet {refreshNeeded=true}}; @Published var strength:Float=2; @Published var gap:Float=36 {didSet {refreshNeeded=true}}; @Published var angle:Float=0 {didSet {refreshNeeded=true}}
  @Published var grid=3 {didSet {refreshNeeded=true}}
  @Published var step:Float=3
  var elevationHold:ElevationHold?
  var anchorLevels=[RoadLevel]()
  @Published var snaps:Set<Snap>=[.node,.extensionLine] {didSet {refreshNeeded=true}}
  @Published var guides=true; @Published var links=false; @Published var panel=true
  @Published var info=Diagnostics()
  @Published var draft=Draft()
  @Published var editExtent:EditExtent = .nodeSection
  @Published var roadLevel:PickLevel = .visibleRoad
  @Published var alignment=EngineeredRoute()
  @Published var selectedStake:Int?
  @Published var gradeInput=GradeInput()
  @Published var rightBay:RightBay?
  @Published var rangeStart:RoadMark?
  @Published var keepProfile=true
  @Published var hub:InterchangeDraft?
  var nextHubPreset:EditorPreset?
  @Published var proposedRules:EditorPreset?
  @Published var hubAdding=false
  var hubHistory=[InterchangeDraft]()
  var hubResizing=false
  @Published var anchors=[V2]()
  var contentTask:Task<Void,Never>?
  var busyMessage="busy"
  @Published var busy=false {
    didSet {
      if !busy {busyMessage="busy"}
      if oldValue != busy {playback.rebase(at:CACurrentMediaTime())}
    }
  }
  @Published var saving=false
  @Published var paused=false {
    didSet {if oldValue != paused {playback.rebase(at:CACurrentMediaTime())}}
  }
  @Published var message=""
  @Published var scaler:Upscale = .temporal
  @Published var speed:Float=1 {
    didSet {
      guard oldValue != speed else{return}
      if simulationRunning {playback.sample(at:CACurrentMediaTime(),speed:presentationSpeed(oldValue))}
      timeSteps.retime(from:oldValue,to:speed)
    }
  }
  @Published var sun:Float=0.78
  @Published var low=false
  @Published var fov:Float=47 {didSet{viewRig.camera.fov=fov}}
  @Published var cameraMode:CameraMode = .orbit
  @Published var marks=[Camera]()
  @Published var cameraPage=0
  @Published var canUndo=false; @Published var canRedo=false
  @Published var version=0
  @Published var director=TrafficSelection()
  @Published var engineer=EngineerSelection()
  @Published var merchants=TradeSelection()
  @Published var dispatcher=DispatcherSelection()
  @Published var detailing=DetailingOptions()
  @Published var craft:Craft = .sculpt
  @Published var detail:Detail = .tree
  @Published var nodeLane=0
  @Published var meshID=0
  @Published var modelOrigin:ModelOrigin?
  @Published var designColor=0
  @Published var scale:Float=1
  @Published var shift:Float=0
  @Published var depth:Float=0
  @Published var rise:Float=0
  @Published var rotation:Float=0
  @Published var overrideCollision=false
  @Published var blueprint:Drawing?
  @Published var focusPoint:V2?
  @Published var groupIDs=Set<Int>()
  @Published var goal=10000
  @Published var deadline=365
  @Published var page=0
  @Published var lineType:TransitKind = .subway {
    didSet{if oldValue != lineType {resetLineDraft()}}
  }
  @Published var transit=TransitControl()
  @Published var stops=[V2]()
  @Published var rideTool:ParkRideKind?
  @Published var precinct:Precinct = .gardens {didSet{if oldValue != precinct {rideTool=nil}}}
  @Published var hazard:Hazard = .earthquake
  @Published var armed=false
  @Published var sector=0
  @Published var planning=PlanningSelection()
  var airportConnections:AirportConnections?
  @Published var campus=CampusControl()
  @Published var marine=HarborControl()
  @Published var action:CivicAction = .site
  @Published var bikeTool=BikeTool()
  @Published var use:Use = .apartment {didSet {if library.leisureSite != nil {library.leisureSite=nil};refreshNeeded=true}}
  @Published var transmitter:ExchangeNode = .urbanNR
  @Published var edition:BuildingEdition = .district {didSet {refreshNeeded=true}}
  @Published var library=LibraryChoice()
  @Published var fleetPage:FleetPage = .controlRoom
  @Published var duty:FleetDuty = .taxiDuty
  @Published var fleetSite:Int?
  @Published var cabDetails=false
  @Published var garageFocus:VehicleModel?
  @Published var orderID:Int?
  @Published var desk:CityDesk?
  @Published var optionBook:ChoiceBook? {
    didSet {stopMoving();motion=nil;oldValue?.close()}
  }
  @Published var exhibit:Exhibition? {
    didSet {lastPortrait=nil;stopMoving();motion=nil}
  }
  var lastPortrait:PortraitRequest?
  @Published var district=0
  @Published var wholeRow=false
  @Published var siteID:Int?
  @Published var movingSite:Int?
  @Published var roadID:Int?
  @Published var trip:Journey?
  @Published var showDistrict=false
  @Published var eraseDistrict=false
  @Published var paintDistrict=false
  @Published var lawTab=0
  @Published var inspectedHolding=0
  @Published var districtTrail=[V2]()
  @Published var cityWide=true
  var districtCursor=DistrictDisplay()
  let radioReceiver=RadioReceiver()
  var nextMix:Double=0
  @Published var radioChannel:RadioChannel = .quietRadio
  @Published var emergencyRadio=true
  @Published var radioVolume:Float=0.85
  var soundscape:Soundscape?
  @Published var volume:Float=0.46
  @Published var sound=false
  func setSound(_ value:Bool){
    do{
      if value && menuPage==nil {
        if soundscape==nil {soundscape=try Soundscape()}
        try soundscape?.start();soundscape?.focus(city,gain:volume)
      }else {radioReceiver.stop();soundscape?.stop()}
      sound=value
    }catch{sound=false;toast("audioError")}
  }
  var menuChange:(()->Void)?
  var pressed=Set<UInt16>()
  var dragHandle:Int?
  var stroke:V2?
  @Published var includeControls=false
  var controlsImage:CGImage?
  var capture:URL?
  var magnet=Magnet()
  var previewWork:Task<RoadResult,Never>?
  var pendingRoad:RoadIntent?,shownRoad:RoadIntent?,activeRoad:RoadIntent?
  var editSerial:UInt64=0
  var roadJobs=0,roadSuperseded=0
  var lastDraftMS=0.0
  var idleSince:Double=0
  private var lastWaterDraw:Double=0
  var lastFlowUpdate:Double=0
  var frozen:PausedPicture?
  var lastVolumeTick:UInt64=0
  var draftID:UInt64=1
  var refreshNeeded=false
  var bypassSnap=false
  var motion:(V2,V2,Bool,cameraMoved:Bool)?
  var cursorScreen:V2?
  var dimensions=V2(1,1)
  var pressure:DispatchSourceMemoryPressure?
  var toastTime=0.0,wall=0.0,sampled=0.0,autosave=0.0
  var frames=0,lastTick:UInt64=0,solving=false,failed=false
  // Player edits, including camera and policy settings, may not rebuild
  // geometry. In-flight saves acknowledge only the edits they captured.
  private(set) var editGeneration:UInt64=0
  var dirty=false {didSet{if dirty {editGeneration &+= 1}}}
  var releaseLowAt:Double=0
  private final class StartupBox<T:Sendable>:@unchecked Sendable {
    var result:Result<T,Error>?
  }
  private struct LoadedWorld:Sendable {
    let city:City
    let built:BuiltWorld
  }
  enum InitialCity:Sendable {case newCity,roadSample,introduction}
  init(_ device:MTLDevice,initial:InitialCity = .roadSample)throws {
    let isTrial=trialLaunch
    let trial=CommandLine.arguments.dropFirst(2).first.flatMap(PlayableCity.init(rawValue:)) ?? .skyport
    let wordsBox=StartupBox<Words>()
    let worldBox=StartupBox<LoadedWorld>()
    let group=Dispatch.DispatchGroup()
    let queue=DispatchQueue.global(qos:.userInitiated)
    group.enter()
    queue.async {
      defer {group.leave()}
      autoreleasepool {
        wordsBox.result=Result{try Words()}
      }
    }
    // Preparing a populated city can build taxi routes, including nested
    // lane and junction geometry, before the first frame. A dispatch worker's
    // small stack can overflow here in unoptimised builds.
    group.enter()
    let worldLoader=Thread {
      defer {group.leave()}
      autoreleasepool {
        worldBox.result=Result {
          var layout:CityGenerator.Prepared
          if isTrial {layout=try trial.layout()}
          else if initial == .introduction {layout=try City.introductionLayout()}
          else {layout=try City.startingLayout(sample:initial == .roadSample)}
          if initial == .newCity && !isTrial {
            let prepared=try PreparedCity(layout)
            return LoadedWorld(city:prepared.city,built:prepared.world)
          }
          let loadedWorld=try layout.buildWorld()
          if isTrial {
            layout.city.town.connect(layout.graph)
            guard layout.city.reconcilePeople(layout.graph),layout.city.people.validReservations else{throw Violation("badFile")}
          }
          try layout.city.loadRadio(layout.graph)
          return LoadedWorld(city:layout.city,built:loadedWorld)
        }
      }
    }
    worldLoader.name="FeliCity.WorldLoader"
    worldLoader.qualityOfService = .userInitiated
    worldLoader.stackSize=8*1024*1024
    worldLoader.start()
    let builtRenderer:Renderer
    let builtSolver:Solver
    do {
      builtRenderer=try Renderer(device)
      builtSolver=try Solver(device)
    } catch {
      group.wait()
      throw error
    }
    group.wait()
    guard let wordsResult=wordsBox.result,let worldResult=worldBox.result else{throw Violation("badFile")}
    words=try wordsResult.get()
    renderer=builtRenderer;solver=builtSolver
    worker=SimulationWorker(builtSolver)
    let loaded=try worldResult.get()
    city=loaded.city
    built=loaded.built
    if isTrial {
      example=trial;retainsExampleViews=true;paused=true
      marks=city.rig.marks;cameraMode=city.rig.camera.mode;fov=city.rig.camera.fov
      lastTick=city.tick
    }
    if !Self.runningCheck {library.load()}
    info.volume=city.land.volume
    let monitor=DispatchSource.makeMemoryPressureSource(eventMask:[.normal,.warning,.critical],queue:.main)
    monitor.setEventHandler{[weak self] in
      Task{@MainActor in
        guard let self,let data=self.pressure?.data else{return}
        self.setPressure(data)
      }
    }
    monitor.resume();pressure=monitor
    savedProgress=progress
    primeCityRoutes()
  }
  func setPressure(_ state:DispatchSource.MemoryPressureEvent) {
    let serious=state.contains(.critical),warning=state.contains(.warning)
    info.pressure=serious ? "critical":(warning ? "warning":"normal")
    CacheRelief(built.streets,solver).schedule(serious ? .critical:(warning ? .warning:.normal))
    if serious || warning {
      routePreparation?.cancel();routePreparation=nil
      low=true;releaseLowAt=0
      if serious {paused=true}
      toast("speedLow")
    }else{releaseLowAt=CACurrentMediaTime()+30}
  }
  func text(_ key:String)->String {words.text(key,chinese)}
  func text(_ key:String,_ values:[String:MessageValue])->String {words.text(key,chinese,values)}
  var activeLocale:Locale {Locale(identifier:words.active(chinese).locale)}
  func local(_ error:Error,_ fallback:String="invalidRoute")->String{
    if let e=error as? Violation,words.en.messages["world."+e.description.lowercased()] != nil {return e.description}
    return fallback
  }
  func toast(_ key:String) {message=key;toastTime=CACurrentMediaTime()+3}
  func switchLanguage(){words.overlay=nil;chinese.toggle();menuChange?()}
  var hint:String{
    if busy{return busyMessage}
    if !message.isEmpty{return message}
    if movingSite != nil {return draft.problem ?? "relocateWhere"}
    if tool == .traffic && fleetPage != .controlRoom {return "selectFleetSite"}
    if choosingSpeeds {return director.source==nil ? "speedPick":director.editTemplate ? "classLimitHelp":"speedClick"}
    if pickingSection && director.page == .parkingRules && tool == .traffic {return "parkingHint"}
    if choosingRights {return director.source==nil ? "accessPick":"accessClick"}
    if tool == .traffic {return signalNode==nil ? "pickNode":director.page == .turns ? "portsHint":"trafficPick"}
    if tool == .workshop {return craft.hint}
    if engineer.tap {return "tapLocation"}
    if onBikes {return bikeTool.remove ? "cycleDeleteHint":"cyclePlaceHint"}
    if atPort {return portHint}
    if onCampus {return campusHint}
    if tool == .city && action == .zoneUpgrade {return planning.method == .streetBlock ? "selectStreetFace":planning.method == .zonePolygon ? "zoneOutlineHint":planning.method == .zoneBrush ? "yardBrushHint":"upgradeHint"}
    if tool == .city && action == .site,let issue=draft.problem {return issue}
    if tool == .city && action == .paintDistrict {return drawingDistrict ? (eraseDistrict ? "lawEraseHint":"lawPaintHint"):"lawTarget"}
    if tool == .city {return action == .inspect ? "inspectVehicleTip":action == .demolish ? "demolish":"chooseSite"}
    if tool == .manage && page==1 && trackEditing {return transit.edit ? (lineType == .train ? "rapidHint":"trackHint"):"metroHint"}
    if tool == .manage {
      switch page {
      case 0:return "chooseRoad"
      case 1:return transit.relocating == nil ? "lineHint":"moveStopHint"
      case 2:return "precinctHint"
      case 3:return armed ? "pointHazard":"dispatchHint"
      case 4:return "autoMainsHint"
      case 5:return "selectResident"
      case 6:return merchants.section == .cityLimits ? "gateHint":"pickBusiness"
      case 7:return "dispatchPick"
      case 8:return "newsReadHint"
      case 9:return "eventsReadHint"
      default:return "nav"
      }
    }
    if tool == .terrain{return hydraulics.placing ? (hydraulics.type == .spillway ? "dikeHint":"waterAddHint"):"paint"}
    if tool != .road{return "nav"}
    if let problem=draft.problem {return problem}
    if usingProfile {return selectedStake==nil ? "stakeHelp":"stakeAdjust"}
    if usingRange && editExtent == .customSection {return rangeStart==nil ? "rangePickA":"rangePickB"}
    if mode == .adaptiveHub {return hub==nil ? "hubLocate":hubAdding ? "hubExtend":"hubReview"}
    switch mode {
    case .roundabout:return "circle"
    case .replace:return "select"
    case .erase:return "remove"
    case .ramp:return anchors.isEmpty ? "join":"joinNext"
    default: break
    }
    if anchors.isEmpty{return "start"}
    if mode == .arc && anchors.count==1{return "control"}
    if mode == .spline{return "extend"}
    if mode == .grid{return "gridHint"}
    if mode == .parallel{return "parallelHint"}
    return mode == .straight ? "pathHint":"end"
  }
  func changeTool(_ target:Tool) {
    if desk != nil {closeDesk()}
    optionBook=nil
    if target != .camera && target != .survey {stopTour()}
    if eyeLevelActive && target != .camera && target != .survey {restoreAerial()}
    cancel();armed=false;tool=target;panel=true;builder=false;proposedRules=nil
    if target == .traffic {fleetPage = .controlRoom;fleetSite=nil;roadID=director.source?.road}
    if target == .manage {roadID=director.source?.road}
    if target != .camera && target != .survey {
      if city.rig.camera.mode != .orbit {camera(.orbit)}
    }
  }
  func changeMode(_ target:DrawMode) {
    cancel();mode=target;builder=false
    if target == .engineered {gradeInput = .suggested(section)}
    if target == .ramp {section=Section.preset(.slip)}
    if target == .roundabout {section=Section.preset(.street)}
    if target == .parallel {
      var pair=Section.preset(.freeway)
      pair.lanes=3;pair.median=false;pair.way = .forward
      pair.profile=section.profile;pair.elevation=section.elevation;pair.water=section.water
      section=pair
    }
  }
  func cancel(){
    elevationHold=nil;anchorLevels.removeAll(keepingCapacity:true)
    nextHubPreset=nil
    if !alignment.stakes.isEmpty {alignment.stakes=[];selectedStake=nil}
    if rightBay != nil {rightBay=nil}
    if rangeStart != nil {rangeStart=nil}
    if hub != nil {hub=nil;hubHistory=[];hubAdding=false;hubResizing=false}
    rideTool=nil;leaveVehicle();if transit.relocating != nil {transit.relocating=nil};if director.stack != nil {director.stack=nil;director.pickRampHost=nil};if director.turnSlot != nil {endOpening()};if marine.active {marine.finish()};if !campus.outline.isEmpty{campus.outline=[]};if movingSite != nil {movingSite=nil};if !districtTrail.isEmpty {districtTrail=[]};if !transit.anchors.isEmpty{transit.anchors=[];transit.proposal=nil;transit.problem=nil};if !planning.outline.isEmpty {planning.outline=[]};discardPreview();engineer.tap=false;stops=[];armed=false;motion=nil;dragHandle=nil;anchors=[];draft=Draft();stroke=nil;message="";magnet=Magnet();draftID+=1;refreshNeeded=false}
  func pointer(_ screen:V2,size:V2,bypass:Bool=false,cameraMoved:Bool=false){
    cursorScreen=screen;dimensions=size
    if eyeLevelActive {return}
    // A plain camera drag has no placement preview. Publishing a new Draft
    // on every inertial step invalidates the entire HUD. Mouse-down still
    // performs a synchronous pick against the final view.
    if cameraMoved,inspecting,movingSite==nil,!engineer.tap,activeLayer == .normal {
      if draft.cursor != nil {draft.cursor=nil}
      return
    }
    if samplingMap {
      guard !busy else{return}
      let p=city.rig.camera.pick(screen,size:size,terrain:built.geometry.floor,plan:city.plan,network:built.net)
      draft=Draft(cursor:p)
      return
    }
    guard !busy,tool != .camera && tool != .survey else{return}
    let p=city.rig.camera.pick(screen,size:size,terrain:built.geometry.floor,plan:city.plan,network:built.net)
    var view=Draft()
    if tool != .road {
      if tool == .traffic,director.stack != nil {
        draft.cursor=p;refreshNeeded=false;return
      }
      view.cursor=p
      if pickingSection {accessPreview(p,screen:screen,guide:&view)}
      if onBikes {bikePreview(&view,at:p)}
      if atPort {
        let point=harborSite(p)
        view.cursor=point
        let v=harborPreview(point);view.marine=v;view.problem=v.issue
      }
      if showBuilding {let placement=projectSite(p);view.building=placement;view.problem=placement.issue}
      if onCampus,campus.tool == .airsidePlan,let site=activeEstate,!campus.removeStrip {
        view.cursor=site.flights?.anchor(p) ?? p
        if !campus.outline.isEmpty{
          do{view.tarmac=try airportProposal(site,at:p)}catch{view.problem=local(error)}
        }
      }
      view.flow=flowGuide(view);lastFlowUpdate=CACurrentMediaTime()
      refreshNeeded=false;draftID &+= 1;draft=view;return
    }
    bypassSnap=bypass;refreshNeeded=false
    if usingProfile {profilePointer(p,screen,size,bypass:bypass);return}
    if rightBay != nil {refreshNeeded=false;return}
    if usingRange {rangePointer(p,screen,size,bypass:bypass);return}
    if mode == .adaptiveHub {hubPointer(p,bypass:bypass);return}
    let proj=Projection(camera:city.rig.camera,size:size)
    let canLock = !bypass && (snaps.contains(.node) || mode == .roundabout)
    let fixed=canLock ? magnet.acquire(screen,projection:proj,plan:city.plan,network:built.net,start:anchors.last,round:mode == .roundabout):nil
    if !canLock {magnet=Magnet()}
    let near=max(0.6,min(24,simd_distance(city.rig.camera.eye,xyz(p,city.land.h(p)))*0.011))
    let snap=Surveyor.snap(p,from:anchors.last,enabled:bypass ? []:snaps.subtracting([.node]),plan:city.plan,net:built.net,land:city.land,tolerance:near)
    view.dots=magnet.candidates;view.lock=fixed
    if let fixed {
      view.cursor=fixed.point.plane;view.active=[.node]
      let dir=fixed.direction*max(15,near*8)
      view.guides=[[fixed.point.plane-dir,fixed.point.plane+dir]]
    }else {
      view.cursor=snap.p;view.active=snap.active;view.guides=snap.guides
    }
    let single=[DrawMode.roundabout,.replace,.erase].contains(mode)
    let a=view.cursor ?? p
    if let i=dragHandle,anchors.indices.contains(i) {
      anchors[i]=a
      if anchorLevels.indices.contains(i) {anchorLevels[i].tie=nil}
    }
    if dragHandle==nil,let last=anchors.last,distance(a,last)<1.01 {
      discardPreview();draftID+=1;draft=view;return
    }
    if single || !anchors.isEmpty {
      let points=single ? [a]:(dragHandle != nil ? anchors:anchors+[a])
      if largeEdit || coalescePreview {
        queuePreview(points,view)
        return
      }
      if shownRoad != nil || activeRoad != nil || pendingRoad != nil {discardPreview()}
      let query=intent(points,guide:view)
      do {
        let next=try query.proposed(city,built.net)
        var ghost=try Preview(city:city,next:next,base:built.net,erase:mode == .erase)
        view.preview=ghost;view.survey=ghost.survey;view.paths=ghost.paths
        if !city.town.unlimited && ghost.price>city.town.balance {view.problem="funds"}
        if let issue=ghost.obstacle {view.problem=issue}
        if conflicts(ghost.net) {view.problem="plotOccupied"}
        ghost.obstacle=view.problem;view.preview=ghost
      }catch {
        view.problem=local(error)
        if view.problem=="roadGradeLimit" {
          let path=query.guidePath(city.land)
          view.paths=[path];view.survey=Survey(path)
        }else if let origin=anchors.last {view.guides.append([origin,a])}
      }
    }
    draftID+=1;draft=view
  }
  func controlPoint(at screen:V2)->Int? {
    if usingProfile {
      let lens=Projection(camera:city.rig.camera,size:dimensions)
      return alignment.stakes.indices.first{j in
        guard let q=lens.point(alignment.stakes[j].point) else{return false}
        return distance(q,screen)<11
      }
    }
    if mode != .spline && mode != .arc {return nil}
    let lens=Projection(camera:city.rig.camera,size:dimensions)
    for (i,p) in anchors.enumerated() {
      if let q=lens.point(anchorPosition(i,p)),distance(q,screen)<11 {return i}
    }
    return nil
  }
  func pickStyle(){
    guard let p=draft.cursor,let h=built.net.pickRoad(p),let road=city.plan.roads.first(where:{$0.id==h.road}) else{return}
    section=road.section;toast("copied")
  }
  func click(double:Bool=false) {
    guard !busy,let p=draft.cursor else{return}
    if samplingMap {sampleSite(p);return}
    if movingSite != nil {transfer(p);return}
    if tool == .city && action == .inspect,let mouse=cursorScreen,let id=vehicleAt(mouse){followVehicle(id);return}
    if (inspecting || (atPort && !marine.active)),let mouse=cursorScreen,city.town.harbor != nil {
      let shown=displayCity,blend=clamp(Float(shown.traffic.residual ?? 0)*10,0,1)
      if let ship=shown.town.harbor?.shipAt(mouse,camera:shown.rig.camera,size:dimensions,blend:blend) {
        inspectShip(ship);return
      }
    }
    if engineer.tap {pickTap(p);return}
    if tool == .traffic {
      if fleetPage == .controlRoom {trafficClick(p)}
      else if let j=city.town.lot(at:p,range:33) {
        let l=city.town.lots[j];siteID=l.id
        if !l.duties.isEmpty {showGarage(l)}
        else {selectFacility(l.id)}
      }else{toast("noLot")}
      return
    }
    if tool == .workshop {workClick(p);return}
    if tool == .city || tool == .manage {message="";townClick(p,double:double);return}
    if tool == .terrain {stroke=p;return}
    if tool != .road{return}
    message=""
    if mode == .adaptiveHub {hubClick(p);return}
    if usingProfile {appendStake(double:double);return}
    if rightBay != nil {return}
    if usingRange {rangeClick();return}
    if mode == .roundabout {place([p]);return}
    if double && mode == .spline {finishCurve();return}
    if mode == .straight,let last=anchors.last,built.net.retraces(last,p,elevation:section.elevation),
       let hit=built.net.nearest(p,limit:0.2) {
      // Re-select the branch point without paving a duplicate edge or
      // withdrawing a second construction charge.
      cancel();resumeRoad(at:hit.point.plane,level:section.elevation,tie:hit.point.y)
      draft=Draft(cursor:hit.point.plane);toast("roadOriginMoved");return
    }
    if let prev=anchors.last,distance(prev,p)<1.01 {return}
    if anchors.count>=127 {toast("capacity");return}
    matchExtension()
    if anchors.isEmpty || (mode == .arc && anchors.count==1) || mode == .spline {
      addRoadAnchor(p)
      if mode != .spline || anchors.count==1 {draft=Draft(cursor:p);draftID+=1}
      return
    }
    place(anchors+[p])
  }
  func finishCurve() {
    guard !busy else{return}
    if tool == .manage && page == 1 {
      if trackEditing {
        if transit.edit {buildMetro()}
      }else if transit.relocating == nil {openLine()}
      return
    }
    if usingProfile {buildProfile();return}
    if tool == .road && mode == .adaptiveHub {confirmHub();return}
    if atPort && (marine.drawing || marine.proposal != nil) {finishSailing();return}
    if onCampus && campus.planningAirport {if campus.offer != nil {buildAirport()}else{surveyAirport(at:campus.pin ?? draft.cursor)};return}
    if onCampus && campus.tool == .chooseGround {finishCampus();return}
    if tool == .city && action == .zoneUpgrade {
      if planning.method == .zonePolygon {paintBoundary(planning.outline)}
      else if let p=draft.cursor {applyPlanning(p)}
      return
    }
    if tool == .road && mode == .spline && anchors.count>=2 {place(anchors)}}
  func conflicts(_ graph:Network)->Bool {
    intent([]).conflicts(city.town,built.net,graph)
  }
  func place(_ points:[V2]) {
    guard !busy else{return}
    if largeEdit {commitLarge(points);return}
    do {
      let plan:Plan
      let graph:Network
      var accepted:Geometry?
      if let current=draft.preview,!refreshNeeded,!draft.awaitingPreview,points.last==draft.cursor,mode != .spline || points.count>anchors.count {
        if let problem=current.obstacle {toast(problem);return}
        plan=current.candidate;graph=current.net;accepted=current.world
      }else{
        plan=try intent(points).proposed(city,built.net)
        graph=try Network(plan,land:city.land)
      }
      if mode != .erase && graph.newFold(over:built.net) {toast("tightBend");return}
      let unsafe=graph.crossings.filter{$0.clearance<$0.required}
      if unsafe.contains(where:{new in !built.net.crossings.contains(where:{prev in
        prev.top==new.top && prev.bottom==new.bottom && prev.clearance<=new.clearance+0.01
      })}) {toast("unsafe");return}
      guard !conflicts(graph) else {toast("plotOccupied");return}
      var candidate=city;candidate.plan=plan
      try candidate.surveyPorts(graph)
      let next=try accepted.map{BuiltWorld(network:graph,geometry:$0,plan:plan)} ?? BuiltWorld(candidate,network:graph)
      try candidate.town.pay(plan.cost(from:city.plan,network:built.net))
      var change=Edit(city.plan,plan);change.cashDelta=candidate.town.balance-city.town.balance
      if mode == .replace || mode == .erase {
        let touched=Set(city.plan.roads.compactMap{old in plan.roads.first(where:{$0.id==old.id}) != old ? old.id:nil})
        let review=RoadSetbacks(city:city,next:graph,prior:built.net,changed:touched,wider:mode == .replace)
        if review.changed {change.setback=review;review.apply(to:&candidate.town,reverse:false)}
      }
      let prior=built.streets
      let firstID=city.plan.nextID
      try history.push(change);city=candidate;built=next
      edited(previous:prior)
      continueRoad(points,firstID:firstID,level:section.elevation)
    }catch{toast(local(error))}
  }
  func endStroke() {
    guard !busy,let start=stroke,let end=draft.cursor else{stroke=nil;return}
    stroke=nil
    if hydraulics.placing {waterGesture(start,end);return}
    if ground.active {applySurface(start,end);return}
    guard city.land.territory.owns(from:start,to:end,margin:radius) else{toast("tileBoundary");return}
    busy=true
    let before=city.land
    Task{
      defer{busy=false}
      do {
        let land=try await solver.paint(before,brush:brush,a:start,b:end,radius:radius,strength:strength)
        var candidate=city;candidate.land=land
        let world=try BuiltWorld(candidate)
        try candidate.surveyPorts(world.net)
        var change=Edit(before,land)
        let cost=change.earthworksCost(before.bed,sheet:before.region.sheet)
        try candidate.town.pay(cost);change.cashDelta=candidate.town.balance-city.town.balance
        try history.push(change);city=candidate;built=world;edited()
      }catch{toast(local(error,"gpu"))}
    }
  }
  func edited(previous:StreetGraph?=nil) {
    if let shell=detailing.permit?.shell,!shell.installed(in:city.art) {detailing.permit=nil}
    city.checkBays(built)
    built.streets.ordinances.invalidate()
    city.town.networkUpkeep=city.plan.upkeep
    city.town.exchange.invalidatePaths()
    trip=nil;city.town.connect(built.streets);city.reconcilePeople(built.streets)
    city.validateTrips(built.streets,previous:previous,network:built.net)
    alignTrafficSelection()
    city.town.recordOutlook(built.streets)
    revision+=1;waterRevision+=1;dirty=true;version+=1
    canUndo=history.canUndo;canRedo=history.canRedo
    cancel()
  }
  func move(_ undo:Bool) {
    guard !busy,undo ? history.canUndo:history.canRedo else{return}
    var h=history,candidate=city
    let command=h.entries[h.cursor-(undo ? 1:0)]
    if command.development?.removesLivePavement(in:city.town,reverse:undo)==true {toast("livePavement");return}
    guard h.move(&candidate,undo:undo) else{
      if let issue=command.restorationIssue(in:city.town,reverse:undo) {toast(issue);return}
      let paid=Int128(command.cashDelta)+Int128(command.lots?.2 ?? 0)
      let cost=undo ? paid : -paid
      if cost>0 && cost>Int128(city.town.balance) {toast("funds")}
      else {toast(command.service==nil ? "berthBusy":"lineRestoreIssue")}
      return
    }
    if let service=command.service {
      history=h;city=candidate;refreshService(service);return
    }
    if candidate.town.harbor != nil {
      do {try candidate.surveyPorts(Network(candidate.plan,land:candidate.land))}
      catch{toast(local(error));return}
    }
    if !command.surfaces.isEmpty {history=h;city=candidate;publishSurface();return}
    if command.bikeEdit != nil {
      history=h;city=candidate;refreshBays();return
    }
    // Immediate impacts also record lots and terrain. Only an ignition or
    // pending warning can be published without rebuilding the scene.
    if command.fire != nil && command.lots == nil && command.roads == nil && command.objects == nil &&
       command.grades.isEmpty && command.water.isEmpty && command.exterior.isEmpty && command.channels.isEmpty {
      history=h;city=candidate;dirty=true;version+=1;canUndo=h.canUndo;canRedo=h.canRedo;return
    }
    if let change=command.fleet {
      history=h;city=candidate;refreshFleet(change.task);return
    }
    if let change=command.adoption {
      history=h;city=candidate;refreshPolicy(change);return
    }
    if command.districtEdits != nil {
      history=h;city=candidate;policyChanged(boundary:true);return
    }
    if largeEdit {rebuildLarge(candidate,change:command,history:h);return}
    do{let prior=built.streets,w=try BuiltWorld(candidate);history=h;city=candidate;built=w;edited(previous:prior)}
    catch{toast(local(error))}
  }
  func camera(_ target:CameraMode) {
    if marine.tracking != nil {marine.tracking=nil}
    leaveVehicle()
    if target == .ride && city.plan.roads.isEmpty {toast("noRoad");return}
    if target == .rail && marks.count<2 {toast("bookmarks");return}
    stopMoving()
    var next=viewRig
    if target == .walk || target == .free {
      if next.camera.mode == .orbit {aerialReturn=next.camera}
    }else {aerialReturn=nil}
    if target == .walk {
      let point=pavement.start(at:next.camera.focus)
      next.camera=Camera(focus:point,yaw:next.camera.yaw,pitch:0.022,range:0,mode:.walk,fov:65)
    }else{
      next.set(target,plan:city.plan,land:city.land)
      if target == .ride && next.camera.mode != .ride {toast("noRoad");return}
      if target == .free {
        let edge=WorldScale.half
        next.camera.focus=simd_clamp(next.camera.focus,V3(-edge,-80,-edge),V3(edge,2999,edge))
      }
    }
    viewRig=next;cameraMode=next.camera.mode;fov=next.camera.fov;version+=1
    projection.move();refreshNeeded=true
  }
  func bookmark(){
    guard marks.count<16 else{toast("camViewLimit");return}
    var record=viewRig.camera
    record.takeControl()
    guard record.valid else{toast("badFile");return}
    var rig=viewRig
    marks.append(record);rig.marks=marks;rig.viewNames?.append("")
    if example != nil {rig.presetViews=retainsExampleViews}
    viewRig=rig
    dirty=true
    toast("camViewSaved")
  }
  func restore(_ i:Int){
    guard marks.indices.contains(i) else{return}
    endShipCamera();leaveVehicle();stopMoving()
    var record=marks[i]
    record.takeControl()
    if record.mode == .free || record.mode == .walk {
      if cameraMode == .orbit {aerialReturn=viewRig.camera}
    }else{aerialReturn=nil}
    publishCamera(record)
    refreshNeeded=true;version+=1
  }
  func clearMarks(){
    if !marks.isEmpty {dirty=true}
    retainsExampleViews=false
    var rig=viewRig
    marks=[];rig.marks=[];rig.viewNames=nil
    if example != nil {rig.presetViews=false}
    if rig.camera.mode == .rail {rig.camera.takeControl();rig.station=0}
    viewRig=rig;publishCamera(rig.camera)
  }
  func reset(sample:Bool) {
    startPreparedCity {try PreparedCity(City.startingLayout(sample:sample))}
  }
  func draw(_ view:MTKView) {
    guard menuPage==nil else{return}
    let now=CACurrentMediaTime(),dt=min(0.1,now-wall)
    if wall==0 {sampled=now;autosave=now}
    wall=now
    if !message.isEmpty && now>=toastTime {message=""}
    if low && releaseLowAt>0 && now>releaseLowAt {low=false;releaseLowAt=0}
    if usesPlayerSettings && !isValidation && shouldAutosave(at:now) {
      save(SavedCity.folder.appendingPathComponent(autosaveLeaf),manual:false)
    }
    if (showAtlas || showMaps || exhibit != nil || desk != nil) && capture==nil {playback.rebase();sampled=now;frames=0;lastTick=city.tick;return}
    if !renderer.hasFreeFrame || (!view.isPaused && capture==nil && !renderer.canPresent(at:now)) {
      simulate(at:now)
      updateWaterGuide(now)
      mixSound(now)
      return
    }
    repeatElevation(at:now)
    let cameraStep=cameraCadence.next(at:now)
    let initialPose=viewRig.camera
    movePointerCamera(cameraStep)
    simulate(at:now)
    if watch != nil {trackVehicle(now,cameraStep)}
    if marine.tracking != nil {trackShip()}
    navigate(cameraStep,now:now)
    if let (target,size,bypass,pointerMovedCamera)=motion {
      let cameraMoved=pointerMovedCamera || initialPose != viewRig.camera
      let point=cursorScreen ?? target
      let distance=simd_distance(point,target)
      let alpha:Float=cameraMoved || distance<0.6 || distance>140 ? 1:clamp(1-exp(-Float(dt)*60),0.4,1)
      // AppKit can deliver several scroll or pinch events per drawable.
      // Pick against the final camera once, preserving synchronous clicks.
      coalescePreview=cameraMoved || elevationHold != nil
      pointer(lerp(point,target,alpha),size:size,bypass:bypass,cameraMoved:cameraMoved)
      coalescePreview=false
      if alpha==1 {motion=nil}
    }
    if refreshNeeded,let p=cursorScreen,tool == .road || showBuilding || onCampus || atPort || onBikes {
      coalescePreview=tool == .road && mode.usesRoadLevels
      pointer(p,size:dimensions,bypass:bypassSnap)
      coalescePreview=false
    }
    updateWaterGuide(now)
    mixSound(now)
    if paused && capture==nil && !view.isPaused && !busy && motion==nil && previewWork==nil {
      let key=PausedPicture(camera:city.rig.camera,revision:revision,water:waterRevision,
        preview:draft.preview == nil && draft.building==nil ? 0:draftID,clouds:city.town.environment.wet,sun:sun,tick:city.tick,
        display:scaler,low:low,contours:tool == .terrain || snaps.contains(.contour),size:view.drawableSize,version:version)
      if key != frozen {frozen=key;idleSince=now}
      if now-idleSince>0.48 && !(renderer.hudGlass.image==nil && renderer.hudGlass.needsUpdate(at:now)) {
        if !renderer.waterInView {sampled=now;frames=0;lastTick=city.tick;return}
        // The physical water clock and city stay frozen. Only ripples animate.
        if now-lastWaterDraw < (low ? 1.0/12:1.0/30)-0.002 {return}
      }
    }else{frozen=nil}
    if now-sampled>0.65 {
      let interval=now-sampled
      var stats=info;stats.fps=Int((Double(frames)/interval).rounded());stats.steps=Int(Double(city.tick-lastTick)/interval)
      stats.allocated=Int(renderer.used>>20);stats.peak=Int(renderer.high>>20);stats.commands=renderer.visible
      stats.gpu=renderer.gpuMS
      if tool == .survey && lastVolumeTick != city.tick {stats.volume=city.land.volume;lastVolumeTick=city.tick}
      info=stats;frames=0;sampled=now;lastTick=city.tick
    }
    do{
      if let error=renderer.lastError {renderer.lastError=nil;throw Violation(error)}
      if try renderer.draw(view,city:displayCity,geometry:built.geometry,revision:revision,waterRevision:waterRevision,mode:scaler,low:low,contours:tool == .terrain || snaps.contains(.contour),sunAngle:sun,capture:capture,ui:controlsImage,ghost:capture==nil ? draft.preview:nil,ghostID:draftID,site:showBuilding && capture==nil ? draft.building:nil,marine:atPort && capture==nil ? draft.marine:nil,layer:activeLayer,selection:mapPin,streets:activeLayer.needsGraph ? built.streets:nil,resources:resourceView,chinese:words.active(chinese).locale.hasPrefix("zh")){
        lastWaterDraw=now;frames+=1
        if trialLaunch,!notedTrial,renderer.frame>=90,completedHours>0,!failed {
          notedTrial=true
          print("Playable • \(renderer.frame) frames • \(city.tick) ticks • \(completedHours) hours • \(city.town.population) residents • \(city.town.estates.count) campuses • \(renderer.used>>20) MiB • \(autosaveLeaf)")
          fflush(stdout)
        }
        if capture != nil {capture=nil;controlsImage=nil;toast("photodone")}
      }
    }catch{
      if !failed {FileHandle.standardError.write(Data("Frame: \(error)\n".utf8));failed=true;low=true;scaler = .native;toast(local(error,"gpu"))}
      capture=nil;controlsImage=nil
    }
  }
}
