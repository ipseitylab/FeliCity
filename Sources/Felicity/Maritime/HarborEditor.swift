import SwiftUI
import simd
import FelicityContracts

enum HarborPage:String,CaseIterable,Sendable {
    case portYard,portRoutes,portSpans,portAccounts
    var icon:String {
        switch self {
        case .portYard:"building.2.crop.circle"
        case .portRoutes:"ferry.fill"
        case .portSpans:"road.lanes"
        case .portAccounts:"chart.bar.xaxis"
        }
    }
}
struct HarborControl {
    var port,berth,bridge:Int?
    var page:HarborPage = .portYard
    var module:WharfKind = .fishingDock
    var automatic=true
    var bearing=0,bay=0
    var points=[V2]()
    var proposal:HarborPreview?
    var tracking:Int?
    var drawing=false,placing=false,erasing=false
    var design:SpanDesign = .doubleBascule
    var span=64
    var address:SeafoodRole?
    var active:Bool {tracking != nil || proposal != nil || drawing || placing || erasing || address != nil}
    mutating func finish() {
        tracking=nil;proposal=nil;points=[];drawing=false;placing=false;erasing=false;address=nil
    }
}
struct HarborPreview {
    var platform:Wharf?
    var course:ShippingLane?
    var span:OpeningBridge?
    var issue:String?
    var price:Int64=0
}

