import AppKit
import QuartzCore

extension Studio {
    func listen(for action:GameKey?) {
        stopMoving();listeningKey=action;keyConflict=nil;reservedWarning=false
    }
    func recordKey(_ event:NSEvent) {
        guard let target=listeningKey,event.type == .keyDown,!event.isARepeat else{return}
        if event.keyCode==53 {listen(for:nil);return}
        guard let key=KeyStroke.input(event) else{reservedWarning=true;keyConflict=nil;return}
        propose(key,for:target)
    }
    func propose(_ key:KeyStroke?,for target:GameKey) {
        var next=bindings
        if !next.assign(key,to:target) {
            listen(for:target);keyConflict=key
            return
        }
        bindings=next;listen(for:nil)
    }
    func swapShortcuts(){
        guard let key=keyConflict,let target=listeningKey else{return}
        var next=bindings
        if next.assign(key,to:target,swap:true) {bindings=next}
        listen(for:nil)
    }
    @discardableResult func releaseKey(_ physical:UInt16)->Bool {
        if elevationHold?.key==physical {elevationHold=nil;return true}
        guard let action=heldKeys.removeValue(forKey:physical) else{return false}
        if !heldKeys.values.contains(action){
            pressed.remove(action)
            cameraControls.finishKey(action)
        }
        return true
    }
    func updateCameraPace(_ flags:NSEvent.ModifierFlags) {
        cameraControls.precision=flags.contains(.option)
        cameraControls.fast=flags.contains(.shift) && !heldKeys.keys.contains{
            bindings.owner(KeyStroke($0,shift:true))?.holdToken != nil
        }
    }
    /// The window and its Metal view share the same responder. Released
    /// physical keys are matched even if a modifier or the focus changed.
    func dispatchKey(_ event:NSEvent)->Bool {
        guard menuPage==nil,desk==nil,optionBook==nil,exhibit==nil,!showMaps else{return false}
        let fine=event.modifierFlags.contains(.option)
        guard event.modifierFlags.intersection([.command,.control]).isEmpty else{return false}
        let chord=KeyStroke(event.keyCode,shift:event.modifierFlags.contains(.shift))
        guard let action=tool == .road ? bindings.roadAction(chord):bindings.action(chord) else{return false}
        if showAtlas && action != .atlas {return false}
        if eyeLevelActive && KeyGroup.construction.keys.contains(action) {return true}
        if tool == .road && (action == .higher || action == .lower) {
            // Take one step immediately. The display clock handles holds even
            // when macOS key repeat is disabled or set to a very high rate.
            if !event.isARepeat && canAdjustElevation {
                elevationHold=ElevationHold(key:chord.code,up:action == .higher,fine:fine,next:CACurrentMediaTime()+0.32)
                adjustElevation(up:action == .higher,fine:fine)
            }
            return true
        }
        guard !fine || action.holdToken != nil else{return false}
        if let token=action.holdToken {
            if heldKeys[chord.code]==nil && !event.isARepeat {
                heldKeys[chord.code]=token
                if !pressed.contains(token) {cameraControls.newKeys.insert(token)}
                pressed.insert(token)
                updateCameraPace(event.modifierFlags)
                cameraControls.glide=nil
            }
            return true
        }
        if event.isARepeat {return true}
        runKey(action)
        return true
    }
    func runKey(_ action:GameKey) {
        switch action {
        case .playPause:paused.toggle()
        case .slower,.faster:
            let choices:[Float]=[0.1,0.5,1,2,5,10]
            let v=speed
            speed=action == .faster ? (choices.first{$0>v} ?? 10):(choices.last{$0<v} ?? 0.1)
            paused=false
        case .atlas:toggleMap()
        case .panel:panel.toggle()
        case .infoLayers:showInformation.toggle()
        case .firstPerson:toggleEyeLevel(.walk)
        case .freeFly:toggleEyeLevel(.free)
        case .northUp,.overhead,.levelView,.stepLeft,.stepRight,.focusPointer,.resetZoom:
            adjustCamera(action)
        case .returnView:camera(.orbit)
        case .viewPin:bookmark()
        case .takeShot:savePanel(photo:true)
        case .undo:move(true)
        case .redo:move(false)
        case .finish:finishCurve()
        case .rotate:
            if atPort {marine.bearing=(marine.bearing+15)%360;refreshNeeded=true}
            else if onCampus && campus.planningAirport {rotateAirport(15)}
            else if estateBuilding {
                campus.placement.mode = .freeOrientation
                campus.placement.bearing=(campus.placement.bearing+15).truncatingRemainder(dividingBy:360)
                refreshNeeded=true
            }
        case .stepBack:
            if tool == .manage && page == 1 {removeTransitPoint()}
            else if usingProfile {removeStake()}
            else if usingHub {stepBackHub()}
            else if rangeStart != nil {cancel()}
            else if atPort {if !marine.points.isEmpty {marine.points.removeLast();refreshNeeded=true}}
            else if onCampus {undoCampusPoint()}
            else if !planning.outline.isEmpty {planning.outline.removeLast()}
            else if !anchors.isEmpty {takeBackAnchor()}
        case .higher,.lower:
            adjustElevation(up:action == .higher)
        case .groundLevel:resetElevation()
        case .road:changeTool(.road)
        case .terrain:changeTool(.terrain)
        case .camera:changeTool(.camera)
        case .survey:changeTool(.survey)
        case .city:changeTool(.city)
        case .manage:changeTool(.manage)
        case .workshop:changeTool(.workshop)
        case .traffic:changeTool(.traffic)
        case .hub:changeTool(.road);changeMode(.adaptiveHub)
        case .transport:openActivity(.transport)
        case .zone:openActivity(.zone)
        case .campus:openActivity(.campuses)
        case .council:openActivity(.cityLaw)
        default:break // held controls update with the camera frame
        }
    }
}

