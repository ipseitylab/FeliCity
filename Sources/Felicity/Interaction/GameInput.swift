import AppKit

/// Only the game window participates. AppKit sheets, editor text and native
/// popovers retain their own keyboard handling.
@MainActor final class GameWindow:NSWindow {
    weak var game:Studio?
    weak var surface:Surface?
    override func sendEvent(_ event:NSEvent) {
        if event.type == .flagsChanged,let s=game {
            if !s.heldKeys.isEmpty {s.updateCameraPace(event.modifierFlags)}
            s.elevationHold?.fine=event.modifierFlags.contains(.option)
        }
        guard (event.type == .keyDown || event.type == .keyUp),let s=game,
              attachedSheet==nil else{super.sendEvent(event);return}
        let code=event.keyCode
        if s.loadingContent {
            if event.type == .keyDown,code==53,(firstResponder as? NSTextView)?.hasMarkedText() != true {
                if !event.isARepeat {s.cancelContentLoad()}
            }else if code==48 || code==53 || event.modifierFlags.contains(.command) {
                super.sendEvent(event)
            }
            return
        }
        if s.menuPage != nil {
            if s.menuPage == .settings,s.settingsTab==3,s.listeningKey != nil {
                s.recordKey(event);return
            }
            if event.type == .keyDown,code==53,(firstResponder as? NSTextView)?.hasMarkedText() != true {
                if !event.isARepeat {s.menuBack()}
                return
            }
            super.sendEvent(event);return
        }
        if let desk=s.desk {
            let field=firstResponder as? NSTextView
            if event.type == .keyDown,field?.hasMarkedText() != true,
               event.modifierFlags.intersection([.command,.control,.option]).isEmpty {
                switch code {
                case 53:if !event.isARepeat {s.back()};return
                case 125 where desk.listing:desk.move(1);return
                case 126 where desk.listing:desk.move(-1);return
                case 36,76:
                    if desk.listing && desk.pending==nil {
                        if !event.isARepeat {desk.activate(in:s)}
                        return
                    }
                default:break
                }
            }
            super.sendEvent(event);return
        }
        if event.type == .keyUp {
            if s.releaseKey(code) {return}
        }else if !(firstResponder is NSTextView),s.trafficKey(event) {
            return
        }else if event.modifierFlags.contains(.option),!(firstResponder is NSTextView),s.dispatchKey(event) {
            return
        }else if event.modifierFlags.intersection([.command,.option,.control]).isEmpty {
            if let book=s.optionBook {
                let field=firstResponder as? NSTextView
                if field?.hasMarkedText()==true {super.sendEvent(event);return}
                switch code {
                case 53:if !event.isARepeat {s.closeOptions()};return
                case 125:book.move(book.columns);return
                case 126:book.move(-book.columns);return
                case 123 where field==nil:book.move(-1);return
                case 124 where field==nil:book.move(1);return
                case 36,76:if !event.isARepeat,let i=book.cursor {book.select(i)};return
                default:super.sendEvent(event);return
                }
            }
            if code==53 {
                if let field=firstResponder as? NSTextView {
                    if field.hasMarkedText() {super.sendEvent(event);return}
                    if let surface {makeFirstResponder(surface)}
                    else{makeFirstResponder(nil)}
                    return
                }
                if !event.isARepeat {
                    surface?.endGesture()
                    if !s.eyeLevelActive && s.inspecting && !s.panel && !s.showMaps && !s.showAtlas && !s.showInformation &&
                        s.information == .normal && s.exhibit==nil && s.watch==nil && s.siteID==nil &&
                        s.anchors.isEmpty && s.movingSite==nil && !s.builder && s.roadID==nil {
                        s.presentMenu()
                    }else{s.back()}
                    if s.menuPage==nil,let surface {makeFirstResponder(surface)}
                }
                return
            }
            if !(firstResponder is NSTextView),s.dispatchKey(event) {return}
        }
        super.sendEvent(event)
    }
}

