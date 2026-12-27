import Foundation
import simd
import FelicityContracts

struct TransitControl {
    var selected:Int?
    var station=0
    var relocating:Int?
    var edit=false
    var placingYard=false
    var choosePlatform=false
    var level:RailLevel = .subsurface
    var kind:PlatformType = .glassHall
    var pair:Int?
    var dedicated=false
    var expressSpeed=300
    var extent:RegionalEnd = .exitBoth
    var anchors=[RailAnchor]()
    var proposal:TrackPlan?
    var problem:String?
    var depth:Float=0
    var speed=90
    var depot:Int?
    var palette=0x0e937e
    var draw=true
    var fleetTab=0
    var draftBody:TransitBody?
    var draftBase:Int?
}
extension Studio {
    // Reset immediately on a mode change. A pending SwiftUI update must not
    // discard a vehicle selected afterwards, or open another mode's route.
    func resetLineDraft() {
        stops=[]
        transit.anchors=[];transit.proposal=nil;transit.problem=nil
        transit.station=0;transit.edit=false;transit.relocating=nil
        transit.draftBody=nil;transit.draftBase=nil
        transit.depot=nil;transit.pair=nil
        if lineType == .train && transit.dedicated {transit.level = .viaduct}
        if lineType == .subway {transit.level = .subsurface}
        transit.selected=city.town.lines.first(where:{$0.mode==lineType})?.id
    }
    var transitIndex:Int?{
        if let i=city.town.lines.firstIndex(where:{$0.id==transit.selected && $0.mode==lineType}){return i}
        if lineType.passengerRail,transit.selected==nil,transit.edit || transit.draftBody != nil {return nil}
        return city.town.lines.firstIndex{$0.mode==lineType}
    }
    func transitEdit(_ update:(inout Line)->Void){
        guard let i=transitIndex,!busy else{return}
        var line=city.town.lines[i]
        update(&line)
        guard line.valid else{toast("badMetro");return}
        let before=city.town.lines[i]
        // Resolve automatic stock before comparing capacities. A depot edit
        // can replace the vehicle even when neither line pins a model.
        var unavailable=false
        if line.route==nil,line.mode.duty != nil,
           line.fleet?.depot != before.fleet?.depot || line.fleet?.vehicle != before.fleet?.vehicle {
            unavailable=city.town.assignedStock(&line,seed:line.id,graph:built.streets)==nil
        }
        let interrupted=unavailable || line.body != before.body || line.taxiStock != before.taxiStock ||
            line.through != before.through ||
            line.seatCount != before.seatCount || line.enabled != before.enabled
        if interrupted {
            city.traffic.withdrawService([line.id])
            city.town.calls?.removeAll{$0.line==line.id}
            line.clearSchedule()
        }
        city.town.lines[i]=line
        if line.mode.usesStopPost && interrupted {
            city.reviewTransit(built.streets,network:built.net,only:line.id)
        }else{city.town.prepareTransit(graph:built.streets)}
        if line.mode.usesStopPost && (interrupted || line.paint != before.paint) {updateStopPosts()}
        dirty=true;version+=1
    }
    var trackEditing:Bool {lineType == .subway || lineType == .train && transit.dedicated}
    func removeTransitPoint() {
        guard !busy else{return}
        message=""
        if transit.relocating != nil {transit.relocating=nil;return}
        if trackEditing {
            guard !transit.anchors.isEmpty else{return}
            transit.anchors.removeLast()
            transitDesign()
        }else if !stops.isEmpty {stops.removeLast()}
    }
    func setRailEditor(_ enabled:Bool) {
        let stock=transit.draftBody ?? (transit.expressSpeed==350 ? TransitBody.fast350:transit.expressSpeed==250 ? .fast250:.fast300)
        let family=stock.railFamily ?? .railHigh
        chooseRail(family,stock:stock)
        resetLineDraft()
        transit.selected=nil;transit.draftBody=stock
        transit.dedicated=enabled;transit.expressSpeed=stock.ratedSpeed
        if enabled {transit.edit=true;transit.level = .viaduct}
    }
    func transitDesign() {
        transit.proposal=nil;transit.problem=nil
        guard transit.anchors.count>1 else{return}
        do {
            let design=TrackEngineer(land:city.land,lines:city.town.rapid,network:built.net,override:overrideCollision,
                                     depth:transit.depth,maxSpeed:lineType == .train ? transit.expressSpeed:transit.speed,
                                     depot:transit.depot,lots:city.town.lots,parcels:built.geometry.cache.parcels,
                                     trunk:lineType == .train ? transit.draftBody:nil)
            let plan=try design.regionalDesign(transit.anchors,ends:lineType == .train ? transit.extent:.localRail)
            transit.proposal=try city.withTerminalAccess(plan,net:built.net)
        }catch{transit.problem=local(error,"badMetro")}
    }
    func metroPoint(_ p:V2) {
        let rail=city.town.rapid
        let high=lineType == .train
        let existing=rail.connection(at:p,level:transit.level,hsr:high,pair:transit.pair)
        if !transit.edit {
            let hit=existing ?? rail.platform(near:p,limit:42)
            if let target=hit {
                let ids=Set(rail.platforms(in:target).map(\.id))
                let available=city.town.lines.filter{$0.mode==lineType && $0.route?.stops.contains(where:ids.contains)==true}
                if let service=available.first(where:{$0.id==transit.selected}) ?? available.first,
                   let index=service.route?.stops.firstIndex(where:ids.contains) {
                    chooseRail(lineType == .subway ? .railMetro:service.body.railFamily == .railHigh ? .railHigh:.railConventional,select:service)
                    transit.station=index;transit.fleetTab=1;return
                }
            }
            transit.edit=true
        }
        guard transit.anchors.count<32 else{toast("capacity");return}
        var anchor=RailAnchor(point:p,tier:transit.level,design:high ? .highSpeedHall:transit.kind)
        if let existing {
            anchor.station=existing.id;anchor.point=existing.center.plane;anchor.design=existing.design
            anchor.tier=existing.tier
        }else if !high,let inter=rail.platform(near:p,limit:28) {
            anchor.point=inter.center.plane
            if !anchor.design.modern {anchor.design = .interchange}
        }
        if let a=transit.anchors.last,distance(anchor.point,a.point)<2{return}
        transit.anchors.append(anchor)
        if transit.kind == .tripleDeck {transit.kind = .glassHall}
        transit.pair=nil
        transitDesign()
    }
    func applyTransit(_ town:Town,roads:[Road])throws{
        var t=town
        try t.validateTransit()
        t.prepareTransit()
        try commitMunicipal(t,change:city.railEdit(t,roads:roads))
    }
    func buildMetro(){
        guard let proposal=transit.proposal,!busy else{toast(transit.problem ?? "lineHint");return}
        do {
            var t=city.town
            let id=try t.openRail(proposal,color:transit.palette)
            if lineType == .subway,let body=transit.draftBody,body.railFamily == .railMetro {
                t.lines[t.lines.count-1].fleet?.vehicle=body
            }
            try applyTransit(t,roads:proposal.accessRoads)
            transit.anchors=[];transit.proposal=nil;transit.edit=false;transit.station=0;transit.selected=id
        }catch{toast(local(error))}
    }
    func selectTransitSite(_ i:Int,_ line:Line) {
        guard line.stops.indices.contains(i) else{return}
        transit.station=i
        let p=line.stops[i]
        focusMap(Camera(focus:xyz(p,max(0,built.geometry.floor.height(p))),yaw:0.26,pitch:0.89,range:292,fov:fov))
    }
    func rerouteNewLine(){
        guard let i=transitIndex else{return}
        do{try commitService(.close(city.town.lines[i],at:i));toast("lineRemovedNote")}
        catch{toast(local(error))}
    }
    func updateMetroStation(_ id:Int,_ change:(inout RailStation)->Void){
        guard var t=city.town.metro?.stations[id] else{return}
        change(&t)
        guard t.valid else{return}
        if t.stationHouse != nil {
            for slot in city.town.rapid.platforms(in:t) {
                city.town.metro?.stations[slot.id]?.title=t.title
                city.town.metro?.stations[slot.id]?.elevators=t.elevators
            }
        }
        city.town.metro?.stations[id]=t
        city.town.prepareTransit(graph:built.streets);version+=1;dirty=true
    }
}
extension Track {
    func sample(at offset:Float)->(V3,V2,Float) {
        let s=clamp(offset,0,distance)
        var a=0,b=path.count-1
        while a+1<b {
            let mid=(a+b)/2
            if stations[mid]<=s{a=mid}else{b=mid}
        }
        let delta=path[b]-path[a]
        let t=(offset-stations[a])/(stations[b]-stations[a])
        return (lerp(path[a],path[b],t),unit(delta.plane),delta.y/max(length(delta.plane),0.1))
    }
}
struct TrainPosition {
    var line:Int,index:Int
    var direction:Int,next:Int
    var station:Bool
    var point:V3
    var tangent:V2
    var slope:Float
    var cars:Int
    var colour:Int
    var progress:Float
    var link:Int
    var section:Int=0
    var reverse=false
    var ordinal=0
    var runPhase:Int64=0
    var door:Float=0
    var longPlatform=false
    var speed:Float=0
}
extension Line {
    func positions(_ rail:Railway,clock:Double)->[TrainPosition] {
        guard let entry=dispatches,let r=route,entry.stopIDs.count>1,enabled,rail.validates(r) else{return []}
        var out=[TrainPosition]()
        guard entry.interval>0,entry.active>0 else{return []}
        let cycle=Double(entry.interval*entry.active)
        let turn=Float(cycle/2)-entry.journey
        let ids=entry.stopIDs
        for n in 0..<entry.active {
            let t=(clock+cycle+Double(entry.interval*n)-Double(phase(entry,back:false))).truncatingRemainder(dividingBy:cycle)
            let reverse=t>=cycle/2
            let q=Float(reverse ? t-cycle/2:t)
            var elapsed=reverse ? entry.journey-q:q
            elapsed=clamp(elapsed,0,entry.journey)
            let k=clamp(entry.arrivals.firstIndex(where:{$0>=elapsed}) ?? ids.count-1,1,ids.count-1)
            let a=ids[k-1],b=ids[k]
            let departure=entry.arrivals[k-1]+(k==1 ? 0:dwellSeconds)
            let leg=TrainMotion(length:legLength(a..<b,rail:rail),top:legSpeed(a..<b,rail:rail),acceleration:body.acceleration)
            var offset=leg.position(elapsed-departure)
            let end=q>=entry.journey
            let dwelling=elapsed<=departure || elapsed==entry.arrivals[k]
            let atStop=dwelling || end || q<min(turn,0.08)
            let ordinal=end ? (reverse ? 0:ids.count-1):elapsed==entry.arrivals[k] ? k:
                elapsed<=departure ? k-1:reverse ? k:k-1
            let period=entry.interval*entry.active
            let phase=(phase(entry,back:false)+entry.interval*(entry.active-n)+(reverse ? period/2:0))%period
            let travelTime=elapsed-departure
            let speed=atStop ? 0:min(leg.speed,leg.acceleration*max(0,min(travelTime,leg.seconds-travelTime)))
            var door:Float=0
            var longPlatform=false
            if atStop,r.stops.indices.contains(ids[ordinal]),
               let site=rail.stations[r.stops[ids[ordinal]]],site.border==nil {
                let amount=end ? PassengerInterior.slide(q-entry.journey,of:turn):
                    PassengerInterior.slide(elapsed-entry.arrivals[ordinal],of:dwellSeconds)
                longPlatform=site.design == .highSpeedHall
                door=longPlatform || site.design == .sidePlatforms ? -amount:amount
            }
            for j in a..<b {
                let key=r.links[j]
                guard let edge=rail.tracks[abs(key)] else{continue}
                if offset<=edge.distance || j==b-1 {
                    let distance=key>0 ? offset:edge.distance-offset
                    let sign:Float=(key>0) != reverse ? 1:-1
                    let (c,tangent,slope)=edge.sample(at:distance)
                    let d=tangent*sign,right=perp(d)
                    let width=edge.spacing(at:distance,from:rail.stations[edge.a],to:rail.stations[edge.b])
                    let point=c+xyz(right*width,0.2)
                    out.append(TrainPosition(line:id,index:n,direction:sign>0 ? 1:-1,next:reverse ? a:b,station:atStop,
                         point:point,tangent:d,slope:slope*sign,cars:consist,colour:paint,progress:distance,link:edge.id,section:j,
                         reverse:reverse,ordinal:ordinal,runPhase:Int64(phase),door:door,longPlatform:longPlatform,speed:speed))
                    break
                }
                offset-=edge.distance
            }
        }
        return out
    }
}
