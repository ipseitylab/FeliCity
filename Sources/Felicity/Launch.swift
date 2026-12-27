import AppKit
import MetalKit
import SwiftUI
import FelicityContracts

/// Launch Services can deliver Finder documents during finishLaunching,
/// before the Metal device, templates and main window are ready.
@MainActor
private final class LaunchDocuments: NSObject, NSApplicationDelegate {
  var queued = [URL]()
  func application(_ application: NSApplication, open urls: [URL]) {
    queued.append(contentsOf: urls)
  }
}

@MainActor
final class Desktop:NSObject,NSApplicationDelegate,NSWindowDelegate {
  let studio:Studio
  let window:NSWindow
  private var closedWithConsent=false
  init(_ d:MTLDevice,player:Bool=false)throws {
    studio=try Studio(d,initial:player ? .newCity:.introduction)
    let screen=NSScreen.main?.visibleFrame.size ?? CGSize(width:1440,height:900)
    let size=NSSize(width:min(1512,screen.width-44),height:min(955,screen.height-66))
    let root=GameWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.resizable,.miniaturizable,.closable],backing:.buffered,defer:false)
    window=root
    super.init()
    root.game=studio
    if player {studio.beginPlayerSession()}
    else if !Studio.runningCheck {studio.inspectMap()}
    window.contentView=NSHostingView(rootView:HUD(s:studio))
    window.isReleasedWhenClosed=false
    window.appearance=NSAppearance(named:.darkAqua)
    window.titlebarAppearsTransparent=true
    window.backgroundColor=NSColor(red:0.058,green:0.104,blue:0.111,alpha:1)
    window.delegate=self
    window.minSize=NSSize(width:1020,height:735)
    window.setContentSize(size)
    window.center()
    studio.menuChange={ [weak self] in self?.menu() }
    menu()
  }
  func show(){
    if Studio.runningCheck {
      window.alphaValue=0;window.ignoresMouseEvents=true;window.isExcludedFromWindowsMenu=true
      window.orderBack(nil);return
    }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps:true)
  }
  func application(_ application: NSApplication, open urls: [URL]) {
    guard studio.usesPlayerSettings else{return}
    window.makeKeyAndOrderFront(nil)
    studio.openDocument(urls)
  }
  func windowShouldClose(_ sender:NSWindow)->Bool {
    let allowed=studio.confirmReplace(resume:{[weak sender] in sender?.performClose(nil)})
    closedWithConsent=allowed
    return allowed
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
  func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
    if !closedWithConsent && !studio.confirmReplace(resume:{[weak sender] in sender?.terminate(nil)}) {return .terminateCancel}
    return .terminateNow
  }
  func windowDidResignKey(_ notification:Notification){studio.stopMoving();if studio.listeningKey != nil {studio.listen(for:nil)}}
  func menu(){
    let bar=NSMenu()
    func section(_ key:String)->NSMenu {
      let item=NSMenuItem();bar.addItem(item)
      let menu=NSMenu(title:studio.text(key));item.submenu=menu
      return menu
    }
    func entry(_ m:NSMenu,_ key:String,_ shortcut:String,_ selector:Selector,_ mods:NSEvent.ModifierFlags=[.command]){
      let i=m.addItem(withTitle:studio.text(key),action:selector,keyEquivalent:shortcut)
      i.keyEquivalentModifierMask=mods;i.target=self
    }
    let app=section("name")
    entry(app,"menuSettings",",",#selector(settings))
    entry(app,"menuHome","m",#selector(mainMenu),[.shift,.command])
    entry(app,"menuAssets","i",#selector(assets),[.shift,.command])
    app.addItem(.separator())
    entry(app,"language","l",#selector(language))
    entry(app,"quit","q",#selector(quit))
    let file=section("file")
    entry(file,"mapStudio","n",#selector(newCity))
    entry(file,"mapLandscape","",#selector(landscape))
    entry(file,"menuExplore","n",#selector(explore),[.shift,.command])
    entry(file,"open","o",#selector(openFile))
    entry(file,"save","s",#selector(save))
    entry(file,"photo","p",#selector(photo))
    entry(file,"close","w",#selector(closeWindow))
    let edit=section("edit")
    entry(edit,"undo","z",#selector(undo))
    entry(edit,"redo","z",#selector(redo),[.shift,.command])
    edit.addItem(.separator())
    for (key,shortcut,action) in [("editCut","x",#selector(NSText.cut(_:))),
                                  ("editCopy","c",#selector(NSText.copy(_:))),
                                  ("editPaste","v",#selector(NSText.paste(_:))),
                                  ("editSelectAll","a",#selector(NSText.selectAll(_:)))] {
      edit.addItem(withTitle:studio.text(key),action:action,keyEquivalent:shortcut)
    }
    let tools=section("tools")
    entry(tools,"cityDesk","k",#selector(overview))
    entry(tools,"home","0",#selector(home))
    entry(tools,"showPanel","b",#selector(panel))
    entry(tools,"screen","f",#selector(toggleFull),[.control,.command])
    let guide=section("guideMenu")
    entry(guide,"menuHelp","?",#selector(cityGuide))
    let inMenu=studio.menuPage != nil
    if studio.desk != nil {
      for m in [file,tools] {
        m.autoenablesItems=false
        for item in m.items {
          item.isEnabled=[#selector(overview),#selector(closeWindow),#selector(toggleFull)].contains(item.action)
        }
      }
    }else if inMenu {
      for m in [file,tools] {
        m.autoenablesItems=false
        for item in m.items {
          item.isEnabled=[#selector(closeWindow),#selector(toggleFull),#selector(openFile),#selector(newCity),#selector(explore)].contains(item.action)
            || (studio.hasSession && item.action == #selector(save))
        }
      }
      (window as? GameWindow)?.surface?.endGesture()
      if window.firstResponder is Surface {window.makeFirstResponder(nil)}
    }else if let surface=(window as? GameWindow)?.surface,window.firstResponder == nil || window.firstResponder === window {
      window.makeFirstResponder(surface)
    }
    NSApp.mainMenu=bar
    NSApp.helpMenu=guide
    window.titleVisibility=inMenu ? .hidden:.visible
    if inMenu && !window.styleMask.contains(.fullSizeContentView) {window.styleMask.insert(.fullSizeContentView)}
    if !inMenu && window.styleMask.contains(.fullSizeContentView) {window.styleMask.remove(.fullSizeContentView)}
    window.title=studio.text("name")+(inMenu ? "":"   ·   "+studio.mapName)
  }
  @objc func settings(){studio.presentMenu(.settings)}
  @objc func overview(){studio.toggleDesk()}
  @objc func cityGuide(){studio.presentMenu(.help)}
  @objc func mainMenu(){studio.presentMenu()}
  @objc func assets(){studio.presentMenu(.assets)}
  @objc func panel(){studio.panel.toggle()}
  @objc func quit(){NSApp.terminate(nil)}
  @objc func home(){studio.camera(.orbit)}
  @objc func language(){studio.closeDesk();studio.switchLanguage()}
  @objc func openFile(){studio.open()}
  @objc func newCity(){studio.browseMaps()}
  @objc func landscape(){studio.saveLandscape()}
  @objc func explore(){studio.presentMenu(.explore)}
  @objc func photo(){studio.savePanel(photo:true)}
  @objc func save(){studio.savePanel()}
  private var canEditCity:Bool {
    studio.menuPage==nil && studio.desk==nil && !studio.showMaps && !studio.showAtlas &&
    studio.exhibit==nil && studio.optionBook==nil
  }
  @objc func redo(){
    if let field=window.firstResponder as? NSTextView {field.undoManager?.redo()}
    else if canEditCity {studio.move(false)}
  }
  @objc func undo(){
    if let field=window.firstResponder as? NSTextView {field.undoManager?.undo()}
    else if canEditCity {studio.move(true)}
  }
  @objc func closeWindow(){window.performClose(nil)}
  @objc func toggleFull(){window.toggleFullScreen(nil)}
}

@main
@MainActor
enum Launch {
  static func report(_ issue:StartupIssue) {
    let alert=NSAlert()
    alert.alertStyle = .critical
    alert.messageText=BuildOrigin.current.name
    alert.informativeText=issue.message(chinese:GamePreferences.read(.standard).chinese)
    alert.runModal()
  }
  static func main() {
    let checking = CommandLine.arguments.dropFirst().first == "--check-install"
    #if FELICITY_PLAYER
    do {try PlayerIntegrity.verify()}
    catch {
      if checking {FileHandle.standardError.write(Data("Invalid player signature or resources\n".utf8));exit(78)}
      let app=NSApplication.shared
      app.setActivationPolicy(.regular)
      report(.integrity)
      exit(1)
    }
    #else
    if ["--pack","--inspect-pack","--preset-catalog"].contains(CommandLine.arguments.dropFirst().first ?? "") {
      do {try CreatorCommand.run(CommandLine.arguments);return}
      catch {FileHandle.standardError.write(Data("\(error)\n".utf8));exit(1)}
    }
    if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--home-audit" {
      do {for path in CommandLine.arguments.dropFirst(2) {try ResidenceAudit.run(URL(fileURLWithPath:path))};return}
      catch{print(error);exit(1)}
    }
    if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--market-audit" {
      do {try IndustrySurvey.inspect(URL(fileURLWithPath:CommandLine.arguments[2]));return}
      catch{print(error);exit(1)}
    }
    if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--diagnose" {
      do {try TrafficDiagnosis.run(URL(fileURLWithPath:CommandLine.arguments[2]),seconds:CommandLine.arguments.count>3 ? clamp(Int(CommandLine.arguments[3]) ?? 0,0,3600):0);return}
      catch{print(error);exit(1)}
    }
    if CommandLine.arguments.dropFirst().first=="--fleet-days" {
      let args=CommandLine.arguments
      Task.detached(priority:.utility){
        do {try await ServiceShift.run(args);exit(0)}catch{print(error);exit(1)}
      }
      dispatchMain()
    }
    if CommandLine.arguments.dropFirst().first=="--endurance" {
      let args=CommandLine.arguments
      Task.detached(priority:.userInitiated){
        do {try await Endurance.run(args);exit(0)}catch{print(error);exit(1)}
      }
      dispatchMain()
    }
    if CommandLine.arguments.count>=4 && CommandLine.arguments[1]=="--district-check" {
      do {try DistrictCheck.run(Int(CommandLine.arguments[2]) ?? 42,hours:clamp(Int(CommandLine.arguments[3]) ?? 12,0,17520),
              save:CommandLine.arguments.count>4 ? URL(fileURLWithPath:CommandLine.arguments[4]):nil);return}
      catch{print(error);exit(1)}
    }
    if CommandLine.arguments.contains("--soak") {
      do {try Soak.run();return}catch{print(error);exit(1)}
    }
    #endif
    let app=NSApplication.shared
    #if FELICITY_PLAYER
    app.setActivationPolicy(checking ? .prohibited:.regular)
    #else
    app.setActivationPolicy(Studio.runningCheck ? .prohibited:.regular)
    #endif
    let documents=LaunchDocuments()
    if !Studio.runningCheck {app.delegate=documents}
    app.finishLaunching()
    do {
      guard let device=MTLCreateSystemDefaultDevice() else{throw Violation("gpu")}
      if checking {
        let maps=try MapCatalogue.bundled()
        let desktop=try Desktop(device,player:true)
        let studio=desktop.studio
        desktop.window.contentView?.layoutSubtreeIfNeeded()
        guard studio.menuPage == .home,!studio.hasSession,!studio.simulationRunning,
              studio.city.town.population==0,studio.city.people.count==0,studio.city.tick==0,
              studio.city.town.lots.allSatisfy({$0.kind.uniqueInstitution}),
              studio.city.town.rapid.tracks.isEmpty,studio.example==nil,studio.generatedExample==nil,
              studio.recentSaves.isEmpty,studio.words.missing.isEmpty
        else{throw Violation("badFile")}
        for id in ["Waterfront","CityKit"] {
          guard let sample=Bundle.module.url(forResource:id,withExtension:"felpack",subdirectory:"Resources")
          else{throw Violation("badFile")}
          let pack=try AssetPack(validating:AssetAdapter.read(sample,limit:AssetPack.limit))
          try PackAsset.validate(pack,reference:studio.words.en)
        }
        studio.switchLanguage()
        studio.presentMenu(.explore)
        desktop.window.contentView?.layoutSubtreeIfNeeded()
        for scene in PlayableCity.allCases {
          try autoreleasepool {
            for key in [scene.title]+scene.views {
              _=studio.words.text(key,true)
              _=studio.words.text(key,false)
            }
            let layout=try scene.layout()
            let graph=layout.graph
            graph.mobility.prime(graph,town:layout.city.town)
            guard graph.mobility.bytes>0 else{throw Violation("invalidRoute")}
          }
        }
        studio.presentMenu(.settings)
        desktop.window.contentView?.layoutSubtreeIfNeeded()
        studio.menuBack()
        studio.startOrResume()
        desktop.window.contentView?.layoutSubtreeIfNeeded()
        guard studio.menuPage==nil,studio.hasSession,studio.city.town.population==0,studio.autosaveLeaf=="Auto.fel",studio.words.missing.isEmpty else{throw Violation("badFile")}
        print("Player installation verified • Metal • menu • new city (0 residents) • English and Chinese • 2 asset packs • \(PlayableCity.allCases.count) city graphs • \(maps.count) maps")
        // Optional release qualification. Use the shipped loader and build
        // a playable world in this private session without writing a save,
        // changing recent documents or accepting a fallback generation.
        for path in CommandLine.arguments.dropFirst(2) {
          try autoreleasepool {
            let url=URL(fileURLWithPath:path)
            guard url.pathExtension.lowercased()=="fel" else{throw Violation("badFile")}
            let (city,recovered,world)=try WorldFile.recoverForPlay(url)
            guard !recovered,!studio.usesPlayerSettings else{throw Violation("badFile")}
            studio.paused=true
            studio.publishCity(city,world:world)
            desktop.window.contentView?.layoutSubtreeIfNeeded()
            guard studio.city.people.count==city.census.net,studio.city.tick==city.tick,
                  !studio.simulationRunning,studio.hasSession else{throw Violation("badFile")}
            print("Player opened \(url.lastPathComponent) • \(city.people.count) residents • tick \(city.tick)")
          }
        }
        return
      }
      #if !FELICITY_PLAYER
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--cad-bench" {
        Task { @MainActor in
          do {try await RoadLatency.run(device,blocks:Int(CommandLine.arguments[2]) ?? 42);exit(0)}
          catch{print(error);exit(1)}
        }
        app.run();return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--courtyard" {
        try AccessInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--expressway-check" {
        try ViaductInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count==3 && CommandLine.arguments[1]=="--practice-cards" {
        try FieldCamera.workshopCards(device,CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--materials-check" {
        try MaterialInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--stop-check" {
        try StopInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--climate-check" {
        try ClimateInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--fire-check" {
        try FireInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--aviation-check" {
        try AviationInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--interchange-check" {
        try TransferInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && ["--auto-lights","--inspect-lights"].contains(CommandLine.arguments[1]) {
        try AutoSignalInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--signal-check" {
        try SignalInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--cycle-check" {
        try CycleInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--street-life" {
        try StreetPortraits.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--hubs" {
        try StationInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--bridge-check" {
        try BridgeInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--port-check" {
        try HarborInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--campus-check" {
        try CampusInspection.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--fleet-run" {
        try BoulevardVerification.run(device,args:CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--gallery" {
        try GalleryVerification.run(device,URL(fileURLWithPath:CommandLine.arguments[2]));return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--bake-motors" {
        try MotorArchive().write(URL(fileURLWithPath:CommandLine.arguments[2]));return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--bake-fleet" {
        try StudioLight.bakeFleet(device,CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--bake-assets" {
        try StudioLight.bake(device,CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--road-audit" {
        try RoadSurvey.run(device,CommandLine.arguments);return
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--metro-render" {
        try UrbanVerification.run(device,folder:URL(fileURLWithPath:CommandLine.arguments[2]),blocks:CommandLine.arguments.count>3 ? Int(CommandLine.arguments[3]) ?? 42:42);return
      }
      if CommandLine.arguments.count==3 && ["--benchmark","--trace","--million-render"].contains(CommandLine.arguments[1]) {
        try ProfileRun.run(device,at:URL(fileURLWithPath:CommandLine.arguments[2]),trace:CommandLine.arguments[1]=="--trace");return
      }
      if CommandLine.arguments.contains("--motion-check") {
        try Verification.cameraMotion(device);return
      }
      if CommandLine.arguments.count==3 && CommandLine.arguments[1]=="--verify" {
        try Verification.run(device,at:URL(fileURLWithPath:CommandLine.arguments[2]));return
      }
      #endif
      let desktop=try Desktop(device,player:!Studio.runningCheck);app.delegate=desktop;desktop.show()
      if !documents.queued.isEmpty {desktop.application(app,open:documents.queued)}
      #if !FELICITY_PLAYER
      if CommandLine.arguments.dropFirst().first=="--input-check" {
        Task { @MainActor in
          do {try await InputInspection.run(desktop,CommandLine.arguments);exit(0)}
          catch{print(error);exit(1)}
        }
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--interface" {
        Task { @MainActor in
          do {try await InterfaceCheck.render(desktop,CommandLine.arguments);exit(0)}
          catch{print(error);exit(1)}
        }
      }
      if CommandLine.arguments.count>=3 && CommandLine.arguments[1]=="--live" {
        let args=CommandLine.arguments
        Task { @MainActor in
          do {try await LiveProfile.run(desktop,URL(fileURLWithPath:args[2]),blocks:args.count>3 ? Int(args[3]) ?? 42:42,
                   duration:args.count>4 ? clamp(Double(args[4]) ?? 10,3,600):10);exit(0)}
          catch{print(error);exit(1)}
        }
      }
      if CommandLine.arguments.contains("--smoke") {
        Task { @MainActor in
          do {try await Verification.smoke(desktop);exit(0)}
          catch{print(error);exit(1)}
        }
      }
      #endif
      withExtendedLifetime(desktop){app.run()}
    }catch{
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      if !Studio.runningCheck {report(.classify(error))}
      exit(1)
    }
  }
}
