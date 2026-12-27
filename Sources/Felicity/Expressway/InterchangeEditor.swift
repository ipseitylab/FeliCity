import Foundation
import simd
import FelicityContracts

extension InterchangeDraft {
    var handles:[V3] {
        (0..<4).map{i in
            let a=Float(i)*Float.pi*0.5+0.3
            return site.center+xyz(V2(cos(a),sin(a))*radius,0.5)
        }
    }
    /// Keep map labels on the surveyed curve, even when the painted road
    /// deviates substantially from its initial bearing.
    func approach(_ arm:InterchangeSite.Leg,in road:Road)->[V3] {
        let axis=Chainage(road.path)
        let start=arm.station
        let end=clamp(start+Float(arm.id.along)*radius,0,axis.length)
        let i=axis.index(min(start,end)),j=axis.index(max(start,end))
        var line=[axis.point(min(start,end))]
        if i<j {line.append(contentsOf:axis.path[(i+1)...j])}
        line.append(axis.point(max(start,end)))
        if end<start {line.reverse()}
        return line
    }
}

extension Studio {
    var usingHub:Bool {tool == .road && mode == .adaptiveHub}
    var hubReady:Bool {
        hub != nil && !hubAdding && !hubResizing && !busy && !draft.awaitingPreview &&
        draft.problem==nil && draft.preview != nil && shownRoad==intent([])
    }
    func hubPointer(_ p:V2,bypass:Bool) {
        if let hub {
            if hubResizing {
                let value=clamp((distance(p,hub.site.center.plane)/10).rounded()*10,120,900)
                if hub.radius != value {editHub(record:false){$0.radius=value}}
            }else if hubAdding {draft.cursor=p}
            return
        }
        let range=clamp(viewRig.camera.range*0.036,12,58)
        let center=bypass ? nil:InterchangeSite.snap(p,in:built.net,range:range)
        var guide=Draft(cursor:center ?? p)
        if let center {guide.dots=[xyz(center,city.land.h(center)+0.45)]}
        draft=guide
    }
    func hubClick(_ p:V2) {
        if var value=hub {
            if hubAdding {
                do {
                    try value.append(to:p,section:section,plan:city.plan,net:built.net,land:city.land)
                    editHub{$0=value}
                    hubAdding=value.site.legs.count<3 || value.main==nil
                }catch{toast(local(error))}
            }else if let screen=cursorScreen {
                let lens=Projection(camera:viewRig.camera,size:dimensions)
                for arm in value.site.legs {
                    guard let road=(value.additions.first{$0.id==arm.id.road} ?? city.plan.roads.first{$0.id==arm.id.road}),
                          let end=value.approach(arm,in:road).last,let q=lens.point(end),
                          distance(q,screen)<27 else{continue}
                    selectMain(arm.id);break
                }
            }
            return
        }
        guard city.land.territory.allows(p) else{toast("tileBoundary");return}
        let site=InterchangeSite(at:p,plan:city.plan,net:built.net,land:city.land)
        guard site.legs.count<=8 else{toast("hubEight");return}
        var value=InterchangeDraft(site)
        if let order=city.plan.roads.first(where:{$0.id==value.main?.first.road})?.crossOrders?.first(where:{item in
            distance_squared(item.anchor,p)<35*35 && site.legs.contains(where:{leg in leg.id.road==item.under})
        }) {
            value.design=order.policy;value.radius=order.footprint ?? value.radius
        }
        if let preset=nextHubPreset {
            value.design=preset.get("design",value.design)
            if let radius=preset.number("radius") {value.radius=Float(radius)}
            if let rise=preset.number("rise") {value.height=Float(rise)}
            nextHubPreset=nil
        }
        hub=value;hubHistory=[];hubAdding=site.legs.count<3
        refreshHub()
        if !hubAdding && viewRig.camera.range<value.radius*2.5 {frameHub()}
    }
    func frameHub() {
        guard let hub else{return}
        var cam=viewRig.camera
        cam.pitch=1.32
        let scale:Float=dimensions.y<760 ? 1.67:1.5
        cam.range=hub.radius*scale/tan(cam.fov * .pi/360)
        cam.focus=hub.site.center+V3(0,5,0)-cam.right*hub.radius*0.35-xyz(unit(cam.up.plane)*hub.radius*0.18,0)
        focusMap(cam)
    }
    func beginHubResize(_ screen:V2)->Bool {
        guard usingHub,let hub,!hubAdding,!busy else{return false}
        let proj=Projection(camera:viewRig.camera,size:dimensions)
        guard hub.handles.compactMap(proj.point).contains(where:{distance($0,screen)<13}) else{return false}
        rememberHub(hub);hubResizing=true
        return true
    }
    func endHubResize() {
        if hubHistory.last==hub {_=hubHistory.popLast()}
        hubResizing=false
        objectWillChange.send()
    }
    private func rememberHub(_ hub:InterchangeDraft) {
        if hubHistory.count>=32 {hubHistory.removeFirst()}
        hubHistory.append(hub)
    }
    func editHub(record:Bool=true,_ action:(inout InterchangeDraft)->Void) {
        guard let prior=hub,!busy else{return}
        var next=prior;action(&next)
        if prior==next {return}
        if record {rememberHub(prior)}
        hub=next;refreshHub()
    }
    func stepBackHub() {
        guard !busy else{return}
        if hubAdding && (hub?.site.legs.count ?? 0)>=3 {hubAdding=false;return}
        if let old=hubHistory.popLast() {
            hub=old;hubAdding=old.site.legs.count<3;refreshHub()
        }else{cancel()}
    }
    func selectMain(_ arm:ArmID?=nil) {
        guard let hub else{return}
        let choices=hub.site.mains.filter{m in arm.map(m.contains) ?? true}
        guard !choices.isEmpty else{toast(hub.site.fixed ? "hubKeepDeck":"hubPickPair");return}
        let current=choices.firstIndex(where:{$0==hub.main}) ?? -1
        let picked=choices[(current+1)%choices.count]
        editHub{$0.main=picked;$0.radius=$0.site.recommended(picked)}
    }
    func refreshHub() {
        guard let hub else{return}
        message=""
        let guide=Draft(cursor:hub.site.center.plane)
        if hub.site.legs.count<3 || hub.main==nil {
            discardPreview();draft=guide;draftID &+= 1
            if hub.site.legs.count>=3 {draft.problem=hub.site.fixed ? "hubKeepDeck":"hubPickPair"}
            return
        }
        queuePreview([],guide)
    }
    func confirmHub() {
        guard hubReady else{toast("rampReview");return}
        commitLarge([])
    }
}