extension Studio {
    var atPort:Bool {tool == .city && action == .harborPlanner}
    var portDistrict:Lot? {
        guard let id=marine.port else{return nil}
        return city.town.lots.first{$0.id==id && $0.kind == .port}
    }
    var pier:Wharf? {city.town.harbor?.parts.first{$0.id==marine.berth && $0.port==marine.port}}
    var selectedDock:Int {clamp(marine.bay,0,max(0,(pier?.slots ?? 1)-1))}
    var chosenShip:Sailing? {city.town.harbor?.services.first{$0.berth==marine.berth && $0.bay==selectedDock}}
    var portHint:String {
        if marine.erasing {return "quayRemoveHint"}
        if marine.address != nil {return "seafoodPick"}
        if let issue=draft.marine?.issue {return issue}
        if marine.page == .portSpans {return marine.placing ? "marinePickBridge":"spanPick"}
        if portDistrict==nil {return "harborPickPort"}
        if marine.proposal != nil {return "reviewFairway"}
        if marine.tracking != nil {return "trackingHint"}
        if marine.drawing {return "channelHint"}
        if marine.placing {return marine.module.offshore ? "seaLocation":marine.module.onLand ? "harborDry":"shoreNeeded"}
        return marine.page == .portRoutes ? "pickBerth":"portInspect"
    }
    func openHarbor(_ id:Int?=nil) {
        chooseCivic(.harborPlanner)
        marine.finish();marine.bay=0;marine.page = .portYard
        if let id {marine.port=id}
        if portDistrict==nil {marine.port=city.town.lots.first{$0.kind == .port}?.id}
        marine.berth=city.town.harbor?.parts.first{$0.port==marine.port && $0.kind.hull != nil}?.id
        planning.show=false;siteID=nil;refreshNeeded=true
    }
    func harborMode(_ next:HarborPage,placing:Bool=false){
        marine.finish();marine.page=next;marine.placing=placing
        if next == .portRoutes,pier?.kind.hull==nil {
            marine.berth=city.town.harbor?.parts.first{$0.port==marine.port && $0.kind.hull != nil}?.id
        }
        draft=Draft();message="";refreshNeeded=true
    }
    func harborFocus(_ p:V2,range:Float=245) {
        let current=viewRig.camera
        focusMap(Camera(focus:xyz(p,city.land.surface(p)),yaw:current.yaw,
                        pitch:max(0.43,current.pitch),range:range,fov:fov))
    }
    func selectPort(_ site:Int) {
        abortPort();marine.bay=0;marine.port=site
        marine.berth=city.town.harbor?.parts.first{$0.port==site && $0.kind.hull != nil}?.id
        if let lot=portDistrict {harborFocus(lot.center,range:395)}
        message="";refreshNeeded=true
    }
    func abortPort() {
        marine.finish();draft=Draft();message="";refreshNeeded=true
    }
    func harborSite(_ point:V2)->V2 {
        let eye=city.rig.camera.eye
        let floor=city.land.h(point)
        guard city.land.depth(point)>0.15,eye.y-floor>0.35 else{return point}
        let level=city.land.surface(point)
        let k=clamp((eye.y-level)/(eye.y-floor),0,1)
        return lerp(eye.plane,point,k)
    }
    func harborPreview(_ p:V2)->HarborPreview {
        var v=HarborPreview()
        do {
            if marine.placing && marine.page == .portYard {
                let part=city.wharf(at:p,kind:marine.module,port:marine.port ?? 0,bearing:Float(marine.bearing),automatic:marine.automatic)
                v.platform=part;v.price=part.kind.cost
                _=try city.marineWork(part,net:built.net)
            }else if marine.placing && marine.page == .portSpans {
                let work=try city.bridgeWork(at:p,design:marine.design,radius:Float(marine.span)*0.5,net:built.net)
                if case let .span(_,b)=work {v.span=b}
                v.price=work.price
            }else if marine.drawing,let w=pier,let hull=w.kind.hull {
                var points=marine.points
                if points.last.map({distance(p,$0)>0.64}) ?? true {points.append(p)}
                let lane=try ShippingLane(start:w.start(selectedDock),direction:w.axis,via:points,hull:hull)
                v.course=lane
                let work=try city.routeShip(from:w,via:points,net:built.net,slot:selectedDock)
                if case let .line(_,s)=work {v.course=s?.course}
                v.price=work.price
            }
            if !city.town.unlimited && city.town.balance<v.price {v.issue="funds"}
        }catch {v.issue=local(error)}
        return v
    }
    func harborClick(_ p:V2,double:Bool=false) {
        do {
            if marine.proposal != nil {toast("reviewFairway");return}
            if let role=marine.address {
                guard let i=city.town.lot(at:p,range:36),role.supports(city.town.lots[i].kind) else{throw Violation("seafoodPick")}
                let site=city.town.lots[i]
                try commitPort(.specialization(site.id,site.seafood,role))
                return
            }
            if marine.drawing {
                if (marine.points.last.map{distance(p,$0)>0.64} ?? true),marine.points.count<64 {marine.points.append(p)}
                if double {finishSailing()}else{refreshNeeded=true}
                return
            }
            if marine.placing {
                if marine.page == .portSpans {
                    let work=try city.bridgeWork(at:p,design:marine.design,radius:Float(marine.span)/2,net:built.net)
                    try commitPort(work)
                    if case let .span(_,b)=work {marine.bridge=b?.id}
                    return
                }
                let w=city.wharf(at:p,kind:marine.module,port:marine.port ?? 0,bearing:Float(marine.bearing),automatic:marine.automatic)
                try commitPort(city.marineWork(w,net:built.net))
                marine.berth=w.id
                return
            }
            if let b=city.town.harbor?.bridges.first(where:{abs($0.local(xyz(p,0)).x)<$0.stopLine+14 && abs($0.local(xyz(p,0)).y)<$0.halfWidth+8}) {
                if marine.erasing {try commitPort(.span(b,nil));marine.bridge=nil}
                else{harborMode(.portSpans);marine.bridge=b.id}
                return
            }
            if let w=city.town.harbor?.parts.first(where:{$0.plot.contains(p,extra:5)}) {
                if marine.erasing {try commitPort(city.removeQuay(w));marine.berth=nil}
                else{
                    marine.port=w.port;marine.berth=w.id
                    marine.bay=(0..<w.slots).min{distance_squared(w.apron($0),p)<distance_squared(w.apron($1),p)} ?? 0
                    harborMode(w.kind.hull==nil ? .portYard:.portRoutes)
                }
            }else if let k=city.town.lot(at:p,range:41),city.town.lots[k].kind == .port {selectPort(city.town.lots[k].id)}
            else {toast(portHint)}
        }catch{toast(local(error))}
    }
    func finishSailing() {
        guard marine.drawing || marine.proposal != nil,let w=pier else{return}
        let points=marine.proposal?.course?.waypoints ?? marine.points
        do {try commitPort(city.routeShip(from:w,via:points,net:built.net,slot:selectedDock))}
        catch{toast(local(error))}
    }
    func commitPort(_ work:HarborWork)throws {
        guard !busy else{throw Violation("busy")}
        var next=city
        let edit=try next.buildPort(work)
        if work.isService {
            try history.push(edit);city=next
            canUndo=true;canRedo=false;dirty=true;version+=1
        }else{try commitMunicipal(next.town,change:edit)}
        abortPort()
    }
    func directPortLines(_ wharf:Wharf){
        do{try commitPort(city.directServices(wharf,net:built.net))}
        catch{toast(local(error))}
    }
    func removeSailing(){
        guard let s=chosenShip else{return}
        do{try commitPort(.line(s,nil))}catch{toast(local(error))}
    }
    func configureShip(_ body:(inout Sailing)->Void){
        guard let i=city.town.harbor?.services.firstIndex(where:{$0.berth==marine.berth && $0.bay==selectedDock}),var s=city.town.harbor?.services[i] else{return}
        body(&s)
        guard s.valid else{return}
        city.town.harbor?.services[i]=s;dirty=true;version+=1
    }
    func requestSpan(_ request:SpanRequest){
        guard let k=city.town.harbor?.bridges.firstIndex(where:{$0.id==marine.bridge}) else{return}
        city.town.harbor?.bridges[k].order=request;dirty=true;version+=1
    }
}