extension Studio {
    var inspecting:Bool {tool == .city && action == .inspect}
    /// Back out of one user-controlled layer. Hover previews are deliberately
    /// excluded because a stationary pointer can recreate them on the next draw.
    func back() {
        if loadingContent {cancelContentLoad();return}
        stopMoving()
        if let desk {
            if desk.pending != nil {desk.keepDraft()}else{closeDesk()}
            return
        }
        if optionBook != nil {closeOptions();return}
        if exhibit != nil {exhibit=nil;return}
        if showMaps {if !busy {showMaps=false};return}
        if showAtlas {if !busy {showAtlas=false};return}
        if showInformation || information != .normal {dismissInformation();return}
        if watch != nil {leaveVehicle();return}
        if cameraMode == .ride || cameraMode == .rail {stopTour();return}
        if eyeLevelActive {restoreAerial();return}
        if movingSite != nil {cancel();panel=siteIndex != nil;return}
        if builder {builder=false;return}
        if tool == .road,mode == .adaptiveHub,hub != nil {
            if hubAdding && (hub?.site.legs.count ?? 0)>=3 {hubAdding=false}else{cancel()}
            return
        }
        if tool == .traffic,director.stack != nil {dismissRamp();return}
        if tool == .traffic,director.turnSlot != nil {endOpening();return}
        if tool == .manage && page == 1 && transit.relocating != nil {transit.relocating=nil;message="";return}
        if onBikes && bikeTool.remove {bikeTool.remove=false;refreshNeeded=true;return}
        if atPort && marine.active {abortPort();return}
        if onCampus {
            if campus.pin != nil {campus.clearAirport();draft=Draft();message="";return}
            if !campus.outline.isEmpty {campus.outline=[];draft=Draft();message="";return}
            if campus.placing || campus.removeStrip {campus.placing=false;campus.removeStrip=false;draft=Draft();message="";return}
        }
        if rangeStart != nil || !alignment.stakes.isEmpty || !anchors.isEmpty || dragHandle != nil || stroke != nil || armed ||
            !planning.outline.isEmpty || !districtTrail.isEmpty || !transit.anchors.isEmpty ||
            !stops.isEmpty || engineer.tap {
            cancel();return
        }
        if tool == .traffic,fleetPage == .vehiclePool,cabDetails {cabDetails=false;return}
        if tool == .traffic,fleetPage == .homeDelivery,orderID != nil {orderID=nil;trip=nil;return}
        if tool == .city,action == .site,!library.term.isEmpty {library.term="";library.list = .family;return}
        if tool == .city,action == .paintDistrict,paintDistrict {paintDistrict=false;return}
        if tool == .traffic,fleetSite != nil,let source=fleetSite,city.town.lots.contains(where:{$0.id==source}) {
            fleetSite=nil;chooseCivic(.inspect);siteID=source;return
        }
        inspectMap()
    }
    /// Default pointer state. A click inspects a building or follows a
    /// vehicle. Repeated Escape leaves the view here without moving the lens.
    func inspectMap() {
        stopMoving()
        cancel()
        if viewRig.camera.mode != .orbit {
            var rig=viewRig
            let look=rig.camera.forward
            let at=rig.camera.eye
            let reach=clamp((at.y-built.geometry.floor.height(at.plane))/max(0.2,-look.y),42,1600)
            rig.camera.focus=at+look*reach
            rig.camera.pitch=clamp(rig.camera.pitch,0.35,1.55)
            rig.camera.range=reach;rig.camera.mode = .orbit
            viewRig=rig;cameraMode = .orbit
        }
        tool = .city;action = .inspect;panel=false;builder=false
        trip=nil;siteID=nil;roadID=nil;fleetSite=nil;orderID=nil;cabDetails=false
        focusPoint=nil;groupIDs.removeAll();meshID=0
        showDistrict=false;paintDistrict=false;planning.show=false
        refreshNeeded=false
    }
}
