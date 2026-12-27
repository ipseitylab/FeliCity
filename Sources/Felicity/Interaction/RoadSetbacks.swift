import Foundation
import FelicityContracts
import simd

/// Road widening retains every property. Records only the IDs newly affected
/// by the changed curb. Removing or narrowing a road can clear the warning.
extension Plot {
    func overlapsRoad(_ net:Network,base:Float,top:Float,only roads:Set<Int>?=nil)->Bool {
        let reach=Int(ceil((length(half)+64)/32))
        let key=Network.key(center)
        for y in -reach...reach {for x in -reach...reach {
            guard let entries=net.cells[key+x+y*2048] else{continue}
            for s in entries where roads?.contains(s.road) != false {
                if min(s.a.y,s.b.y)>top+0.9 || max(s.a.y,s.b.y)<base-3.05 {continue}
                if touches(s.a.plane,s.b.plane,margin:s.half+0.045) {return true}
            }
        }}
        return false
    }
}

struct RoadSetbacks:Sendable,Equatable {
    var before=Set<Int>(),after=Set<Int>()
    var additions:Set<Int> {after.subtracting(before)}
    var moves=[SiteTransfer]()
    var changed:Bool {before != after || !moves.isEmpty}
    init(_ old:Set<Int>,_ new:Set<Int>) {before=old;after=new}
    init(city:City,next:Network,prior:Network,changed roads:Set<Int>,wider:Bool) {
        before=city.town.setbacks
        if before.isEmpty && !wider {return}
        for site in city.town.lots {
            let known=before.contains(site.id)
            if !wider && !known {continue}
            let plot=Plot(site)
            let bottom=city.land.h(site.center),upper=site.roof(on:city.land)
            if known {
                if plot.overlapsRoad(next,base:bottom,top:upper) {after.insert(site.id)}
            }else if plot.overlapsRoad(next,base:bottom,top:upper,only:roads),
                     !plot.overlapsRoad(prior,base:bottom,top:upper,only:roads){
                after.insert(site.id)
            }
        }
    }
    func apply(to t:inout Town,reverse:Bool) {
        t.setbacks=reverse ? before:after
        guard !moves.isEmpty else{return}
        let byID=Dictionary(uniqueKeysWithValues:moves.map{($0.id,reverse ? $0.old:$0.new)})
        for i in t.lots.indices {
            if let match=byID[t.lots[i].id] {match.install(on:&t.lots[i])}
        }
        t.exchange.invalidatePaths()
        t.services=nil
    }
}

/// Move the address only. Undo after a simulation tick must not restore
/// obsolete inhabitants, inventories, vehicles or facility finances.
struct Frontage:Equatable,Sendable {
    var center,tangent:V2
    var road,index,district:Int
    var approach:[V3]?
    var autoConnection:V2?,automatic:Bool?
    init(_ l:Lot){
        center=l.center;tangent=l.tangent;road=l.road;index=l.index;district=l.district;approach=l.wing?.approach
        autoConnection=l.plant?.tap;automatic=l.plant?.autoTap
    }
    func install(on site:inout Lot) {
        site.center=center;site.tangent=tangent;site.road=road;site.index=index;site.district=district;site.wing?.approach=approach
        if automatic==true && site.engineer.automaticWater {site.plant?.tap=autoConnection;site.plant?.autoTap=true}
    }
}
struct SiteTransfer:Sendable,Equatable {
    let id:Int
    let old,new:Frontage
    func apply(to town:inout Town,reverse:Bool) {
        guard let i=town.lots.firstIndex(where:{$0.id==id}) else{return}
        (reverse ? old:new).install(on:&town.lots[i])
    }
}
extension Town {
    var setbacks:Set<Int> {
        get{streetReview ?? []}
        set{streetReview=newValue.isEmpty ? nil:newValue}
    }
    func relocation(_ id:Int,at p:V2,land:Land,net:Network,graph:StreetGraph,index:ParcelIndex?=nil)->BuildingProposal? {
        guard let site=lots.first(where:{$0.id==id}) else{return nil}
        if let w=site.wing,let group=estates.first(where:{$0.id==w.campus}) {
            let survey=CampusSurvey(town:self,land:land,net:net,streets:graph,parcels:index ?? ParcelIndex(lots),group:group)
            return survey.propose(p,CampusPlacement(unit:w.unit),district:site.district,move:site)
        }
        let spec=site.appearance ?? site.adaptedAirAsset ?? BuildingAsset(site.kind,.district)
        let candidate=proposal(p,asset:spec,district:site.district,net:net,streets:graph,land:land,
                              parcels:index,free:true,relocating:site)
        return candidate
    }
    mutating func moveSite(_ target:BuildingProposal)throws->Edit {
        if let issue=target.issue {throw Violation(issue)}
        let id=target.lot.id
        guard let lot=lots.first(where:{$0.id==id}),lot.kind==target.lot.kind else{throw Violation("noLot")}
        let change=SiteTransfer(id:id,old:Frontage(lot),new:Frontage(target.lot))
        let status=RoadSetbacks(setbacks,setbacks.subtracting([id]))
        var edit=Edit(sites:[],after:[],balanceChange:0)
        edit.lots=nil;edit.reposition=change
        if status.changed {edit.setback=status}
        change.apply(to:&self,reverse:false)
        status.apply(to:&self,reverse:false)
        return edit
    }
}
extension Studio {
    var movingLot:Lot? {movingSite.flatMap{id in city.town.lots.first{$0.id==id}}}
    func beginTransfer(_ lot:Lot) {
        guard !busy else{return}
        cancel();tool = .city;action = .inspect;siteID=lot.id
        movingSite=lot.id;panel=false;refreshNeeded=true
    }
    func visitSetback() {
        let queue=city.town.setbacks
        guard !queue.isEmpty else{return}
        let sorted=queue.sorted()
        let next=sorted.first{$0>(siteID ?? -1)} ?? sorted[0]
        selectFacility(next)
    }
    func transfer(_ p:V2){
        guard let id=movingSite,!busy else{return}
        do{
            var t=city.town
            guard let target=t.relocation(id,at:p,land:city.land,net:built.net,graph:built.streets,index:built.geometry.cache.parcels) else{throw Violation("noLot")}
            let edit=try t.moveSite(target)
            try commitMunicipal(t,change:edit)
            siteID=id;panel=true
        }catch{toast(local(error))}
    }
}
