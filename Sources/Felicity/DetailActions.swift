import AppKit
import Foundation
import simd
import FelicityContracts
import UniformTypeIdentifiers

extension Studio {
    var currentModelIndex:Int {city.art.indices.contains(meshID) ? meshID:0}
    var detailTransform:DetailTransform? {
        focusPoint.map{DetailTransform(pivot:$0,translation:delta,yaw:rotationRadians,rise:rise,
                                       mirror:detailing.mirror,alignment:detailing.alignment,
                                       tint:detailing.repaint ? colors[designColor]:nil)}
    }
    func clearDetailSelection() {
        anchors=[];focusPoint=nil;groupIDs=[]
        detailing.selection.removeAll();resetTransform()
    }
    func resetTransform() {
        shift=0;depth=0;rise=0;rotation=0
        detailing.mirror=false;detailing.repaint=false;detailing.alignment = .detailRelative
    }
    func chooseDetailTool(_ next:Craft) {
        clearDetailSelection()
        craft=next;roadID=nil
    }
    func selectDetails(_ p:V2)throws {
        let first=anchors.first
        clearDetailSelection()
        if detailing.pick == .detailMarquee && first==nil {anchors=[p];return}
        let center=first.map{($0+p)/2} ?? p
        if craft == .relocate {
            let lots=city.town.lots
            let matches=lots.indices.filter{detailing.buildings==nil || (lots[$0].leisureSite?.collection.group ?? lots[$0].kind.group)==detailing.buildings}
            var indexes=detailing.indices(matches.map{lots[$0].center},at:p,corner:first,radius:radius).map{matches[$0]}
            if detailing.pick == .detailNearest || detailing.pick == .detailSample,
               let i=city.town.lot(at:p,range:radius),matches.contains(i) {indexes=[i]}
            guard let i=indexes.first else{throw Violation("noLot")}
            if detailing.pick == .detailSample {
                let sample=lots[i]
                chooseCivic(.site);chooseAsset(sample.appearance ?? BuildingAsset(sample.kind,.district))
                return
            }
            groupIDs=Set(indexes.map{lots[$0].id})
            focusPoint=indexes.count==1 ? lots[i].center:center
            return
        }
        let selected=detailing.selected(city.decor.sites,at:p,corner:first,radius:radius)
        guard let item=selected.values.first else{throw Violation("detailEmpty")}
        if detailing.pick == .detailSample {
            chooseDetailTool(.placeModel)
            detailing.layout = .detailSingle
            detail=item.kind;meshID=item.mesh;rise=item.height
            designColor=colors.firstIndex(of:item.color) ?? 0
            rotation=item.yaw.remainder(dividingBy:2*Float.pi)*180/Float.pi
            scale=item.size/(detail == .tree ? 8:detail == .lamp ? 5:1)
            detailing.mirror=item.flipped==true
            if let tree=item.planting {
                detailing.evergreens=tree.evergreen ? 100:0
                detailing.treeAge=tree.age(on:city.town.day)/365
                detailing.immune=tree.immune;detailing.lockAge=tree.locked
            }
            return
        }
        focusPoint=selected.count==1 ? item.point:center
        detailing.selection=selected
    }
    func detailCandidates(_ p:V2)throws->[ObjectSite] {
        switch craft {
        case .placeModel:
            if detail == .customModel && !city.art.indices.contains(currentModelIndex) {throw Violation("loadModel")}
            let size=scale*(detail == .tree ? 8:detail == .lamp ? 5:1)
            let base=ObjectSite(kind:detail,point:p,height:rise,yaw:rotationRadians,size:size,
                                color:colors[designColor],mesh:detail == .customModel ? currentModelIndex:0,
                                flipped:detail == .customModel && detailing.mirror ? true:nil)
            return try detailing.array(base,day:city.town.day,seed:city.decor.sites.count)
        case .prefab:
            guard let blueprint else{throw Violation("loadPattern")}
            return blueprint.run(at:p,angle:rotationRadians,day:city.town.day,mirror:detailing.mirror)
        case .forest:
            return detailing.forest(around:p,radius:radius,scale:scale,day:city.town.day,seed:city.decor.sites.count)
        default:return []
        }
    }
    func placeDetails(_ p:V2)throws {
        if craft == .prefab {
            guard let blueprint else{throw Violation("loadPattern")}
            let command=try blueprint.installation(in:city,at:p,angle:rotationRadians,day:city.town.day,mirror:detailing.mirror)
            try commitDetails(command)
            return
        }
        var next=city.decor.sites
        if craft == .removeDetail {
            next.removeAll{distance(p,$0.point)<radius && detailing.matches($0)}
        }else{
            let items=try detailCandidates(p)
            for site in items {
                let q=site.point
                if craft == .forest && !overrideCollision {
                    let trunk=Plot(center:q,axis:V2(1,0),half:V2(repeating:0.75))
                    if city.land.depth(q)>0.06 || built.net.occupied(q,extra:1) ||
                       built.geometry.cache.parcels.overlaps(trunk,city.town.lots) {continue}
                }
                next.append(site)
            }
        }
        guard next.count != city.decor.sites.count else{throw Violation(craft == .forest ? "plotOccupied":"detailEmpty")}
        try commitDetails(next)
    }
    func commitDetails(_ next:[ObjectSite])throws {
        try commitDetails(Edit(city.decor.sites,next))
    }
    private func commitDetails(_ command:Edit)throws {
        guard !busy else{throw Violation("busy")}
        guard let next=command.objects?.1 else{throw Violation("badFile")}
        guard next.count<=Scenery.siteLimit else{throw Violation("capacity")}
        guard next.allSatisfy({city.land.territory.allows($0.point)}) else{throw Violation("tileBoundary")}
        if next==city.decor.sites {return}
        var c=city
        guard command.apply(&c,reverse:false) else{throw Violation("capacity")}
        try c.decor.validate(c.art)
        try validateCommunitySites(next,art:c.art)
        if largeEdit {
            let state=c,network=built.net,serial=revision,epoch=modelEpoch
            busy=true
            Task {
                defer{busy=false}
                do {
                    let shape=try await Task.detached(priority:.userInitiated){try Geometry(state,net:network)}.value
                    guard epoch==modelEpoch,serial==revision else{throw Violation("staleWork")}
                    try publishDetails(state,geometry:shape,command:command)
                }catch{toast(local(error))}
            }
        }else{
            try publishDetails(c,geometry:Geometry(c,net:built.net),command:command)
        }
    }
    private func publishDetails(_ candidate:City,geometry:Geometry,command:Edit)throws {
        guard !geometry.clipped else{throw Violation("capacity")}
        try history.push(command)
        city.art=candidate.art;city.decor=candidate.decor
        built.geometry=geometry;revision &+= 1;dirty=true;version &+= 1
        canUndo=history.canUndo;canRedo=history.canRedo
        if craft == .editDetails {clearDetailSelection()}
    }
    var selectedDetails:[ObjectSite] {
        guard detailing.stillSelected(in:city.decor.sites) else{return []}
        return detailing.selection.keys.sorted().map{city.decor.sites[$0]}
    }
    func moveDetails(copy:Bool=false,erase:Bool=false) {
        guard !busy,let transform=detailTransform,!selectedDetails.isEmpty else{toast("detailEmpty");return}
        do{
            var next=city.decor.sites
            let ids=detailing.selection.keys.sorted()
            if erase {
                for idx in ids.reversed(){next.remove(at:idx)}
            }else{
                let changes=transform.transformed(selectedDetails,land:city.land)
                if copy {next+=changes}
                else{for (i,site) in zip(ids,changes){next[i]=site}}
            }
            try commitDetails(next)
        }catch{toast(local(error))}
    }
    func exportPattern(paste:Bool) {
        guard !busy,let pivot=focusPoint else{toast("detailEmpty");return}
        let selection=selectedDetails,day=city.town.day,art=city.art,names=city.decor.names
        let embedded=selection.contains{$0.kind == .customModel}
        var target:URL?
        if !paste {
            let save=NSSavePanel()
            save.nameFieldStringValue=embedded ? "FeliCity.felbp":"FeliCity.json"
            save.allowedContentTypes=embedded ? [.felicityBlueprint]:[.json]
            guard save.runModal() == .OK,let url=save.url else{return}
            target=url
        }
        let destination=target
        busy=true
        Task {
            defer{busy=false}
            do{
                let captured=try await Task.detached(priority:.userInitiated) {
                    let drawing=try Drawing.capture(selection,at:pivot,day:day,id:"FeliCity",art:art,names:names)
                    if let destination {try drawing.encoded().write(to:destination,options:.atomic)}
                    return drawing
                }.value
                if paste {blueprint=captured;chooseDetailTool(.prefab)}
                else{toast("blueprintExported")}
            }catch{toast(local(error,"saveError"))}
        }
    }
    func exportMap(raster:Bool=false) {
        guard !detailing.exporting else{return}
        let panel=NSSavePanel()
        panel.nameFieldStringValue=raster ? "FeliCity.png":"FeliCity.svg"
        panel.allowedContentTypes=raster ? [.png]:[.svg]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let survey=MapSurveyExport(city,style:detailing.mapStyle,wholeMap:detailing.wholeMap)
        detailing.exporting=true
        Task {
            defer{detailing.exporting=false}
            do {
                try await Task.detached(priority:.utility) {
                    if raster {try survey.png().write(to:url,options:.atomic)}
                    else{try survey.svg().write(to:url,atomically:true,encoding:.utf8)}
                }.value
                toast("mapExported")
            }catch{toast(local(error,"saveError"))}
        }
    }
}
