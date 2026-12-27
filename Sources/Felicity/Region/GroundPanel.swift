import AppKit
import SwiftUI
import UniformTypeIdentifiers
import FelicityContracts

struct GroundSelection {
    enum Layer:String,CaseIterable {case groundCover,resourceBrush,drawDecal}
    var active=false
    var layer=Layer.groundCover
    var cover=Cover.concrete
    var deposit=Deposit.soil
    var grade:Float=75
    var stamp:DecalStamp?
    var filename=""
    var erase=false
    var angle:Float=0
    var ink:GroundInk? {
        switch layer {
        case .groundCover:return .cover(cover)
        case .resourceBrush:return .deposit(deposit,UInt8((grade*2.55).rounded()))
        case .drawDecal:
            if erase {return .eraseDecal}
            return stamp.map{.decal($0,angle * .pi/180)}
        }
    }
}
extension Studio {
    func importDecal(){
        guard !busy else{return}
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.png,.jpeg,.tiff]
        panel.message=text("stampHint")
        guard panel.runModal() == .OK,let url=panel.url else{return}
        busy=true
        Task{
            defer{busy=false}
            do{
                ground.stamp=try await Task.detached{try DecalStamp(url:url)}.value
                ground.filename=url.lastPathComponent;ground.erase=false
            }catch{toast("stampError")}
        }
    }
    func applySurface(_ a:V2,_ b:V2) {
        guard let ink=ground.ink else{toast("chooseStamp");return}
        let start=city,prior=history,extent=radius,epoch=modelEpoch
        busy=true
        Task {
            defer{busy=false}
            do {
                let result=try await Task.detached(priority:.userInitiated){
                    var candidate=start,log=prior
                    try candidate.coat(ink,from:a,to:b,radius:extent,history:&log)
                    return (candidate.land.region.surface,candidate.town.funds,log)
                }.value
                guard epoch==modelEpoch else{toast("paintConflict");return}
                city.land.region.surface=result.0;city.town.funds=result.1;history=result.2
                publishSurface()
            }catch{toast(local(error))}
        }
    }
    func publishSurface(){
        built.geometry.floor.region.surface=city.land.region.surface
        built.geometry.cache.foundation?.region.surface=city.land.region.surface
        canUndo=history.canUndo;canRedo=history.canRedo;dirty=true
        revision &+= 1;version &+= 1
    }
    var resourceView:Bool {tool == .terrain && !hydraulics.placing && ground.active && ground.layer == .resourceBrush}
}
extension HUD {
    @ViewBuilder var surfacePanel:some View {
        Picker("",selection:$s.ground.layer){
            ForEach(GroundSelection.Layer.allCases,id:\.self){layer in Text(t(layer.rawValue)).tag(layer)}
        }.labelsHidden().pickerStyle(.segmented)
        let state=s.ground
        switch state.layer {
        case .groundCover:
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                ForEach(Cover.allCases,id:\.self){m in chip(m.label,state.cover==m){s.ground.cover=m}}
            }
        case .resourceBrush:
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                ForEach(Deposit.allCases,id:\.self){m in
                    chip(m.label,state.deposit==m){s.ground.deposit=m}
                }
            }
            if state.deposit != .none {slider("resourceGrade",$s.ground.grade,1...100,1," %")}
        case .drawDecal:
            HStack {
                chip("chooseStamp",!state.erase){s.importDecal()}
                chip("eraseDecal",state.erase){s.ground.erase.toggle()}
            }
            if !state.erase {
                Text(state.filename).font(.caption).lineLimit(2)
                slider("stampYaw",$s.ground.angle,-180...180,5,"°")
            }
        }
        slider("radius",$s.radius,5...160,1)
        if let p=s.draft.cursor {
            if state.layer == .resourceBrush {
                row("basinVolume",value(s.city.town.environment.availableWater(at:p),1)+" m³")
            }
            let word=s.city.land.region.surface.sample(p)
            if let cover=Cover(rawValue:word&15),let raw=Deposit(rawValue:(word>>4)&15){
                row("groundCover",t(cover.label))
                row("resourceBrush",t(raw.label)+(raw == .none ? "":" · "+value(Float((word>>8)&255)/2.55,0)+"%"))
            }
        }
        Text(t(state.layer == .drawDecal ? "stampHint":state.layer == .resourceBrush ? "depositHelp":"coverHint"))
            .font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
    }
}
