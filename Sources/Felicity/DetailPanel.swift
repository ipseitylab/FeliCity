import SwiftUI

extension HUD {
    @ViewBuilder var detailSelection:some View {
        let buildings=s.craft == .relocate
        Picker(t("detailPick"),selection:Binding(get:{s.detailing.pick},set:{value in
            s.clearDetailSelection();s.detailing.pick=value
        })) {
            ForEach(DetailPick.allCases,id:\.self){k in Text(t(k.rawValue)).tag(k)}
        }
        if s.detailing.pick == .detailMarquee {caption("detailCorner")}
        if buildings {
            Picker(t("detailFilter"),selection:Binding(get:{s.detailing.buildings},set:{value in
                s.clearDetailSelection();s.detailing.buildings=value
            })) {
                Text(t("detailAll")).tag(BuildingGroup?.none)
                ForEach(BuildingGroup.allCases,id:\.self){k in Text(t(k.label)).tag(Optional(k))}
            }
        }else{detailTypePicker}
        let count=buildings ? s.groupIDs.count:s.selectedDetails.count
        if count>0 {
            row("slot",String(count))
            transformControls
            HStack {
                chip("nodeChange",true){if buildings {s.moveBuildings()}else{s.moveDetails()}}
                chip("duplicate",false){if buildings {s.moveBuildings(copy:true)}else{s.moveDetails(copy:true)}}
            }
            if !buildings {
                HStack {
                    chip("detailCapture",false){s.exportPattern(paste:true)}
                    chip("detailSave",false){s.exportPattern(paste:false)}
                }
            }
            chip("demolish",false){if buildings {s.moveBuildings(erase:true)}else{s.moveDetails(erase:true)}}
        }
    }
    var detailTypePicker:some View {
        Picker(t("detailFilter"),selection:Binding(get:{s.detailing.filter},set:{value in
            s.clearDetailSelection();s.detailing.filter=value
        })) {
            Text(t("detailAll")).tag(Detail?.none)
            ForEach(Detail.allCases,id:\.self){k in Text(t(k.rawValue)).tag(Optional(k))}
        }
    }
    @ViewBuilder var detailArrangement:some View {
        Picker(t("detailLayout"),selection:$s.detailing.layout) {
            ForEach(DetailLayout.allCases,id:\.self){k in Text(t(k.rawValue)).tag(k)}
        }
        if s.detailing.layout != .detailSingle {
            slider(s.detailing.layout == .detailLine ? "detailExtent":"radius",$s.detailing.extent,3...160,1)
            if s.detailing.layout == .detailArc {slider("detailAngle",$s.detailing.sweep,5...345,5,"°")}
            slider("detailSpacing",$s.detailing.spacing,1...40,0.5)
            slider("detailJitter",$s.detailing.jitter,0...80,1,"%")
        }
    }
    @ViewBuilder var treeControls:some View {
        if s.craft == .forest {slider("detailDensity",$s.detailing.treeDensity,10...110,1,"")}
        slider("detailConifers",$s.detailing.evergreens,0...100,1,"%")
        intSlider("detailAge",$s.detailing.treeAge,0...100,1,"")
        feature("detailLockAge",$s.detailing.lockAge)
        feature("detailImmune",$s.detailing.immune)
    }
    @ViewBuilder var exportMapPanel:some View {
        Divider()
        title("exportMap","map")
        Picker(t("mapExportStyle"),selection:$s.detailing.mapStyle) {
            ForEach(MapStyle.allCases,id:\.self){k in Text(t(k.rawValue)).tag(k)}
        }
        feature("mapFullExtent",$s.detailing.wholeMap)
        if s.detailing.exporting {caption("mapExporting")}
        else {
            HStack {
                chip("mapExportSVG",false){s.exportMap()}
                chip("mapExportPNG",false){s.exportMap(raster:true)}
            }
        }
    }
}

@MainActor enum DetailPreview {
    static func draw(_ s:Studio,plot:(V2)->V3,mark:(V3,CGFloat,Color)->Void,
                     poly:([V3],Color,CGFloat,[CGFloat])->Void) {
        if let p=s.draft.cursor {
            let selecting=s.craft == .relocate || s.craft == .editDetails
            if selecting && s.detailing.pick == .detailMarquee {
                if let a=s.anchors.first {
                    poly([a,V2(p.x,a.y),p,V2(a.x,p.y),a].map(plot),accent,1.7,[5,4])
                }else{mark(plot(p),6,accent)}
            }else if selecting || [.sculpt,.removeDetail,.forest].contains(s.craft) {
                let ring=(0...48).map{i in
                    let a=Float(i)*Float.pi/24
                    return plot(p+V2(cos(a),sin(a))*s.radius)
                }
                poly(ring,accent,1.5,[])
            }else if let items=try? s.detailCandidates(p),!items.isEmpty {
                for item in items {
                    let valid=s.city.land.territory.allows(item.point)
                    mark(plot(item.point)+V3(0,item.height,0),4,valid ? accent:.orange)
                }
            }else{mark(plot(p),6,.orange)}
        }
        guard let transform=s.detailTransform else{return}
        if s.craft == .editDetails {
            let sites=s.selectedDetails
            let projected=transform.transformed(sites,land:s.city.land)
            for (site,item) in zip(sites,projected) {
                let start=plot(site.point)+V3(0,site.height,0),end=plot(item.point)+V3(0,item.height,0)
                mark(start,4,.yellow);poly([start,end],.yellow,1,[])
                mark(end,3,item.valid ? accent:.orange)
            }
        }else if s.craft == .relocate && !s.groupIDs.isEmpty {
            for lot in s.city.town.lots where s.groupIDs.contains(lot.id) {
                let target=plot(transform.moved(lot.center))+V3(0,s.rise,0)
                mark(plot(lot.center),5,.yellow)
                poly([plot(lot.center),target],.yellow,1,[])
                let corners=Plot(lot).corners.map{plot(transform.moved($0))+V3(0,s.rise,0)}
                poly(corners+[corners[0]],accent,1.5,[])
            }
        }
    }
}
