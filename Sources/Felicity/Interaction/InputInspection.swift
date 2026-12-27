import AppKit
import simd
import MetalKit
import FelicityContracts

/// Exercise the real responder chain in a private window. Do not synthesise
/// system events or touch a player window, settings or the autosave.
@MainActor enum InputInspection {
    static func run(_ desktop:Desktop,_ args:[String])async throws {
        guard let window=desktop.window as? GameWindow else{throw Violation("input window")}
        let s=desktop.studio
        s.paused=true
        try await Task.sleep(for:.milliseconds(120))
        guard let view=window.surface else{throw Violation("input surface")}
        view.isPaused=true;view.autoResizeDrawable=false
        view.releaseDrawables()
        let w=Double(ProcessInfo.processInfo.environment["FEL_LIVE_WIDTH"] ?? "1920") ?? 1920
        view.drawableSize=CGSize(width:w,height:w*9/16)
        (view.layer as? CAMetalLayer)?.drawableSize=view.drawableSize
        (view.layer as? CAMetalLayer)?.displaySyncEnabled=false
        if args.count>2 {
            if let n=Int(args[2]) {
                s.install(try MetropolitanSession(blocks:clamp(n,6,48)))
                s.paused=true
            }else{
                // Exercise the same load path as Open. Rebuilding this as a
                // new map would run an extra settlement and drop saved routes.
                let url=URL(fileURLWithPath:args[2])
                let (city,recovered,world)=try await prepareContent {try WorldFile.recoverForPlay(url)}
                guard !recovered else{throw Violation("input check opened backup")}
                s.publishCity(city,world:world)
            }
        }
        func send(_ code:UInt16,up:Bool=false,repeated:Bool=false,flags:NSEvent.ModifierFlags=[])throws {
            guard let event=NSEvent.keyEvent(with:up ? .keyUp:.keyDown,location:.zero,modifierFlags:flags,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                characters:code==53 ? "\u{1b}":code==49 ? " ":"w",charactersIgnoringModifiers:"",isARepeat:repeated,keyCode:code)
                else{throw Violation("no key")}
            window.sendEvent(event)
        }
        window.makeFirstResponder(view)
        try send(49)
        guard !s.paused else{throw Violation("space resume")}
        try send(49,repeated:true)
        guard !s.paused else{throw Violation("space repeat")}
        try send(49,up:true)
        try send(49)
        try send(49,up:true)
        guard s.paused else{throw Violation("space pause")}
        for tool in Tool.allCases {
            s.changeTool(tool)
            if tool == .road {s.builder=true;s.anchors=[[4,8],[18,14]]}
            if tool == .traffic {s.showGarage(task:.taxiDuty);s.cabDetails=true}
            if tool == .city {s.action = .demolish}
            if tool == .manage {s.stops=[[2,3],[12,2]]}
            for _ in 0..<5 {
                try send(53)
                if s.inspecting && !s.panel {break}
            }
            guard s.inspecting,!s.panel,s.anchors.isEmpty,!s.armed,s.siteID==nil,!s.builder else{throw Violation("Escape "+tool.rawValue)}
        }
        try send(53)
        guard s.menuPage == .home,!s.simulationRunning else{throw Violation("menu suspend")}
        try send(49);try send(13)
        guard s.paused,s.pressed.isEmpty else{throw Violation("menu input leak")}
        s.presentMenu(.settings);s.settingsTab=3
        s.listen(for:.lookDown);try send(13)
        guard s.keyConflict==KeyStroke(13),s.bindings[.lookDown]==KeyStroke(125) else{throw Violation("key conflict")}
        s.swapShortcuts()
        guard s.bindings[.moveForward]==KeyStroke(125) else{throw Violation("swap")}
        s.listen(for:.lookDown);try send(37,flags:.shift)
        guard s.bindings[.lookDown]==KeyStroke(37,shift:true) else{throw Violation("modifier binding")}
        s.listen(for:.firstPerson);try send(47)
        s.listen(for:.firstPerson);try send(53)
        guard s.menuPage == .settings,s.listeningKey==nil,s.bindings[.firstPerson]==KeyStroke(47) else{throw Violation("key capture")}
        try send(53)
        guard s.menuPage == .home else{throw Violation("settings back")}
        try send(53)
        guard s.menuPage==nil,s.paused else{throw Violation("menu resume")}
        // Exercise the application menu and actual responder chain. While
        // searching, arrows and Return belong to the results, not the map.
        guard let command=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
            characters:"k",charactersIgnoringModifiers:"k",isARepeat:false,keyCode:40),
            NSApp.mainMenu?.performKeyEquivalent(with:command)==true,let desk=s.desk else{throw Violation("overview shortcut")}
        desk.select(.directory,in:s)
        try send(125)
        guard desk.cursor==1,s.pressed.isEmpty else{throw Violation("overview navigate")}
        try send(126)
        guard desk.cursor==0 else{throw Violation("overview selection")}
        try send(36)
        guard s.desk==nil,s.tool == .road,s.paused else{throw Violation("overview Return")}
        s.changeTool(.road);s.changeMode(.straight);s.anchors=[[10,12]]
        s.openDesk(.directory)
        try send(36)
        guard s.desk?.pending != nil else{throw Violation("unconfirmed road")}
        try send(53);try send(53)
        guard s.desk==nil,s.anchors==[[10,12]] else{throw Violation("draft after overview")}
        window.makeFirstResponder(view)
        let aerial=s.viewRig.camera
        try send(47)
        guard s.cameraMode == .walk,s.anchors.count==1 else{throw Violation("walk while drawing")}
        try send(36);try send(51)
        guard s.anchors.count==1 else{throw Violation("lost road draft")}
        let beforePitch=s.viewRig.camera.pitch
        try send(37,flags:.shift)
        s.navigate(1/30,now:0);try send(37,up:true)
        guard s.pressed.isEmpty,s.viewRig.camera.pitch>beforePitch else{throw Violation("changed pitch")}
        try send(53)
        guard s.cameraMode == .orbit,s.viewRig.camera==aerial,s.anchors.count==1 else{throw Violation("camera return")}
        s.bindings=KeyBindings()
        s.openActivity(.campuses)
        s.campus.placing=true;s.campus.outline=[[-20,2],[30,15]]
        try send(53)
        guard s.onCampus,s.campus.outline.isEmpty,s.campus.placing else{throw Violation("escape boundary")}
        try send(53)
        guard s.onCampus,!s.campus.placing else{throw Violation("escape facility")}
        try send(53)
        guard s.inspecting,!s.panel else{throw Violation("escape campus")}
        if let lot=s.city.town.lots.first {
            s.draft=Draft(cursor:lot.center);s.cursorScreen=nil;s.click()
            guard s.panel,s.siteID==lot.id else{throw Violation("inspect after Esc")}
            s.toggleMap();try send(53);try send(53)
            guard s.inspecting,!s.showAtlas,s.siteID==nil else{throw Violation("escape overlays")}
        }
        print("Escape • \(Tool.allCases.count) tools, campus, overlays, building inspection")
        let pose=s.viewRig
        let epoch=s.modelEpoch
        s.pressed=[13,1]
        for i in 0..<24 {s.navigate(1/60,now:Double(i))}
        s.stopMoving()
        guard s.viewRig==pose,s.modelEpoch==epoch else{throw Violation("camera changed world")}
        s.orbitByMouse(dx:12,dy:0)
        s.gestures.pan=[-5,3]
        s.zoomCamera(-0.02)
        guard s.viewRig==pose else{throw Violation("camera moved between frames")}
        for _ in 0..<32 {s.movePointerCamera(1/120)}
        guard !s.gestures.pending,s.modelEpoch==epoch,
              abs(sin(s.viewRig.camera.yaw-pose.camera.yaw)-sin(Float(0.06)))<0.0001
        else{throw Violation("pointer camera")}
        s.zoomCamera(-0.08);s.stopMoving()
        s.viewRig=pose;s.motion=nil
        s.movePointerCamera(1/60)
        guard s.viewRig==pose else{throw Violation("stale pointer input")}
        // Short taps arriving between consecutive draws must be applied once.
        // Exercise the physical keys, including shifted and keypad aliases.
        func settleView() {
            for k in 0..<100 {s.navigate(1/60,now:Double(k)/60)}
        }
        try send(7);try send(7,up:true);settleView()
        guard abs(s.viewRig.camera.tilt-90)<0.01 else{throw Violation("top-down")}
        try send(7);try send(7,up:true);settleView()
        guard abs(s.viewRig.camera.pitch-pose.camera.pitch)<0.0001 else{throw Violation("top-down return")}
        try send(45);try send(45,up:true);settleView()
        try send(37);try send(37,up:true);settleView()
        guard abs(s.viewRig.camera.heading-45)<0.01 else{throw Violation("right step")}
        try send(38);try send(38,up:true);settleView()
        try send(124,flags:.option);try send(124,up:true);settleView()
        let fine=s.viewRig.camera.heading
        try send(124,flags:.shift);try send(124,up:true);settleView()
        let fast=s.viewRig.camera.heading-fine
        guard fine>0,fast>fine*4,s.pressed.isEmpty else{throw Violation("arrow modifiers")}
        try send(69);try send(69,up:true);settleView()
        guard s.viewRig.camera.range<pose.camera.range else{throw Violation("keypad zoom in")}
        try send(78);try send(78,up:true);settleView()
        guard abs(s.viewRig.camera.range-pose.camera.range)<0.01 else{throw Violation("keypad zoom out")}
        try send(29);try send(29,up:true);settleView()
        guard s.viewRig.camera.range==Camera.normalDistance,s.modelEpoch==epoch else{throw Violation("reset zoom")}
        s.stopMoving();s.viewRig=pose;s.fov=pose.camera.fov;s.motion=nil
        print("Camera • top-down and return, north, ±45°, tap, Option, Shift, keypad and zoom reset")
        func draw()async throws {
            let before=s.renderer.frame
            let timeout=CACurrentMediaTime()+12
            repeat {
                autoreleasepool{s.draw(view)}
                if s.failed || s.renderer.lastError != nil || CACurrentMediaTime()>timeout {throw Violation("frame")}
                if before==s.renderer.frame {try await Task.sleep(for:.microseconds(270))}
                else{await Task.yield()}
            }while before==s.renderer.frame
        }
        for _ in 0..<10 {try await draw()}
        // Place a real hour boundary inside the input sequence.
        s.city.calendar.within=CityCalendar.units-28*s.city.calendar.rate.rawValue
        s.paused=false;s.wall=CACurrentMediaTime()
        let first=s.city.tick,hour=s.city.town.hour,skipped=s.skippedEpochs
        let started=CACurrentMediaTime()
        var intervals=[Double](),durations=[Double](),prior=started
        var before=first,maxRun=0,maxDebt=0.0
        for code:UInt16 in [13,2,1,0] {
            try send(code)
            guard s.pressed.contains(code) else{throw Violation("key down")}
            let until=CACurrentMediaTime()+1.16
            let stamp=s.city.tick
            while CACurrentMediaTime()<until {
                try await draw()
                let now=CACurrentMediaTime()
                intervals.append(1000*(now-prior));prior=now
                if s.city.tick>before {
                    maxRun=max(maxRun,Int(s.city.tick-before));before=s.city.tick
                }
                maxDebt=max(maxDebt,s.playback.pending)
            }
            durations.append(Double(s.city.tick-stamp))
            try send(code,up:true)
            guard s.pressed.isEmpty else{throw Violation("key up")}
        }
        let held=s.city.tick-first
        let release=s.viewRig.camera.focus
        let tail=CACurrentMediaTime()+0.42
        while CACurrentMediaTime()<tail {try await draw()}
        let distance=simd_distance(release,s.viewRig.camera.focus)
        let skippedJobs=s.skippedEpochs-skipped,now=s.city.tick
        intervals.sort()
        print("Held W D S A • water ticks \(durations.map{Int($0)}) • release \(now-first-held) • skipped \(skippedJobs) • hours \(s.city.town.hour-hour) • trips \(s.city.traffic.running.count)")
        print(String(format:"%d frames @ %.0f px • p50 %.2f p95 %.2f p99 %.2f ms • debt %.3f s, longest commit %d, release drift %.2f m",
                    intervals.count,w,intervals[intervals.count/2],intervals[intervals.count*95/100],
                    intervals[intervals.count*99/100],maxDebt,maxRun,distance))
        print(String(format:"%d people • queue peak %d • %.2f ms hourly pass • %d late frames",s.city.people.count,s.timeSteps.peakQueue,s.timeSteps.boundaryMS,s.timeSteps.lateFrames))
        guard !s.paused,held>35,skippedJobs==0,s.city.town.hour>hour,s.city.traffic.cabBalanced,
            durations.min() ?? 0>0,maxDebt<0.21,distance==0 else{throw Violation("navigation stutter")}
        if args.count==2 {
            // Check the live worker, including a high-rate batch in flight
            // when the user selects the slowest multiplier.
            func measure(_ seconds:Double)async throws->Int {
                let tick=s.city.tick,end=CACurrentMediaTime()+seconds
                repeat {try await draw()} while CACurrentMediaTime()<end
                return Int(s.city.tick-tick)
            }
            s.speed=10
            let fast=try await measure(0.72)
            s.speed=0.1
            _=try await measure(0.18) // allow already earned ticks to commit
            let slow=try await measure(1.2)
            try send(49);try send(49,up:true)
            let stopped=try await measure(0.24)
            guard s.paused,stopped==0 else{throw Violation("clock moved while paused")}
            s.speed=1
            try send(49);try send(49,up:true)
            let normal=try await measure(0.72)
            print("Playback ticks • 10× \(fast) • 0.1× \(slow) • paused \(stopped) • 1× \(normal)")
            guard !s.paused,fast>24,(1...7).contains(slow),(4...23).contains(normal)
                else{throw Violation("playback transition")}
        }
        s.paused=true
    }
}
