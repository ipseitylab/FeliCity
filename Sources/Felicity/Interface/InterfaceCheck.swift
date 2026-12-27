import AppKit
import SwiftUI
import simd
import MetalKit
import ScreenCaptureKit
import FelicityContracts

/// Exercise the same NSHostingView and drawable as the interactive desktop.
/// Menu snapshots use only this process's window to include Liquid Glass.
/// No player documents, preferences or other windows are read.
@MainActor enum InterfaceCheck {
    static func render(_ desktop:Desktop,_ args:[String])async throws {
        let input=Set(args.dropFirst(3))
        let lang=input.contains("en"),small=input.contains("small")
        let service=input.first{$0.hasPrefix("city=")}
        let names=input.subtracting(["en","small",service ?? ""])
        func includes(_ item:String)->Bool {names.isEmpty || names.contains(item)}
        let folder=URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let s=desktop.studio
        s.paused=true;s.chinese = !lang
        let size=small ? CGSize(width:1010,height:700):CGSize(width:1512,height:955)
        desktop.window.setContentSize(size)
        func locate(_ node:NSView)->Surface? {
            if let v=node as? Surface {return v}
            for child in node.subviews {if let v=locate(child){return v}}
            return nil
        }
        try await Task.sleep(for:.milliseconds(220))
        guard let panel=desktop.window.contentView,let view=locate(panel) else{throw Violation("missing surface")}
        view.isPaused=true;view.autoResizeDrawable=false
        view.releaseDrawables()
        view.drawableSize=CGSize(width:panel.bounds.width*2,height:panel.bounds.height*2)
        (view.layer as? CAMetalLayer)?.displaySyncEnabled=false
        let initial=panel.bounds
        print("AppKit \(initial) • Metal \(view.drawableSize) • player data disabled")
        guard initial.width>=1009,initial.height>=699 else{throw Violation("incorrect window")}
        if names.contains("menu") || names.contains("menu-inline") {
            var inline=names.contains("menu-inline")
            // Liquid Glass only appears in the composited window. Capture this
            // process alone without requesting access to other apps or audio.
            if !inline {desktop.window.alphaValue=1;desktop.window.orderBack(nil)}
            s.hasSession=false
            s.inspectMap()
            let tick=s.city.tick
            func capture(_ page:MenuPage,_ name:String) async throws {
                s.presentMenu(page)
                if name=="reassign" {s.propose(KeyStroke(13),for:.firstPerson)}
                try await Task.sleep(for:.milliseconds(600))
                panel.layoutSubtreeIfNeeded()
                guard s.menuPage==page,!s.simulationRunning,s.city.tick==tick else{throw Violation("Menu "+page.rawValue)}
                var image:CGImage?
                if !inline {
                    do {
                        let content=try await SCShareableContent.currentProcess
                        guard let own=content.windows.first(where:{$0.windowID==CGWindowID(desktop.window.windowNumber)}) else{
                            throw Violation("Missing menu window")
                        }
                        let config=SCStreamConfiguration()
                        config.width=Int(own.frame.width);config.height=Int(own.frame.height)
                        config.ignoreShadowsSingleWindow=true;config.showsCursor=false
                        let filter=SCContentFilter(desktopIndependentWindow:own)
                        image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                    }catch{
                        print("Window compositor unavailable, checking the local UI bitmap · \(error.localizedDescription)")
                        inline=true
                    }
                }
                if image==nil {
                    // An offscreen host keeps Canvas layers in the same
                    // coordinate space as AppKit's bitmap backing store.
                    let form=GameMenu(s:s,page:page,bitmapPreview:true)
                        .frame(width:panel.bounds.width,height:panel.bounds.height)
                        .environment(\.locale,s.activeLocale).colorScheme(.dark)
                    let host=NSHostingView(rootView:form)
                    host.frame=panel.bounds
                    host.appearance=NSAppearance(named:.darkAqua)
                    host.layoutSubtreeIfNeeded()
                    _ = Verification.controls(host)
                    if page == .assets,s.previewAssetID != nil {
                        for _ in 0..<80 {
                            if s.checkedPreview==s.previewAssetID {break}
                            try await Task.sleep(for:.milliseconds(40))
                        }
                        guard s.checkedPreview==s.previewAssetID else{throw Violation("preview not ready")}
                    }
                    if name=="reassign" && s.keyConflict != KeyStroke(13) {throw Violation("missing swap")}
                    try await Task.sleep(for:.milliseconds(180))
                    image=Verification.controls(host)
                }
                guard let ui=image else{throw Violation("Menu view")}
                try StudioLight.png(ui,to:folder.appendingPathComponent(name+".png"))
            }
            for page in MenuPage.allCases {try await capture(page,page.rawValue)}
            s.hasSession=true
            for guide in GuidePage.allCases {
                s.guidePage=guide
                try await capture(.help,"guide-"+guide.rawValue)
            }
            s.guidePage = .district
            s.hasSession=false
            // Render long Unicode names and both recovery controls using
            // synthetic metadata. Never enumerate the player's documents.
            let moment=Date(timeIntervalSince1970:1_800_000_000)
            let versions=[SavedCity.Backup(id:1,modified:moment.addingTimeInterval(-90)),
                          SavedCity.Backup(id:2,modified:moment.addingTimeInterval(-180))]
            let mock=URL(fileURLWithPath:"/Cities/Archive",isDirectory:true)
            s.recentSaves=[
                SavedCity(url:mock.appending(path:"江畔 · Riverside, historical district and airport expansion.fel"),
                          modified:moment,primaryMissing:false,backups:versions),
                SavedCity(url:mock.appending(path:"南岸 · South Bank.fel"),modified:moment,
                          primaryMissing:true,backups:versions),
                SavedCity(url:mock.appending(path:"Harbour.fel"),modified:moment,primaryMissing:false,backups:[])
            ]
            try await capture(.saves,"save-recovery")
            try await capture(.home,"continue")
            s.recentSaves=[]
            s.showCityTours=true
            try await capture(.explore,"city-tours")
            s.showCityTours=false
            s.settingsTab=1
            try await capture(.settings,"display")
            s.settingsTab=2
            try await capture(.settings,"audio")
            s.settingsTab=3
            try await capture(.settings,"shortcuts")
            try await capture(.settings,"reassign")
            s.listen(for:nil);s.settingsTab=0
            let dir=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
            defer{try? FileManager.default.removeItem(at:dir)}
            s.packLibrary=PackLibrary(folder:dir)
            guard let source=Bundle.module.url(forResource:"Waterfront",withExtension:"felpack",subdirectory:"Resources")
            else{throw Violation("Missing sample")}
            let sample=try await s.packLibrary.install(source,reference:s.words.en)
            let count=s.city.art.count
            for entry in sample.manifest.entries {
                s.checkedPreview=nil;s.previewAssetID=sample.digest+entry.key
                try await capture(.assets,"preview-"+entry.kind.rawValue)
            }
            guard let kits=Bundle.module.url(forResource:"CityKit",withExtension:"felpack",subdirectory:"Resources")
            else{throw Violation("Missing CityKit")}
            let kit=try await s.packLibrary.install(kits,reference:s.words.en)
            s.presentMenu(.home)
            try await Task.sleep(for:.milliseconds(400))
            s.previewAssetID=nil
            try await capture(.assets,"preset-list")
            guard kit.presetNames.count==kit.manifest.entries.filter({$0.kind == .preset}).count
            else{throw Violation("Missing preset labels")}
            guard count==s.city.art.count,s.pendingMap==nil,s.words.overlay==nil else{throw Violation("Preview changed session")}
            guard s.words.missing.isEmpty else{throw Violation("Menu localization: \(s.words.missing)")}
            s.presentMenu()
            s.leaveMenu()
            guard s.menuPage==nil,s.paused,s.hasSession else{throw Violation("resume")}
            print("Menu • \(MenuPage.allCases.count) pages • \(s.activeLocale.identifier) • \(panel.bounds)")
            desktop.window.orderOut(nil)
            return
        }
        var saved=0
        func snapshot(_ key:String) async throws {
            if !includes(key){return}
            panel.layoutSubtreeIfNeeded()
            if s.draft.preview != nil {
                guard try s.renderer.draw(view,city:s.city,geometry:s.built.geometry,revision:s.revision,
                    waterRevision:s.waterRevision,mode:s.scaler,low:false,contours:s.tool == .terrain,
                    sunAngle:s.sun,ghost:s.draft.preview,ghostID:s.draftID,chinese:s.chinese) else{throw Violation("preview frame")}
            }
            try await Task.sleep(for:.milliseconds(260))
            try autoreleasepool{
                panel.layoutSubtreeIfNeeded()
                guard let ui=Verification.controls(panel) else{throw Violation("UI capture")}
                let location=folder.appendingPathComponent(key+".png")
                let ok=try s.renderer.draw(view,city:s.city,geometry:s.built.geometry,revision:s.revision,
                    waterRevision:s.waterRevision,mode:s.scaler,low:false,contours:s.tool == .terrain,sunAngle:s.sun,
                    capture:location,ui:ui,ghost:s.draft.preview,ghostID:s.draftID,site:s.showBuilding ? s.draft.building:nil,marine:s.atPort ? s.draft.marine:nil,layer:s.activeLayer,selection:s.mapPin,streets:s.activeLayer.needsGraph ? s.built.streets:nil,chinese:s.chinese)
                if !ok || s.failed || s.renderer.lastError != nil {throw Violation("capture "+key)}
                saved+=1
                print("HUD \(key) • \(ui.width)×\(ui.height) • \(s.renderer.used>>20) MiB")
                fflush(stdout)
            }
        }
        if names.contains(where:{$0.hasPrefix("panel-")}) {
            // Exercise the same window with a short inspector, dense data,
            // and several tools competing for space above the dock.
            s.inspectMap()
            for (page, name) in [(0,"municipal"),(2,"districts"),(3,"response"),(4,"utilities"),
                                 (5,"people"),(6,"economy"),(8,"news"),(9,"events")] {
                s.changeManagement(page)
                try await snapshot("panel-"+name)
                if name=="economy" {
                    for section in TradeSection.allCases where section != .quotations {
                        s.merchants.section=section
                        try await snapshot("panel-"+section.rawValue)
                    }
                }
            }
            s.changeTool(.terrain)
            try await snapshot("panel-terrain")
            s.ground.active=true
            try await snapshot("panel-ground")
            s.hydraulics.placing=true
            try await snapshot("panel-water")
            s.changeTool(.workshop)
            try await snapshot("panel-studio")
            s.changeTool(.survey)
            try await snapshot("panel-survey")
            s.changeTool(.road)
            s.pickInformation(.powerGrid)
            try await snapshot("panel-layers")
            s.acceptSection(BoulevardKit.cadTransit.section)
            s.builder=true
            try await snapshot("panel-edit-layers")
            s.chooseCivic(.site)
            s.chooseAsset(BuildingAsset(.telecom,.district,radio:.urbanNR))
            try await snapshot("panel-site-layers")
            s.dismissInformation()
            try await snapshot("panel-dense")
            let families:[(String,BuildingAsset)] = [
                ("homes",BuildingAsset(.affordable,.district)),
                ("shops",BuildingAsset(.retail,.district)),
                ("long",BuildingAsset(.prosecutorGeneral,.district)),
                ("offices",BuildingAsset(.prosecutorOffice,.local)),
                ("school",BuildingAsset(.seniorHigh,.regional)),
                ("memorial",BuildingAsset(.remembranceQuay)),
                ("landmarks",BuildingAsset(.apolloPlaza))
            ]
            for (name,asset) in families {
                s.chooseAsset(asset)
                try await snapshot("panel-"+name)
            }
            s.library.list = .search
            try await snapshot("panel-search-all")
            s.library.list = .family
            s.chooseCivic(.inspect)
            s.siteID=nil
            try await snapshot("panel-no-lot")
            if names.contains("panel-name") {
                s.city.town.displayName="江畔 · Riverside, historical district and airport expansion"
                s.dirty=true;s.version+=1
                try await snapshot("panel-name")
            }
            guard saved>0,s.words.missing.isEmpty else{throw Violation("Panel snapshots \(s.words.missing)")}
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("uni-")}) {
            try await universityChecks(s, show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("desk-")}) {
            try await overviewChecks(s,show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("leisure-")}) {
            try await leisureChecks(s,show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("view-")}) {
            s.inspectMap()
            s.sun=2.88;s.city.town.environment.solarClock=false
            if let lot=s.city.town.lots.first(where:{$0.kind == .office || $0.kind == .retail}) {
                s.viewRig.camera=Camera(focus:xyz(lot.center,s.city.land.h(lot.center)+2),yaw:0.57,pitch:0.72,range:260)
            }
            try await snapshot("view-city")
            let aerial=s.viewRig.camera
            s.runKey(.firstPerson)
            guard s.cameraMode == .walk,s.viewRig.camera.range==0 else{throw Violation("eye level")}
            try await snapshot("view-walk")
            s.runKey(.firstPerson)
            guard s.viewRig.camera==aerial else{throw Violation("return to city")}
            s.runKey(.camera)
            try await snapshot("view-angle")
            guard s.words.missing.isEmpty else{throw Violation("Views localization \(s.words.missing)")}
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("kit-")}) {
            try await kitChecks(s,show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("field-")}) {
            try await airportChecks(s,show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("court-")}) {
            try await courtChecks(s,show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if !names.isDisjoint(with:streetPages) {
            try await streetChecks(s,show:snapshot)
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["road-shelf","road-options","bridges","product-shelf","service-shelf","vehicle-shelf"]).isEmpty {
            s.changeTool(.road);s.panel=true;s.showMaps=false;s.message=""
            s.roadChoices()
            try await snapshot("road-shelf")
            guard let i=BoulevardKit.allCases.firstIndex(of:.cadViaduct) else{throw Violation("no viaduct")}
            s.optionBook?.select(i)
            guard s.section.elevation==11,s.optionBook==nil else{throw Violation("viaduct template")}
            s.roadTab=1;try await snapshot("road-options")
            WaterDesignEditor(s:s).systemField.open()
            try await snapshot("bridges")
            s.back()
            s.changeManagement(6)
            s.presentOptions(s.text("quarters"),Binding(get:{s.merchants.product},set:{s.merchants.product=$0}),Product.allCases,s.marketCard)
            try await snapshot("product-shelf")
            s.back()
            s.presentOptions(s.text("serviceEnvelope"),Binding(get:{s.engineer.service},set:{s.engineer.service=$0}),
                 Use.allCases.filter{$0.category==3}){s.useCard($0)}
            try await snapshot("service-shelf")
            s.back()
            s.presentOptions(s.text("exteriorBase"),Binding.constant(VehicleModel.cirrus),VehicleGroup.allCases.flatMap(\.items),s.modelCard)
            try await snapshot("vehicle-shelf")
            s.back();desktop.window.orderOut(nil);return
        }
        if !names.intersection(["choices-routes","choices-buses","choices-search","choices-service"]).isEmpty {
            s.changeManagement(1);s.lineType = .bus;s.transit.draftBody = .cityBus
            s.showMaps=false;s.panel=true;s.message=""
            let panel=TransitPanel(s:s)
            panel.modeField.open()
            guard let modes=s.optionBook,modes.visible.count==TransitKind.allCases.count-1 else{throw Violation("transit menu")}
            try await snapshot("choices-routes")
            modes.query=s.text("railConsole")
            guard modes.visible.count==1,let index=modes.visible.first else{throw Violation("route search")}
            try await snapshot("choices-search")
            modes.select(index)
            guard s.optionBook==nil,s.lineType == .subway else{throw Violation("route selection")}
            s.lineType = .bus;s.transit.draftBody = .cityBus
            ServiceStock(s:s,line:nil).stockField.open()
            guard let models=s.optionBook,let articulated=models.choices.firstIndex(where:{$0.name.contains(s.text("vehicle_articulated16"))}) else{throw Violation("models")}
            try await snapshot("choices-buses")
            models.select(articulated)
            guard s.optionBook==nil,s.transit.draftBody == .articulated16 else{throw Violation("body change")}
            s.changeManagement(7)
            s.presentOptions(s.text("selectService"),hint:s.text("chooseServiceHelp"),
                             Binding(get:{s.dispatcher.kind},set:{s.dispatcher.kind=$0}),CallKind.allCases,s.callCard)
            try await snapshot("choices-service")
            s.back()
            guard s.optionBook==nil,s.page==7,s.panel else{throw Violation("escape menu")}
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["access-road","access-brt","access-thin","access-builder","access-section","lane-speeds","speed-default","parking-rules"]).isEmpty {
            var base=try TransferInspection.sample(.crossStraight)
            base.plan=Plan()
            let style=Section.busRapidTransit(elevated:false)
            try base.plan.make(.straight,[[-580,0],[550,0]],style,base.land)
            for x:Float in [-128,100] {
                try base.plan.make(.straight,[[x,-305],[x,322]],.preset(.avenue),base.land)
            }
            try s.changeCity(base);s.paused=true;s.sun=3.83;s.changeTool(.traffic)
            s.dimensions=V2(Float(size.width),Float(size.height))
            s.viewRig.camera=Camera(focus:[-46,9,0],yaw:0.27,pitch:1.16,range:266)
            s.fleetPage = .controlRoom;s.showRights();s.chooseAccess([1,3])
            guard let part=s.rightSection,abs(part.limits.length-228)<0.08,
                  let lane=style.brtBerth(1)?.index else{throw Violation("access nodes")}
            s.focusLane(lane);s.toggleAccess(lane,.rescue)
            try await s.waitForEdits()
            guard s.rightSection?.permission(lane).allowed.allows(.rescue)==true else{throw Violation("access change")}
            try await snapshot("access-brt")
            if !names.intersection(["lane-speeds","speed-default","parking-rules"]).isEmpty {
                s.showSpeeds();s.setSpeed(lane,75)
                try await s.waitForEdits()
                guard s.rightSection?.speed(lane)==75,s.director.source?.lane==lane,
                      s.rightSection?.limits==part.limits,s.rightSection?.permission(lane).canDispatch==true
                else{throw Violation("lane speed selection")}
                try await snapshot("lane-speeds")
                s.director.editTemplate=true;s.director.speedUnit = .imperial
                try await snapshot("speed-default")
                s.showSection(.parkingRules);s.chooseAccess([-128,94])
                s.toggleParking(1);try await s.waitForEdits()
                try await snapshot("parking-rules")
                s.showRights();s.chooseAccess([1,3]);s.focusLane(lane)
            }
            if names.contains("access-section") {
                s.showSection(.segmentPolicy)
                s.editRun{$0.speed=55}
                try await s.waitForEdits()
                guard s.selectedOrder?.speed==55,s.rightSection?.limits==part.limits,
                      s.rightSection?.permission(lane).allowed.allows(.rescue)==true,
                      s.director.source?.lane==lane else{throw Violation("lost lane selection")}
                try await snapshot("access-section")
                s.showRights()
            }
            s.viewRig.camera=Camera(focus:[-28,10,-45],yaw:2.64,pitch:0.59,range:386)
            s.chooseAccess([-128,94])
            try await snapshot("access-road")
            s.viewRig.camera=Camera(focus:[-405,17,-15],yaw:4.68,pitch:0.8,range:480)
            s.chooseAccess([-368,2])
            guard s.rightSection?.permission(lane).allowed.allows(.rescue)==false else{throw Violation("access spill")}
            try await snapshot("access-thin")
            s.changeTool(.road);s.acceptSection(Section.busRapidTransit(elevated:true))
            s.section.openStrips();s.builder=true
            try await snapshot("access-builder")
            return
        }
        if !names.intersection(["profile-edit","profile-built","profile-bank","range-preview","range-upgrade"]).isEmpty {
            var base=try TransferInspection.sample(.crossStraight)
            base.plan=Plan()
            try base.plan.make(.straight,[[-240,-550],[-240,570]],.preset(.street),base.land)
            try s.changeCity(base);s.paused=true;s.sun=3.83;s.changeTool(.road)
            s.changeMode(.engineered)
            s.section=Section.preset(.avenue)
            s.dimensions=V2(Float(size.width),Float(size.height))
            s.viewRig.camera=Camera(focus:[-170,11,22],yaw:0.05,pitch:0.79,range:1480)
            s.alignment=EngineeredRoute(stakes:[
                .init(point:[-690,9.32,-5]),.init(point:[-480,15,50],incoming:.reinforcedBank),
                .init(point:[-255,23,85],incoming:.manualDeck),.init(point:[-85,18,60],incoming:.manualDeck),
                .init(point:[109,8,25],incoming:.retainingFace),.init(point:[400,-3,65],incoming:.coveredBore),
                .init(point:[630,9.32,53],incoming:.coveredBore)])
            s.selectStake(3)
            try await s.waitForEdits()
            try await snapshot("profile-edit")
            guard let planned=s.draft.preview,s.draft.problem==nil else{throw Violation(s.draft.problem ?? "profile preview")}
            s.buildProfile();try await s.waitForEdits()
            guard s.city.plan==planned.candidate else{throw Violation("profile commit")}
            s.changeTool(.camera);s.panel=false
            s.viewRig.camera=Camera(focus:[-15,13,50],yaw:0.4,pitch:0.35,range:640)
            try await snapshot("profile-built")
            s.viewRig.camera=Camera(focus:[-477,13,50],yaw:0.65,pitch:0.20,range:148)
            try await snapshot("profile-bank")
            s.changeTool(.road);s.changeMode(.replace)
            s.editExtent = .customSection;s.roadLevel = .raisedRoad
            s.viewRig.camera=Camera(focus:[-333,17,58],yaw:0,pitch:1.13,range:580)
            s.section=Section.preset(.freeway)
            let lens=Projection(camera:s.viewRig.camera,size:s.dimensions)
            let axis=Chainage(planned.candidate.roads[1].path)
            for m:Float in [285,530] {
                guard let screen=lens.point(axis.point(m)) else{throw Violation("projection")}
                s.pointer(screen,size:s.dimensions,bypass:true)
                if m==285 {s.click()}
            }
            try await s.waitForEdits()
            try await snapshot("range-preview")
            guard let cut=s.draft.preview,cut.price>0,s.draft.problem==nil,abs(cut.survey.meters-245)<2 else{throw Violation(s.draft.problem ?? "range")}
            s.click();try await s.waitForEdits()
            guard s.city.plan==cut.candidate else{throw Violation("range commit")}
            s.changeTool(.camera);s.panel=false
            try await snapshot("range-upgrade")
            s.move(true);try await s.waitForEdits()
            guard s.city.plan==planned.candidate else{throw Violation("undo range")}
            desktop.window.orderOut(nil);return
        }
        if names.contains(where:{$0.hasPrefix("hub-")}) {
            try await checkHubs(desktop,size,names,snapshot)
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["cross-kit","cross-preview","cross-edit","cross-remove","cross-anchors"]).isEmpty {
            func settle()async throws {
                for _ in 0..<500 {
                    if !s.busy && s.previewWork==nil && !s.draft.awaitingPreview {return}
                    try await Task.sleep(for:.milliseconds(22))
                }
                throw Violation("preview timeout")
            }
            let base=try TransferInspection.sample(.crossStraight)
            try s.changeCity(base)
            s.paused=true;s.message="";s.showMaps=false;s.sun=3.83;s.panel=true
            s.viewRig.camera=Camera(focus:[0,14,0],yaw:-0.28,pitch:1.03,range:817)
            s.changeTool(.traffic);s.selectDeck(2)
            guard let x=s.built.net.crossings.first else{throw Violation("no span")}
            let field=TransferChooser(s:s,design:Binding(get:{.crossStraight},set:{s.beginTransfer(x,$0)})).field
            field.open()
            try await snapshot("cross-kit")
            s.optionBook?.select(4)
            try await settle()
            try await snapshot("cross-preview")
            guard let next=s.draft.preview?.candidate,s.draft.problem==nil,next.roads.count==10 else{throw Violation(s.draft.problem ?? "preview")}
            s.confirmRamp();try await settle()
            guard s.city.plan==next else{throw Violation("crossing commit")}
            s.selectDeck(2)
            try await snapshot("cross-edit")
            guard let branch=s.city.plan.roads.first(where:{$0.connector?.bend?.form == .rightSlip}) else{throw Violation("rightSlip")}
            s.beginRamp(branch.id)
            guard let connector=branch.connector else{throw Violation("branch")}
            s.moveTie(connector.lower,connector.lowAt+15)
            try await settle()
            try await snapshot("cross-anchors")
            guard s.draft.problem==nil else{throw Violation(s.draft.problem!)}
            s.back()
            guard s.director.stack==nil && s.city.plan==next else{throw Violation("escape")}
            s.selectDeck(1)
            s.beginTransfer(x,.crossStraight)
            try await settle()
            try await snapshot("cross-remove")
            s.confirmRamp();try await settle()
            guard s.city.plan.roads.count==2 else{throw Violation("remove")}
            s.move(true);try await settle()
            guard s.city.plan==next else{throw Violation("undo")}
            s.move(false);try await settle()
            guard s.city.plan.roads.count==2 else{throw Violation("redo")}
            print("Crossing 2 → 10 → 2 • previews, anchor edit, escape, undo and redo verified")
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["deck-kit","deck-preview","deck-connections","deck-anchor","divider"]).isEmpty {

            func waitForWork()async throws {
                for _ in 0..<300 {
                    if !s.busy && s.previewWork==nil && !s.draft.awaitingPreview {return}
                    try await Task.sleep(for:.milliseconds(25))
                }
                throw Violation("preview timeout")
            }
            let base=try ViaductInspection.sample(stage:false)
            try s.changeCity(base)
            s.paused=true;s.message="";s.showMaps=false
            s.sun=3.81;s.viewRig.camera=Camera(focus:[-303,11,-307],yaw:0.71,pitch:0.52,range:172)
            s.changeTool(.road);s.acceptSection(BoulevardKit.cadViaduct.section)
            guard s.section.elevation==11 else{throw Violation("lowered")}
            try await snapshot("deck-kit")
            s.changeTool(.traffic);s.selectDeck(1)
            s.beginRamp(nil)
            try await waitForWork()
            try await snapshot("deck-preview")
            guard let next=s.draft.preview?.candidate,s.draft.problem==nil else{throw Violation(s.draft.problem ?? "missing preview")}
            s.confirmRamp();try await waitForWork()
            guard s.city.plan==next,let ramp=next.roads.first(where:{$0.connector != nil}),let r=ramp.connector else{throw Violation("wrong deck")}
            s.selectDeck(1)
            try await snapshot("deck-connections")
            s.beginRamp(ramp.id)
            s.director.pickRampHost=1
            let axis=Chainage(s.city.plan.roads[0].path)
            s.trafficClick(axis.point(r.lowAt+12).plane)
            s.alterRamp{$0.high+=36}
            try await waitForWork()
            try await snapshot("deck-anchor")
            guard s.draft.problem==nil else{throw Violation(s.draft.problem!)}
            s.confirmRamp();try await waitForWork()
            let adjusted=s.city.plan
            guard adjusted.roads.first(where:{$0.id==ramp.id})?.connector?.adjusted==true else{throw Violation("anchor commit")}
            s.move(true);try await waitForWork()
            guard s.city.plan==next else{throw Violation("undo anchors")}
            s.move(false);try await waitForWork()
            guard s.city.plan==adjusted else{throw Violation("redo anchors")}
            s.selectDeck(1)
            s.startOpening(adjusted.roads[0]);s.trafficClick(axis.point(545).plane)
            s.viewRig.camera=Camera(focus:axis.point(545),yaw:-1.06,pitch:0.14,range:32)
            try await snapshot("divider")
            s.applyOpening()
            try await waitForWork()
            guard s.city.plan.roads[0].openings?.count==1 else{throw Violation("opening commit")}
            s.startOpening(s.city.plan.roads[0]);s.back()
            guard s.director.turnSlot==nil else{throw Violation("escape")}
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["rail-metro","rail-120","rail-350","rail-services","rail-board"]).isEmpty {

            let hub=try StationInspection.junction()
            try s.changeCity(hub)
            s.paused=true;s.message="";s.sun=3.7;s.showMaps=false
            s.changeManagement(1)
            s.chooseRail(.railMetro)
            guard s.lineType == .subway,s.trackEditing else{throw Violation("metro switch")}
            try await snapshot("rail-metro")
            s.chooseRail(.railConventional)
            guard s.lineType == .train,s.transit.draftBody == .standard120,!s.trackEditing else{throw Violation("regional switch")}
            try await snapshot("rail-120")
            s.chooseRail(.railHigh,stock:.fast350)
            guard s.trackEditing,s.transit.edit,s.transit.expressSpeed==350 else{throw Violation("express switch")}
            s.metroPoint([-673,255]);s.metroPoint([676,255])
            guard s.transit.proposal?.express == .fast350 else{throw Violation(s.transit.problem ?? "no express")}
            s.viewRig.camera=Camera(focus:xyz([-247,170],6),yaw:0.08,pitch:1.04,range:1850)
            guard s.transit.proposal?.stations.filter({$0.border != nil}).count==2 else{throw Violation("missing exits")}
            try await snapshot("rail-350")
            s.buildMetro()
            for _ in 0..<480 where s.busy {try await Task.sleep(for:.milliseconds(25))}
            guard !s.busy,let service=s.city.town.lines.last,service.body == .fast350,service.route != nil,
                  service.dispatches != nil else{throw Violation(s.message.isEmpty ? "cannot build":s.message)}
            s.chooseRail(.railHigh,select:service)
            guard s.city.town.gateways?.filter({$0.railGate != nil}).count==2 else{throw Violation("rail links")}
            s.viewRig.camera=Camera(focus:xyz([66,255],6),yaw:0.2,pitch:0.78,range:434)
            try await snapshot("rail-services")
            s.transit.fleetTab=1
            s.selectTransitSite(1,service)
            try await snapshot("rail-board")
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["fire-disaster","fire-incident","fire-units"]).isEmpty {

            var base=try FireInspection.sample()
            base.town.environment.dryHours=359
            base.town.environment.saturation=0.12
            base.town.environment.temperature=34
            try s.changeCity(base)
            s.paused=true;s.message="";s.sun=3.5;s.showMaps=false
            s.changeManagement(3);s.hazard = .structureBlaze;s.armed=true;s.radius=36
            s.regionalClick(base.town.lots[2].center)
            guard s.city.town.environment.fires?.active==1,!s.armed else{throw Violation("ignite")}
            s.move(true)
            guard s.city.town.environment.fires?.active==0 else{throw Violation("undo fire")}
            s.move(false)
            guard s.city.town.environment.fires?.active==1 else{throw Violation("redo fire")}
            try await snapshot("fire-disaster")
            var c=s.city
            var journal=CivicJournal()
            try c.departments(s.built.streets,book:&journal)
            c.deploy(s.built.streets)
            for _ in 0..<550 {
                c.tickTraffic(0.1,s.built.streets)
                if c.traffic.running.contains(where:{($0.driver?.dwell ?? 0)>1}) {break}
            }
            c.rig.camera=Camera(focus:[-112,27,33],yaw:2.32,pitch:0.31,range:85)
            c.tick=1611
            try s.changeCity(c)
            s.paused=true;s.message="";s.changeManagement(7);s.siteID=nil;s.dispatcher.kind = .fireEngine
            try await snapshot("fire-incident")
            s.showGarage(task:.rescueAirDuty)
            try await snapshot("fire-units")
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["airport-service","airport-airframes","airport-freight","airport-flows"]).isEmpty {
            let city=try AviationInspection.build()
            try s.changeCity(city)
            s.openActivity(.campuses);s.pickCampus(city.town.estates[2],tab:.runCampus)
            s.viewRig.camera=city.rig.camera
            s.viewRig.camera.focus.x-=55
            try await snapshot("airport-service")
            s.campus.airPage = .aircraftLibrary;s.campus.aircraft = .doubleDeckJet
            try await snapshot("airport-airframes")
            s.campus.airPage = .flightControls;s.campus.carrier=4
            try await snapshot("airport-freight")
            s.campus.airPage = .terminalFlow
            try await snapshot("airport-flows")
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["industry-antitrust","industry-ai","industry-knowledge","industry-creative","industry-chip","industry-wind","industry-rules","industry-supply","industry-zone","industry-build","works-plan","works-ledger","works-setup","works-retrofit","policy-hail","policy-screen","policy-city","policy-ward","lens-price","lens-geology","lens-clean","lens-supply","lens-home"]).isEmpty {
            let sample=try CityGenerator.layout(blocks:9)
            var city=sample.city
            for _ in 0..<4 {_=try city.advanceClock(sample.graph,network:sample.network)}
            try s.changeCity(city)
            s.paused=true;s.message="";s.sun=3.2;s.showMaps=false
            s.viewRig.camera=Camera(focus:xyz(city.town.lots[city.town.lots.count/2].center,9),yaw:0.02,pitch:1.12,range:1045)
            if names.contains(where:{$0.hasPrefix("industry-")}) {
                guard let plant=city.town.lots.first(where:{$0.kind == .works && $0.product == .steel}) else{throw Violation("No steel plant")}
                s.viewRig.camera=Camera(focus:xyz(plant.center,9),yaw:0.12,pitch:1.16,range:785)
                s.chooseCivic(.zoneUpgrade);s.changeBase(.works);s.planning.focus = .agricultural
                s.planning.method = .zonePolygon;s.panel=true
                s.draft.cursor=plant.center
                s.planning.programTab=true
                try await snapshot("industry-zone")
                s.planning.focus=nil
                s.planning.production=ProductionDistrict(family:.carChain,stage:.steel)
                s.pickInformation(.windField)
                try await snapshot("industry-wind")
                s.pollutionPolicy()
                s.pollutionPolicy()
                guard s.panel,s.lawTab==8,s.activeLayer == .windField else{throw Violation("Pollution panel")}
                s.adopt(.environment(nil,[],[.stackScrubbers,.noiseControl]))
                try await snapshot("industry-rules")
                s.panel=false
                s.inspectChain(plant,.supplier)
                try await snapshot("industry-supply")
                s.dismissInformation()
                s.chooseCivic(.zoneUpgrade);s.changeBase(.office);s.panel=true;s.planning.programTab=false
                s.planning.focus = .chipDesign
                try await snapshot("industry-knowledge")
                s.planning.focus = .modelLab
                try await snapshot("industry-ai")
                s.planning.focus = .creativeStudio
                try await snapshot("industry-creative")
                s.changeBase(.works);s.planning.focus = .chipPark;s.planning.programTab=true
                try await snapshot("industry-chip")
                s.placeIndividual(.evFactory);s.panel=true
                try await snapshot("industry-build")
                if names.contains("industry-antitrust") {
                    let firms:[SpecialUse]=[.internetHub,.modelLab,.aiStudio,.cloudDistrict,.mobilePay]
                    let offices=city.town.lots.indices.filter{city.town.lots[$0].kind.primary == .business}
                    for (i,branch) in zip(offices,firms) {
                        try s.city.town.lots[i].specialize(branch,hour:city.town.hour)
                        var firm=Enterprise()
                        firm.control=CompanyControl(parent:1,dailyLocal:1_204_000,measured:branch.product(1))
                        s.city.town.lots[i].enterprise=firm
                    }
                    s.competitionPolicy(group:1)
                    try await snapshot("industry-antitrust")
                }
                guard s.words.missing.isEmpty else{throw Violation("Industry map localization \(s.words.missing)")}
                desktop.window.orderOut(nil);return
            }
            if names.contains(where:{$0.hasPrefix("works-")}) {
                s.chooseCivic(.zoneUpgrade);s.changeBase(.works)
                s.planning.method = .zonePolygon
                s.planning.production=ProductionDistrict(family:.carChain,terms:.districtContracts)
                s.planning.programTab=true
                try await snapshot("works-plan")
                s.planning.production.family=nil
                s.planning.production.equipment=WorksProcess(units:[.flueFilter,.waterLoop])
                try await snapshot("works-setup")
                guard let factory=s.city.town.lots.first(where:{$0.kind == .works && $0.product == .steel}) else {
                    throw Violation("No steel plant")
                }
                s.selectFacility(factory.id);s.planning.inspectProduction=true
                s.viewRig.camera.yaw=0.35;s.viewRig.camera.pitch=0.65
                try await snapshot("works-ledger")
                if names.contains("works-retrofit") {
                    let balance=s.city.town.balance,charge=WorksProcess.clean.price(after:factory.process)
                    s.modifyLot({$0.equipment = .clean},cost:charge)
                    try await s.waitForEdits()
                    guard let i=s.siteIndex,s.city.town.lots[i].process == .clean else{throw Violation("Industrial retrofit \(s.message)")}
                    s.viewRig.camera.range=51;s.viewRig.camera.pitch=0.55
                    s.viewRig.camera.focus=xyz(factory.center,city.land.h(factory.center)+6)
                    try await snapshot("works-retrofit")
                    guard s.city.town.unlimited || s.city.town.balance==balance-charge else{throw Violation("Industrial cost")}
                    s.move(true);try await s.waitForEdits()
                    guard s.city.town.lots[i].process==factory.process,s.city.town.balance==balance else{throw Violation("Industrial undo")}
                }
                guard s.words.missing.isEmpty else{throw Violation("Production localization \(s.words.missing)")}
                desktop.window.orderOut(nil);return
            }
            s.openActivity(.cityLaw);s.cityWide=true;s.lawTab=0
            try await snapshot("policy-city")
            s.cityWide=false;try await snapshot("policy-ward")
            s.cityWide=true;s.lawTab=5
            var fare=s.city.town.cityPolicy.fare
            fare.network.allowOutside=true
            s.adopt(.hire(s.city.town.cityPolicy.fare,fare))
            try await snapshot("policy-hail")
            s.lawTab=6;s.adopt(.security(false,true))
            try await snapshot("policy-screen")
            s.panel=false
            for (name,key) in [("price",ServiceLayer.parcelPrice),("geology",.geology),("clean",.cleanliness),("supply",.provision)] {
                s.pickInformation(key)
                if key == .geology {s.locateEconomicSite()}
                else{
                    let lots=s.city.town.lots
                    let test=lots.first{$0.kind == .works} ?? lots.first{$0.trading} ?? lots[0]
                    s.viewRig.camera=Camera(focus:xyz(test.center,7),yaw:0.2,pitch:1.05,range:840)
                    s.draft=Draft(cursor:test.center);s.click()
                    guard s.mapPin==test.center else{throw Violation("lens sample")}
                }
                try await snapshot("lens-"+name)
                if key == .provision,let home=s.city.town.lots.first(where:{$0.housing>0 && $0.residents>0}) {
                    s.viewRig.camera=Camera(focus:xyz(home.center,7),yaw:0.2,pitch:1.08,range:536)
                    s.draft=Draft(cursor:home.center);s.click()
                    try await snapshot("lens-home")
                }
            }
            s.back()
            guard !s.samplingMap,s.activeLayer == .normal else{throw Violation("lens dismissal")}
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["lens-attainment","lens-nursery","lens-primary","lens-junior","lens-senior","lens-police","lens-fire","lens-internet","lens-calls","lens-traffic","lens-closed","radio-tray","radio-site"]).isEmpty {
            var town=try CampusInspection.build()
            let towers=town.town.lots.indices.filter{town.town.lots[$0].kind == .telecom}
            guard let first=towers.first else{throw Violation("coverage fixture")}
            let technologies:[ExchangeNode]=[.urbanNR,.voiceGSM,.packetUMTS,.municipalWiFi,.urbanNR]
            for (k,i) in towers.enumerated() {
                let node=technologies[k%technologies.count]
                town.town.lots[i].plant=Engineering(transceiver:node)
            }
            try CampusInspection.advance(&town,hours:7)
            try s.changeCity(town);s.inspectMap()
            s.viewRig.camera=Camera(focus:[-93,9,181],yaw:0.22,pitch:1.04,range:1169)
            for (name,key) in [("police",ServiceLayer.police),("fire",.fire),("internet",.internet),("calls",.calls),("traffic",.congestion),("attainment",.attainment),("nursery",.preschool),("primary",.primary),("junior",.junior),("senior",.senior)] {
                s.pickInformation(key)
                guard s.activeLayer==key else{throw Violation("layer pick")}
                try await snapshot("lens-"+name)
            }
            s.back()
            guard s.activeLayer == .normal,!s.showInformation else{throw Violation("layer close")}
            try await snapshot("lens-closed")
            s.openActivity(.construct)
            s.chooseAsset(BuildingAsset(.telecom,.district,radio:.urbanNR))
            guard s.activeLayer == .internet else{throw Violation("coverage preview")}
            try await snapshot("radio-tray")
            s.chooseAsset(BuildingAsset(.telecom,.local,radio:.voiceGSM))
            guard s.activeLayer == .calls else{throw Violation("voice preview")}
            s.selectFacility(town.town.lots[first].id)
            s.pickInformation(.internet)
            try await snapshot("radio-site")
            desktop.window.orderOut(nil);return
        }
        if PlayableCity.allCases.contains(where:{names.contains("play-"+$0.rawValue)}) {

            var saves=Set<String>()
            for example in PlayableCity.allCases {
                let name="play-"+example.rawValue
                guard includes(name) else{continue}
                try s.enterExample(example,example.read())
                s.paused=true
                guard s.marks.count==example.views.count, !s.panel,s.inspecting,
                      s.city.people.validReservations,saves.insert(s.autosaveLeaf).inserted else{throw Violation("badFile")}
                try await snapshot(name)
            }
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["region-patch","region-fine","region-world"]).isEmpty {
            var city=City(land:Land.valley(),plan:Plan())
            let a=V2(-4352,-3072)
            city.land.paint(.raise,from:a+V2(-215,-9),to:a+V2(231,16),radius:127,strength:63)
            city.land.paint(.lower,from:a+V2(75,-112),to:a+V2(310,52),radius:59,strength:32)
            city.rig.camera=Camera(focus:xyz(a,city.land.h(a)),yaw:0.35,pitch:0.83,range:616)
            try s.changeCity(city)
            s.paused=true;s.message="";s.sun=0.91;s.showMaps=false;s.panel=false
            for (key,distance) in [("region-fine",616),("region-patch",2650),("region-world",5100)] where includes(key) {
                s.viewRig.camera.range=Float(distance)
                try await snapshot(key)
                guard let scene=s.renderer.scene,scene.datum.heights.aliases(scene.regionalAtlas),
                      scene.patches.pages>0 else{throw Violation("regional buffer ownership")}
                print("Survey shared \(scene.regionalAtlas.length) B • edits \(scene.patches.storage.length) B • fine \(s.renderer.finePages)")
            }
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["inlet","effluent","river-control","region-open"]).isEmpty {
            var city=City(land:WatershedCheck.ground(),plan:Plan())
            try city.plan.make(.straight,[[-9,-272],[-9,335]],.preset(.street),city.land)
            city.rig.camera=Camera(focus:[-112,3,0],yaw:0.46,pitch:0.87,range:317)
            let net=try Network(city.plan,land:city.land)
            let g=StreetGraph(city.plan,net)
            try city.town.zone([-34,101],as:.waterworks,in:0,net:net,streets:g,land:city.land,instant:true,edition:.regional)
            try s.changeCity(city)
            s.showDistrict=false;s.paused=true;s.message="";s.sun=0.95;s.showMaps=false
            s.chooseCivic(.site)
            for (name,asset) in [("inlet",BuildingAsset(.waterworks,.regional)),("effluent",BuildingAsset(.treatment,.district))] {
                s.chooseAsset(asset)
                let position=V2(-35,0)
                var work=Draft(building:s.projectSite(position),cursor:position)
                work.flow=s.flowGuide(work)
                guard work.building?.valid==true,work.flow?.tap != nil,(work.flow?.upper.count ?? 0)>3,
                      (work.flow?.lower.count ?? 0)>3 else{throw Violation("flow overlay "+(work.building?.issue ?? name))}
                if name=="effluent" && work.flow?.danger != true {throw Violation("undetected intake")}
                s.draft=work
                try await snapshot(name)
            }
            s.changeTool(.terrain);s.hydraulics.placing=true;s.hydraulics.type = .spillway
            s.stroke=V2(-187,6)
            var proposal=Draft(cursor:[-64,6]);proposal.flow=s.flowGuide(proposal);s.draft=proposal
            try await snapshot("river-control")
            s.cancel();s.toggleMap();s.atlasPoint=[-7390,-5630]
            if includes("region-open"){try await Task.sleep(for:.milliseconds(540))}
            try await snapshot("region-open")
            desktop.window.orderOut(nil);return
        }
        if !names.isDisjoint(with:["road-rise","road-dip","road-approach","road-portal"]) {
            let land=Land(bed:[Float](repeating:8,count:Land.count),water:[V4](repeating:.zero,count:Land.count))
            try s.changeCity(City(land:land,plan:Plan()))
            s.paused=true;s.showMaps=false;s.sun=0.95
            s.changeTool(.road);s.changeMode(.straight);s.section = .preset(.avenue)
            s.draft=Draft(cursor:[-380,0]);s.click()
            for (end,steps,key) in [(-200,3,"road-rise"),(-100,0,""),(20,-3,""),(180,-4,"road-dip"),(320,0,"")] {
                for _ in 0..<abs(steps) {s.runKey(steps>0 ? .higher:.lower)}
                let p=V2(Float(end),0),points=s.anchors+[p]
                s.viewRig.camera=Camera(focus:xyz(p-[80,0],9),yaw:0.36,pitch:0.56,range:275)
                s.queuePreview(points,Draft(cursor:p))
                try await s.waitForEdits()
                guard let preview=s.draft.preview,s.draft.problem==nil else{throw Violation(s.draft.problem ?? "road elevation")}
                if !key.isEmpty {try await snapshot(key)}
                s.click();try await s.waitForEdits()
                guard s.city.plan==preview.candidate else{throw Violation("grade preview changed")}
            }
            s.inspectMap()
            s.viewRig.camera=Camera(focus:[-293,11,0],yaw:0.48,pitch:0.24,range:108)
            try await snapshot("road-approach")
            s.viewRig.camera=Camera(focus:[132,1,0],yaw:1.35,pitch:0.32,range:92)
            try await snapshot("road-portal")
            desktop.window.orderOut(nil);return
        }
        if !input.contains("harbor"),!names.intersection(["span","bore","low-bridge","river-a","river-b","ridge","river-wide","bank"]).isEmpty {
            var c=City(land:WatershedCheck.ground(),plan:Plan())
            c.rig.camera=Camera(focus:[-70,14,0],yaw:0.04,pitch:0.89,range:621)
            try s.changeCity(c)
            s.paused=true;s.message="";s.showMaps=false;s.sun=0.95;s.panel=true
            s.changeTool(.road);s.changeMode(.straight)
            let section=BoulevardKit.cadMobility.section
            s.section=section
            let points=WatershedCheck.route
            s.anchors=[points[0]]
            try c.plan.make(.straight,points,section,c.land)
            let preview=try Preview(city:s.city,next:c.plan,base:s.built.net,erase:false)
            guard preview.survey.civil.lines.count==2 else{throw Violation("crossings")}
            s.draft=Draft(preview:preview,cursor:points.last,paths:preview.paths,survey:preview.survey)
            s.draftID &+= 1
            try await snapshot("span")
            s.cancel();s.changeTool(.city)
            try s.changeCity(c)
            s.panel=false;s.paused=true;s.message="";s.sun=0.92
            for (name,camera) in [
                ("bore",Camera(focus:[74,11,0],yaw:1.69,pitch:0.14,range:56)),
                ("ridge",Camera(focus:[86,17,0],yaw:1.17,pitch:0.53,range:161)),
                ("low-bridge",Camera(focus:[-149,5,2],yaw:0.64,pitch:0.14,range:83)),
                ("river-wide",Camera(focus:[-123,5,0],yaw:0.68,pitch:0.87,range:335)),
                ("bank",Camera(focus:[-91,1,108],yaw:-0.08,pitch:1.09,range:92)),
                ("river-a",Camera(focus:[-117,1,72],yaw:0.17,pitch:0.62,range:88)),
                ("river-b",Camera(focus:[-117,1,72],yaw:0.17,pitch:0.62,range:88))] where includes(name) {
                s.viewRig.camera=camera
                try await snapshot(name)
            }
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["city-pulse","job-market","private-fleet","gallery","local-survey"]).isEmpty {
            try s.enterExample(.academy,PlayableCity.academy.read())
            s.paused=true;s.message=""
            s.showSense(.opportunity)
            guard let survey=s.city.town.outlook,survey.valid,survey.city.residents==s.city.town.population else{throw Violation("outlook")}
            try await snapshot("city-pulse")
            let area=survey.districts.indices.max(by:{survey.districts[$0].residents<survey.districts[$1].residents}) ?? 0
            s.showSense(.security,district:area)
            try await snapshot("local-survey")
            s.changeManagement(4)
            try await snapshot("gallery")
            s.showGarage(task:.taxiDuty);s.cabDetails=true
            try await snapshot("private-fleet")
            s.changeManagement(5)
            if let p=s.city.people.first{s.observe(p.number)}
            try await snapshot("job-market")
            desktop.window.orderOut(nil)
            return
        }
        if input.contains("harbor") {
            try s.enterExample(.harbor,PlayableCity.harbor.read())
            s.showMaps=false;s.paused=true;s.panel=true;s.sun=3.58
            s.openActivity(.waterfront)
            guard s.atPort,s.portDistrict != nil else{throw Violation("invalidHarbor")}
            s.marine.module = .oceanTerminal
            try await snapshot("yard")
            s.harborMode(.portRoutes)
            s.marine.bay=3;s.viewRig.camera=s.city.rig.marks[2]
            try await snapshot("routes")
            s.harborMode(.portAccounts)
            s.viewRig.camera=s.city.rig.marks[0]
            try await snapshot("manifest")
            s.harborMode(.portSpans)
            s.marine.bridge=s.city.town.waterfront.bridges.first?.id
            s.viewRig.camera=s.city.rig.marks[4]
            try await snapshot("span")
            s.selectPort(2);s.harborMode(.portYard,placing:true)
            s.marine.module = .netFarm
            s.viewRig.camera=s.city.rig.marks[3]
            let xy=V2(113,1430)
            s.draft=Draft(cursor:xy)
            s.draft.marine=s.harborPreview(xy)
            guard s.draft.marine?.platform != nil,s.draft.marine?.issue==nil else{throw Violation("preview")}
            try await snapshot("port-ghost")
            s.back()
            guard !s.marine.active else{throw Violation("berthBusy")}
            s.back()
            guard s.inspecting else{throw Violation("escape")}
            desktop.window.orderOut(nil)
            return
        }
        if let campus=input.first(where:{$0.hasPrefix("lab=")}) {
            try s.changeCity(WorldFile.read(URL(fileURLWithPath:String(campus.dropFirst(4)))))
            s.showMaps=false;s.paused=true;s.panel=true;s.sun=3.58
            let groups=s.city.town.estates
            guard groups.count==3 else{throw Violation("invalidCampus")}
            s.openActivity(.campuses);s.setEstateTool(.chooseGround);s.campus.selected=nil
            try await snapshot("ground")
            s.pickCampus(groups[0])
            s.viewRig.camera.focus.x-=78
            try await snapshot("units")
            s.selectUnit(.specialistClinic)
            s.campus.placement.clinic = .cardiology
            let q=V2(-720,184)
            let target=s.blueprint(q,groups[0])
            s.draft=Draft(building:target,cursor:q,problem:target.issue)
            try await snapshot("clinic-plan")
            s.back()
            guard !s.campus.placing && s.onCampus else{throw Violation("campus back")}
            s.estateClick([-650,118],double:false)
            guard s.siteIndex != nil else{throw Violation("clinic pick")}
            try await snapshot("clinic-unit")
            s.setEstateTool(.runCampus);s.campus.specialty = .cardiology
            try await snapshot("care")
            s.pickCampus(groups[1],tab:.runCampus)
            s.viewRig.camera=s.city.rig.marks[2]
            s.viewRig.camera.focus.x-=66
            try await snapshot("faculty")
            s.pickCampus(groups[2],tab:.airsidePlan)
            s.viewRig.camera=Camera(focus:[-287,9,-615],yaw:0.04,pitch:1.19,range:667)
            try await snapshot("paving")
            s.setEstateTool(.runCampus)
            s.viewRig.camera=s.city.rig.marks[3]
            s.viewRig.camera.focus.x-=55
            try await snapshot("airline")
            s.chooseCivic(.paintDistrict);s.cityWide=false;s.lawTab=2
            try await snapshot("insurance")
            s.back();s.back()
            guard s.inspecting,!s.panel else{throw Violation("escape")}
            desktop.window.orderOut(nil);return
        }
        if let service {
            let file=URL(fileURLWithPath:String(service.dropFirst(5)))
            try s.changeCity(WorldFile.read(file))
            s.showAtlas=false;s.showDistrict=false
            s.changeTool(.traffic);s.fleetPage = .homeDelivery
            if includes("dispatch-cabs") {
                s.showGarage(task:.taxiDuty);s.cabDetails=true
                try await snapshot("dispatch-cabs")
                s.cabDetails=false;s.fleetPage = .homeDelivery
            }
            let active=s.city.town.couriers.active
            let members=s.city.traffic.running
            let current=Set(members.compactMap{$0.driver?.id})
            let valid=active.filter{!$0.paid && current.contains($0.vehicle ?? -1)}
            guard let job=valid.first(where:{($0.routeStops ?? 0)>1}) ?? valid.first(where:{$0.model == .courierMoto}) ?? valid.first else{throw Violation("no delivery on road")}
            s.chooseOrder(job)
            try await snapshot("delivery")
            s.changeManagement(7);s.siteID=nil
            if let run=s.city.town.publicWorks?.operations.first(where:{$0.truck != nil && $0.kind.flight}) ??
                       s.city.town.publicWorks?.operations.first(where:{$0.truck != nil}){
                s.dispatcher.kind=run.kind;s.dispatcher.index=0
                s.traceRun(run);try await snapshot("desk")
            }
            var captured=0
            let subjects:[VehicleModel]=[.courierMoto,.courierScooter,.deliveryBot,.compactVan,.cargoQuad,.stepVan,.boxTruck,.tractorTrailer,
                                         .ambulance,.airLift,.patrolQuad,.patrolSUV,.rescueRotor,.city12,.link16,.shuttle8,.swiftback,.cabrioletPod,.rapid300]
            for subject in subjects {
                let name="watch-"+subject.rawValue
                if !includes(name){continue}
                let entries=members.filter{$0.model==subject && $0.driver?.id != nil}
                guard let m=entries.max(by:{$0.rate<$1.rate}),let key=m.driver?.id else{continue}
                let before=s.city.rig.camera,wasOpen=s.panel
                s.followVehicle(key);s.trackVehicle(CACurrentMediaTime(),0.0167)
                guard s.watch?.driver==key,!s.panel else{throw Violation("cannot follow")}
                try await snapshot(name)
                captured+=1
                s.leaveVehicle()
                guard s.watch==nil,s.viewRig.camera==before,s.panel==wasOpen else{throw Violation("camera restoration")}
            }
            if let moving=members.first(where:{$0.driver?.deliveryID != nil && $0.rate>1.8}),let n=moving.driver?.id {
                s.followVehicle(n)
                let start=s.city.rig.camera.focus
                for _ in 0..<40 {
                    s.city.tickTraffic(0.05,s.built.streets)
                    s.trackVehicle(CACurrentMediaTime(),0.05)
                }
                let displacement=simd_distance(start,s.city.rig.camera.focus)
                if s.watch != nil && displacement<0.1 {throw Violation("stationary camera")}
                print("Followed moving courier • camera displacement \(displacement) m")
                s.leaveVehicle()
            }
            guard saved>0 else{throw Violation("no screenshot")}
            print("Verified \(saved) service captures • \(captured) tracked • \(s.renderer.device.name)")
            desktop.window.orderOut(nil)
            return
        }
        if !names.intersection(["interchange","build-hsr","switch-hsr","build-pair"]).isEmpty {
            try s.changeCity(StationInspection.junction())
            s.showMaps=false;s.paused=true;s.panel=true
            s.changeManagement(1);s.lineType = .subway
            s.transit.fleetTab=1;s.transit.station=1;s.transit.draw=false
            s.viewRig.camera=Camera(focus:[-30,11,32],yaw:0.04,pitch:0.53,range:154)
            try await snapshot("interchange")
            s.transit.draw=true;s.transit.edit=true
            s.transit.kind = .tripleDeck
            s.viewRig.camera=Camera(focus:[-170,5,10],yaw:0,pitch:1.19,range:864)
            try await snapshot("build-pair")
            s.lineType = .train;s.setRailEditor(true)
            s.transit.draw=false
            s.viewRig.camera=Camera(focus:[-52,13,-85],yaw:0.566,pitch:0.58,range:258)
            try await snapshot("build-hsr")
            s.transit.edit=false;s.transit.fleetTab=2
            try await snapshot("switch-hsr")
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["demand-preview","signal-timing","progression","queue-board"]).isEmpty {
            try s.enterExample(.academy,PlayableCity.academy.read())
            s.paused=true;s.message="";s.changeTool(.traffic)
            let gates=s.city.traffic.running.compactMap{$0.approach()}
            let weights=Dictionary(grouping:gates,by:\.junction)
            let nodes=s.built.net.junctions
            guard let i=nodes.indices.filter({nodes[$0].arms.count==4 && nodes[$0].paved}).max(by:{
                weights[$0,default:[]].count<weights[$1,default:[]].count
            }) else{throw Violation("junction")}
            s.selectJunction(i)
            guard let src=nodes[i].links.first(where:{nodes[i].turn($0) == .through})?.from else{throw Violation("junction")}
            s.roadID=src.road;s.director.source=src;s.director.page = .phasing
            s.viewRig.camera=Camera(focus:nodes[i].center,yaw:0.36,pitch:0.94,range:119)
            s.signalEdit{$0.enabled=true;$0.group=0;$0.actuation=DetectorSettings()}
            let graph=s.built.streets
            for _ in 0..<82 {s.city.tickTraffic(0.1,graph)}
            s.version+=1
            guard s.city.traffic.detector(s.built.net.junctions[i]) != nil else{throw Violation("detector")}
            try await snapshot("demand-preview")
            s.signalEdit{$0.actuation=nil;$0.group=6}
            guard s.city.traffic.clocks==nil,(s.progression?.stops.count ?? 0)>0 else{throw Violation("wave")}
            try await snapshot("signal-timing")
            s.syncCorridor()
            guard (s.city.plan.junctionSettings ?? []).filter({$0.signal?.group==6}).count>1 else{throw Violation("wave")}
            try await snapshot("progression")
            s.director.page = .trafficStats
            try await snapshot("queue-board")
            if let row=s.city.traffic.queues?.lines.first {
                s.inspectQueue(row)
                guard s.director.page != .trafficStats && s.panel else{throw Violation("queue")}
            }
            desktop.window.orderOut(nil);return
        }
        if !names.intersection(["tidal","turn-stage","phase-heads","lane-kit"]).isEmpty {
            try s.changeCity(SignalInspection.sample())
            s.showMaps=false;s.paused=true;s.panel=true
            s.viewRig.camera=Camera(focus:[-340,6,-50],yaw:0.84,pitch:0.98,range:95)
            s.changeTool(.road);s.acceptSection(s.city.plan.roads[0].section);s.builder=true
            try await snapshot("lane-kit")
            s.changeTool(.traffic)
            guard let index=s.built.net.junctions.firstIndex(where:{$0.arms.contains{$0.road==1}}) else{throw Violation("junction")}
            s.selectJunction(index)
            s.director.source=LaneEnd(road:1,lane:3,along:-1);s.roadID=1;s.director.page = .turns
            try await snapshot("turn-stage")
            s.director.page = .phasing;try await snapshot("phase-heads")
            s.director.source=LaneEnd(road:2,lane:1,along:1);s.roadID=2;s.director.page = .segmentPolicy
            try await snapshot("tidal")
            desktop.window.orderOut(nil);return
        }
        s.city.town.environment.solarClock=false
        s.sun=3.58
        s.changeTool(.road)
        try await snapshot("roads")
        s.acceptSection(BoulevardKit.cadTransit.section)
        s.changeMode(.spline);s.builder=true
        try await snapshot("section")
        s.chooseCivic(.zoneUpgrade);s.changeBase(.works);s.planning.focus = .industrialTech
        try await snapshot("zone")
        s.planning.method = .zoneBrush;s.planning.scale = .regional
        try await snapshot("growth")
        s.planning.scale=nil;s.planning.method = .singleParcel
        s.changeManagement(1);s.lineType = .subway;s.transit.fleetTab=2
        try await snapshot("metro")
        s.lineType = .train;s.transit.draftBody = .fast300
        try await snapshot("rail")
        guard s.transit.draftBody == .fast300 else{throw Violation("lost rail selection")}
        s.lineType = .bus;s.transit.draftBody = .articulated16
        try await snapshot("bus")
        guard s.transit.draftBody == .articulated16 else{throw Violation("lost bus selection")}
        s.changeManagement(7);s.dispatcher.kind = .patrolFlight
        try await snapshot("dispatch")
        s.changeTool(.traffic)
        if let index=s.built.net.junctions.firstIndex(where:{$0.paved && $0.arms.count==4}) {s.selectJunction(index)}
        try await snapshot("signals")
        s.showGarage(task:.taxiDuty)
        s.toggleVehicle(.swiftback)
        guard !s.city.town.models(.taxiDuty).contains(.swiftback) else{throw Violation("toggle taxi")}
        s.move(true)
        guard s.city.town.models(.taxiDuty).contains(.swiftback) else{throw Violation("undo taxi")}
        s.move(false)
        try await snapshot("taxis")
        s.cabDetails=true
        let price=s.city.town.cityPolicy.fare
        var adjusted=price;adjusted.flagFall+=20
        s.adopt(.hire(price,adjusted))
        guard s.city.town.cityPolicy.fare==adjusted else{throw Violation("cab tariff")}
        s.move(true)
        guard s.city.town.cityPolicy.fare==price else{throw Violation("cab undo")}
        try await snapshot("fares")
        s.cabDetails=false
        s.fleetPage = .homeDelivery
        try await snapshot("orders")
        s.chooseCivic(.paintDistrict)
        s.cityWide=true;s.setRestriction(.household,.excludeCombustion,for:nil)
        try await snapshot("law")
        s.nameDistrict(1,lang ? "Southbank":"南岸新区");s.district=1
        s.cityWide=false;s.paintDistrict=true
        s.applyDistrict([[-343,-187],[-366,-215],[-393,-240],[-427,-243]])
        s.setRestriction(.freight,.electricOnly,for:1)
        try await snapshot("district")
        s.cityWide=true;s.lawTab=1;s.adopt(.grant(.standardGrowth,.innovationGrant))
        try await snapshot("talent")
        guard s.city.town.cityPolicy.talent == .innovationGrant else{throw Violation("talent adoption")}
        s.move(true)
        guard s.city.town.cityPolicy.talent == .standardGrowth else{throw Violation("policy undo")}
        if names.isEmpty || !names.isDisjoint(with:["library","hangars","air","police","logistics","inspection","search","gallery","vehicle","aircraft","architecture"]) {
            try s.changeCity(GalleryVerification.sample())
            s.showDistrict=false;s.showAtlas=false;s.city.town.environment.solarClock=false
            s.viewRig.camera=Camera(focus:[-280,12,-77],yaw:-0.57,pitch:0.57,range:224)
            s.chooseCivic(.site);s.chooseAsset(BuildingAsset(.traumaBase,.district))
            let position=V2(-226,-24)
            s.draft=Draft(building:s.projectSite(position),cursor:position)
            try await snapshot("library")
            s.library.term=lang ? "hospital":"医院";s.library.list = .search
            try await snapshot("search")
            s.library.list = .family;s.library.term=""
            s.chooseAsset(BuildingAsset(.artMuseum,.regional));s.draft=Draft()
            try await snapshot("gallery")
            guard let base=s.city.town.lots.first(where:{$0.kind == .traumaBase}) else{throw Violation("rescue site")}
            s.selectFacility(base.id)
            try await snapshot("inspection")
            s.showGarage(base,task:.airAmbulance);s.setRoster([.airLift])
            guard s.city.town.models(.airAmbulance,at:s.customFleetSite)==[.airLift] else{throw Violation("local eVTOL")}
            s.garageFocus = .airLift
            try await snapshot("air")
            s.setRoster(nil);try await snapshot("hangars")
            s.showGarage(task:.airPatrol);try await snapshot("police")
            s.showGarage(task:.logisticsDuty);s.garageFocus = .tractorTrailer
            try await snapshot("logistics")
            let display:[(String,Exhibition)]=[
                ("vehicle",.vehicle(.swiftback,.privateUse)),("aircraft",.vehicle(.airLift,.healthService)),
                ("architecture",.building(BuildingAsset(.traumaBase,.regional)))]
            for (key,item) in display where includes(key) {
                s.exhibit=item
                let until=CACurrentMediaTime()+15
                while s.lastPortrait?.subject != item && CACurrentMediaTime()<until {
                    try await Task.sleep(for:.milliseconds(30))
                }
                guard s.lastPortrait?.subject==item else{throw Violation("model viewer "+key)}
                try await snapshot(key)
                s.exhibit=nil
                try await Task.sleep(for:.milliseconds(120))
            }
        }
        guard saved>0 else{throw Violation("No capture selected")}
        print("Verified \(saved) captures • \(s.renderer.frame) draws • \(s.renderer.device.name)")
        desktop.window.orderOut(nil)
    }
}
