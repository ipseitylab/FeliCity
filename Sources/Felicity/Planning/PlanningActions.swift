import Foundation
import simd
import FelicityContracts

extension Studio {
    func changeBase(_ value:Use){
        planning.focus=nil;planning.outline=[]
        use=value
        if value.primary == .industrial {startIndustrialArea()}
        if value.category==3 {action = .site}
    }
    func startIndustrialArea() {
        if planning.method == .singleParcel || planning.method == .streetSide {planning.method = .zonePolygon}
        planning.show=true
    }
    func placeIndividual(_ branch:SpecialUse) {
        chooseCivic(.site);library.list = .family
        chooseAsset(BuildingAsset(branch.primary.principal,branch.preferredSize,branch:branch))
    }
    func study(_ option:Research){
        do{try city.town.research(option);dirty=true;version+=1}
        catch{toast(local(error))}
    }
    func commitMunicipal(_ town:Town,change:Edit)throws{
        if town.harbor != nil {try town.validatePortLinks()}
        var c=city;c.town=town
        if let sites=change.lots {c.town.exchange.accountEdit(prior:sites.0,now:sites.1)}
        if let roads=change.roads {
            guard !busy else{throw Violation("busy")}
            c.plan=roads.1
            rebuildLarge(c,change:change)
            return
        }
        if largeEdit {
            guard !busy else{throw Violation("busy")}
            let graph=built.net,network=built.streets,epoch=modelEpoch,token=revision
            let state=c,upload=CityUploader(renderer)
            busy=true
            Task {
                defer{busy=false}
                do{
                    let cityUpdate=try await Task.detached(priority:.userInitiated){
                        var state=state
                        try state.renew(network)
                        let geometry=try Geometry(state,net:graph)
                        let world=BuiltWorld(network:graph,geometry:geometry,streets:network)
                        return Assembly(state:state,world:world,scene:try upload.render(geometry),change:change)
                    }.value
                    guard epoch==modelEpoch,token==revision else{throw Violation("staleWork")}
                    try accept(cityUpdate)
                }catch{print("Municipal commit: \(error)");toast(local(error))}
            }
        }else{
            let geometry=try Geometry(c,net:built.net)
            try history.push(change,nextLotID:town.nextID)
            city=c;built.geometry=geometry;edited()
        }
    }
    func choosePolicy(_ value:SpecialUse?){
        if let value,let required=value.unlock,!city.town.allows(required){
            do{try city.town.research(required)}
            catch{toast(local(error));return}
        }
        planning.focus=value
    }
    func paintBoundary(_ ring:[V2]){
        guard !busy else{return}
        do {
            var t=city.town
            let key=max(t.regions.map(\.id).max() ?? 0,t.lots.compactMap(\.areaID).max() ?? 0)+1
            let polygon=PlanningArea(id:key,outline:Boundary(ring:ring),district:district,base:use,
                                     specialization:planning.focus,extraction:planning.commodity,growth:planning.active,edition:planning.scale,
                                     production:planning.production.applicable(to:use,branch:planning.focus),
                                     yardLimit:planning.limit(use),pattern:planning.housingStyle(use))
            let (old,new)=try t.regulate(polygon,land:city.land)
            try commitTown(t,before:old,after:new)
            planning.selected=key;planning.outline=[];planning.show=true
        }catch{toast(local(error))}
    }
    func clearPolicy(){
        guard let id=planning.selected else{return}
        var town=city.town
        town.areas=town.regions.filter{$0.id != id}
        do {try commitTown(town,before:[],after:[]);planning.selected=nil}
        catch{toast(local(error))}
    }
    func upgrade(_ keys:[Int],to policy:SpecialUse?)throws{
        let keys=keys.filter{city.town.lots[$0].leisureSite==nil && city.town.lots[$0].industry?.individual != true}
        if keys.isEmpty{throw Violation("noLot")}
        var t=city.town
        let old=keys.map{t.lots[$0]}
        try t.designate(keys,as:policy)
        try t.commission(keys,program:planning.production.applicable(to:use,branch:policy))
        let next=keys.map{t.lots[$0]}
        if old==next{return}
        try commitTown(t,before:old,after:next)
        siteID=next.last?.id
    }
    func applyPlanning(_ p:V2,double:Bool=false){
        switch planning.method {
        case .singleParcel,.streetSide:
            guard let i=city.town.lot(at:p,range:26) else {
                if let a=city.town.region(at:p){planning.selected=a.id;planning.show=true;return}
                toast("noLot");return
            }
            let lot=city.town.lots[i]
            if lot.kind.primary != use.primary{toast("zoneMismatch");return}
            let graph=built.streets
            func sign(_ site:Lot)->Bool{
                guard let address=graph.address(site) else{return false}
                let n=graph.nodes[address]
                return dot(n.normal,site.center-n.xyz.plane)>0
            }
            let right=sign(lot)
            let sites=planning.method == .singleParcel ? [i]:city.town.lots.indices.filter{
                let l=city.town.lots[$0]
                return l.road==lot.road && l.kind.primary==lot.kind.primary && sign(l)==right
            }
            do{try upgrade(sites,to:planning.focus)}catch{toast(local(error))}
        case .streetBlock:
            guard let shape=built.net.blockBoundary(at:p,land:city.land) else {toast("openStreetFace");return}
            if let prior=city.town.regions.last(where:{$0.outline==shape && $0.base==use &&
                $0.yardLimit==planning.limit(use) && $0.pattern==planning.housingStyle(use) && $0.specialization==planning.focus &&
                $0.production==planning.production.applicable(to:use,branch:planning.focus) &&
                $0.growth==planning.active && $0.edition==planning.scale && $0.extraction==planning.commodity}) {
                planning.selected=prior.id;planning.show=true;return
            }
            paintBoundary(shape.ring)
        case .zoneBrush:
            paintBoundary(Boundary.disc(at:p,radius:radius).ring)
        case .zonePolygon:
            if double || (planning.outline.count>=3 && distance(planning.outline[0],p)<6) {
                paintBoundary(planning.outline)
            }else if planning.outline.count<128 && (planning.outline.last.map{distance(p,$0)>1} ?? true) {planning.outline.append(p)}
        }
    }
}
