import Foundation
import AppKit
import SwiftUI

enum FleetPage:String,CaseIterable,Sendable {
    case controlRoom,vehiclePool,homeDelivery
}
enum PlayMode:String,CaseIterable {
    case roads,construct,campuses,zone,cityLaw,transport,waterfront,signals,motors,response,municipal,earth,atelier,views
    var label:String {"play"+rawValue}
    var tint:Color {
        switch self{
        case .roads,.municipal:StudioPalette.amber
        case .construct,.motors,.waterfront:StudioPalette.aqua
        case .zone,.earth:StudioPalette.meadow
        case .transport,.cityLaw:StudioPalette.sky
        case .signals,.response:StudioPalette.coral
        case .atelier,.views,.campuses:StudioPalette.lavender
        }
    }
    var symbol:String {
        switch self {
        case .roads:"road.lanes"
        case .construct:"building.2.fill"
        case .waterfront:"ferry.fill"
        case .campuses:"building.2.crop.circle.fill"
        case .zone:"square.3.layers.3d"
        case .cityLaw:"map.fill"
        case .transport:"tram.fill"
        case .signals:"point.3.connected.trianglepath.dotted"
        case .motors:"car.2.fill"
        case .response:"cross.case.fill"
        case .municipal:"building.columns.fill"
        case .earth:"mountain.2.fill"
        case .atelier:"hammer.fill"
        case .views:"camera.fill"
        }
    }
}
extension Studio {
    var activity:PlayMode {
        switch tool {
        case .road:return .roads
        case .city:
            switch action {
            case .site,.inspect,.demolish:return .construct
            case .campusPlanner:return .campuses
            case .harborPlanner:return .waterfront
            case .bikePlanner:return .transport
            case .zoneUpgrade:return .zone
            case .paintDistrict:return .cityLaw
            }
        case .traffic:return fleetPage == .controlRoom ? .signals:.motors
        case .manage:
            switch page{
            case 1:return .transport
            case 3,7:return .response
            default:return .municipal
            }
        case .terrain:return .earth
        case .workshop:return .atelier
        case .camera,.survey:return .views
        }
    }
    func openActivity(_ mode:PlayMode) {
        if activity==mode && panel {
            if mode == .transport && onBikes {changeManagement(1);return}
            if mode == .construct && action != .site {chooseCivic(.site);return}
            if mode == .municipal && page != 0 {changeManagement(0);return}
            panel=false;cancel();return
        }
        if mode != .cityLaw {showDistrict=false}
        switch mode {
        case .roads:changeTool(.road)
        case .construct:chooseCivic(.site)
        case .campuses:
            chooseCivic(.campusPlanner)
            campus.placing=false;siteID=nil
            if activeEstate==nil,let first=city.town.estates.first {pickCampus(first)}
        case .zone:chooseCivic(.zoneUpgrade)
        case .cityLaw:chooseCivic(.paintDistrict)
        case .transport:changeManagement(1)
        case .waterfront:openHarbor()
        case .response:changeManagement(7)
        case .municipal:changeManagement(0)
        case .signals:changeTool(.traffic)
        case .motors:changeTool(.traffic);fleetPage = .vehiclePool
        case .earth:changeTool(.terrain)
        case .atelier:changeTool(.workshop)
        case .views:changeTool(.camera)
        }
    }
    func changeManagement(_ index:Int) {
        changeTool(.manage)
        page=clamp(index,0,ManagementTabs.pages.count-1);engineer.survey=nil;engineer.area=nil;version+=1
    }
    func chooseCivic(_ type:CivicAction){
        changeTool(.city)
        action=type;trip=nil;planning.outline=[]
        if type == .bikePlanner {planning.show=false;showDistrict=false;siteID=nil;bikeTool.remove=false}
        if type == .campusPlanner {planning.show=false;showDistrict=false;if activeEstate==nil {campus.tool = .chooseGround}}
        if type == .zoneUpgrade && use.category==3 {changeBase(.apartment)}
        if type == .site || type == .zoneUpgrade {
            if information.survey {sampleMap=false;mapPin=nil}
        }
        if type == .zoneUpgrade {
            library.leisureSite=nil
            if planning.focus?.individual == true {planning.focus=nil}
            if use.primary == .industrial {startIndustrialArea()}
        }
        if type == .site {planning.focus=nil;planning.show=false}
        if type == .paintDistrict {showDistrict=true;paintDistrict=false;radius=clamp(radius,24,173)}
        refreshNeeded=true
    }
    func chooseAsset(_ asset:BuildingAsset) {
        if information.survey {sampleMap=false;mapPin=nil}
        if asset.specialization?.areaOnly == true {
            use=asset.use;chooseCivic(.zoneUpgrade)
            planning.focus=asset.specialization;planning.programTab=false
            return
        }
        action = .site
        if asset.specialization?.individual == true || asset.leisureSite != nil || asset.use.uniqueInstitution {wholeRow=false}
        planning.focus=asset.specialization;planning.outline=[];planning.show=false
        hiddenSuggestion=false
        if let kind=asset.radio {transmitter=kind}
        use=asset.use;edition=asset.edition;library.leisureSite=asset.leisureSite
        refreshNeeded=true
    }
    func rememberAsset(_ asset:BuildingAsset){
        var history=library.recent
        history.removeAll{$0==asset.id};history.insert(asset.id,at:0)
        library.recent=Array(history.prefix(18))
        persistLibrary()
    }
    func favorite(_ asset:BuildingAsset) {
        if library.favorite.contains(asset.id){library.favorite.remove(asset.id)}
        else{library.favorite.insert(asset.id)}
        persistLibrary()
    }
    func persistLibrary() {
        if isValidation {return}
        UserDefaults.standard.set(library.recent,forKey:"felicity.recentModels")
        UserDefaults.standard.set(library.favorite.sorted(),forKey:"felicity.starredModels")
    }
    static var runningCheck:Bool {
        #if FELICITY_PLAYER
        return CommandLine.arguments.dropFirst().first=="--check-install"
        #else
        let modes=["--check-install","--practice-cards","--materials-check","--hubs","--signal-check","--stop-check","--courtyard",
                   "--expressway-check","--bridge-check","--aviation-check","--campus-check","--climate-check","--fire-check",
                   "--cycle-check","--street-life","--road-audit","--fleet-run","--gallery","--bake-assets","--bake-fleet","--bake-motors","--metro-render",
                   "--verify","--motion-check","--benchmark","--trace","--million-render","--smoke","--live","--cad-bench","--interface","--input-check","--port-check","--auto-lights","--inspect-lights","--interchange-check"]
        return CommandLine.arguments.dropFirst().contains{modes.contains($0)}
        #endif
    }
    var isValidation:Bool {Self.runningCheck}
    var customFleetSite:Lot? {
        guard let id=fleetSite else{return nil}
        return city.town.lots.first{$0.id==id}
    }
    func showGarage(_ lot:Lot?=nil,task:FleetDuty?=nil){
        changeTool(.traffic)
        fleetPage = .vehiclePool
        fleetSite=lot?.id;garageFocus=nil;cabDetails=false
        duty=task ?? lot?.duties.first ?? .taxiDuty
    }
    func selectFacility(_ id:Int) {
        guard let i=city.town.lots.firstIndex(where:{$0.id==id}) else{return}
        let l=city.town.lots[i]
        chooseCivic(.inspect);siteID=l.id
        focusVenue(l)
    }
    func focusVenue(_ l:Lot) {
        var target=viewRig.camera
        target.fov=fov
        if let model=l.appearance,let view=model.leisureView {
            let facing=atan2(l.tangent.y,l.tangent.x)
            let h=BuildingForm(l,l.born+3).modelHeight
            let halfSpan=max(max(l.footprint.x,l.footprint.y)*0.69,h*0.79)
            target=Camera(focus:xyz(l.center,city.land.h(l.center)+h*0.46),yaw:view.yaw+facing,pitch:max(0.32,view.pitch),range:halfSpan/tan(fov * .pi/360),fov:fov)
        }else {
            target.focus=xyz(l.center,city.land.h(l.center)+min(55,Float(l.asset?.floors ?? l.kind.floors)*1.5))
            target.range=clamp(max(l.footprint.x,l.footprint.y)*2.26,62,320)
            if target.mode != .orbit {target.pitch=0.77}
        }
        focusMap(target)
    }
}
enum ShelfFilter:Sendable {case family,search,recent,starred}
struct LibraryChoice:Sendable {
    var list:ShelfFilter = .family
    var leisureSite:LeisureSite?
    var term=""
    var recent=[String]()
    var favorite=Set<String>()
    mutating func load(){
        let d=UserDefaults.standard
        recent=(d.stringArray(forKey:"felicity.recentModels") ?? []).filter{BuildingAsset.index[$0] != nil}
        favorite=Set(d.stringArray(forKey:"felicity.starredModels") ?? [])
    }
}
