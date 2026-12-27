import SwiftUI
import FelicityContracts

struct ResearchPanel:View {
    @ObservedObject var s:Studio
    var body:some View{
        let town=s.city.town,h=HUD(s:s)
        VStack(alignment:.leading,spacing:9){
            h.title("zoneProgram","point.3.connected.trianglepath.dotted")
            h.row("grantedXP","\(town.points)  ·  \(town.xp) XP")
            h.chip("deskResearchGuide",false){s.openDesk(.development)}
            ForEach(Research.allCases,id:\.self){choice in
                let satisfied=town.allows(choice),possible=town.canStudy(choice)
                Button{s.study(choice)}label:{
                    HStack(spacing:8){
                        Image(systemName:satisfied ? "checkmark.seal.fill":possible ? "arrow.up.circle":"lock")
                        VStack(alignment:.leading,spacing:3){
                            Text(h.t(choice.rawValue)).fontWeight(.medium)
                            if !choice.parents.isEmpty && !satisfied {
                                Text(choice.parents.map{h.t($0.rawValue)}.joined(separator:"  +  ")).opacity(0.7).font(.caption)
                            }
                        }
                        Spacer()
                        Text("\(choice.points)").monospacedDigit()
                    }.padding(.horizontal,9).padding(.vertical,7)
                }.buttonStyle(Press(selected:satisfied)).disabled(!possible)
            }
        }
    }
}
struct PlanningPanel:View {
    @ObservedObject var s:Studio
    private var hud:HUD{HUD(s:s)}
    private var primary:LandUse{s.use.primary}
    private var focus:SpecialUse?{s.planning.focus}
    private var serviceField:ServiceField {focus?.field ?? (primary == .business ? .knowledgeSector:.consumerSector)}
    private func chooseField(_ field:ServiceField) {
        guard field != serviceField else{return}
        s.changeBase(field.base)
        s.planning.focus = field == .creativeSector ? .creativeStudio:nil
        s.planning.programTab=false
    }
    private var town:Town{s.city.town}
    private var columns:[GridItem]{[GridItem(.flexible()),GridItem(.flexible())]}
    private var upgrade:Bool{s.action == .zoneUpgrade}
    private var hasPrograms:Bool{primary == .industrial || primary == .commercial || s.use == .mixed}
    private func t(_ key:String)->String{s.text(key)}
    @ViewBuilder private func detail(_ branch:SpecialUse)->some View{
        VStack(alignment:.leading,spacing:7){
            HStack{
                Text(t(branch.label)).fontWeight(.semibold).foregroundStyle(accent)
                Spacer()
                hud.icon("zoneClear","xmark"){s.planning.focus=nil}
            }
            if branch.employment>0 {
                hud.row("zoneWorkers",t(["noDiploma","fundamentals","highSchool","associate","degreeHolder"][branch.skill])+"  ·  \(branch.employment)")
            }
            if upgrade && areaTool && !branch.extractionChoices.isEmpty {
                Picker(t("extractorChoice"),selection:Binding(get:{s.planning.commodity},set:{s.planning.extraction=$0})){
                    Text(t("zoneGeneral")).tag(Precinct?.none)
                    ForEach(branch.extractionChoices,id:\.self){p in Text(t(p.rawValue)).tag(Optional(p))}
                }
            }
            if upgrade && areaTool && s.planning.commodity==nil,let sector=branch.sector {
                Text(sector.map{t($0.rawValue)}.joined(separator:" · "))
                    .font(.callout).foregroundStyle(accent).fixedSize(horizontal:false,vertical:true)
                if branch == .agricultural {Text(t("farmProcessing")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)}
            }else if let product=(upgrade && areaTool ? s.planning.commodity?.resource:nil) ?? branch.product(1){
                hud.row("zoneProduct",t(product.rawValue))
                if !product.ingredient.isEmpty{
                    hud.row("zoneInputs",product.ingredient.map{t($0.rawValue)}.joined(separator:" + "))
                }
            }
            if branch.primary == .business || branch.advancedSector {IndustryLinks(s:s,branch:branch)}
            let scales=branch.utilities
            hud.row("zoneEnergy","\(hud.value(scales.x)) / \(hud.value(scales.y)) / \(hud.value(scales.z)) ×")
            hud.row("zonePremium",hud.money(branch.premium))
            if let key=branch.unlock,!town.allows(key){
                hud.row("zoneLocked",t(key.rawValue)+"  ·  \(key.points)",.orange)
                let needed=key.parents.filter{!town.allows($0)}
                if !needed.isEmpty {
                    hud.row("zoneNeeds",needed.map{t($0.rawValue)}.joined(separator:" + "))
                }
                if town.canStudy(key) {hud.chip("zoneUnlock",true){s.study(key)}}
                else{hud.chip("deskResearchGuide",false){s.openDesk(.development,research:key)}}
            }
        }.padding(11).background(.white.opacity(0.065),in:RoundedRectangle(cornerRadius:10))
    }
    private var tint:Color {swatch(primary.colour)}
    private var areaTool:Bool {s.planning.method == .zoneBrush || s.planning.method == .zonePolygon || s.planning.method == .streetBlock}
    private var picture:BuildingAsset {BuildingAsset(s.use,s.planning.scale ?? .district,branch:focus)}
    private func tile(_ item:LandUse)->some View {
        let selected=primary==item || primary.service && item.service,hue=swatch(item.colour)
        let name=BuildingAsset(item.principal,.district).id
        return Button{if !(item.service && primary.service) {s.changeBase(item.principal)}}label:{
            VStack(spacing:1){
                ModelArt(name,small:true).equatable().frame(maxWidth:.infinity,minHeight:41,maxHeight:41).scaleEffect(1.13)
                Text(t(item.heading)).instrument(11.5,weight:selected ? .bold:.medium)
                    .foregroundStyle(selected ? hue:StudioPalette.paper)
                let demand=town.exchange.demand?.byUse[item.service && primary.service ? primary.principal:item.principal] ?? 0
                Capsule().fill(hue.opacity(0.17)).frame(height:3.5)
                    .overlay(alignment:.leading){
                        GeometryReader{geo in
                            Capsule().fill(hue).frame(width:geo.size.width*CGFloat(clamp(demand,0,1)))
                        }
                    }.padding(.horizontal,8).padding(.top,4)
            }.padding(.vertical,6).frame(maxWidth:.infinity)
                .background(LinearGradient(colors:[hue.opacity(selected ? 0.18:0.084),.clear],startPoint:.top,endPoint:.bottom),
                            in:RoundedRectangle(cornerRadius:10))
                .recess(10,selected:selected,color:hue)
        }.buttonStyle(.plain).help(t(item.heading)+"   ·   "+t("rci"))
    }
    private var groups:some View {
        VStack(alignment:.leading,spacing:6){
            HStack{
                Text(t("zoneFirst")).instrument(12).foregroundStyle(dim)
                Spacer()
                let q=town.exchange.demand?.byUse[focus?.target ?? s.use]
                Text(t("rci")+"   "+(q.map{hud.percent($0)} ?? "—")).instrument(11.5).foregroundStyle(tint)
            }
            HStack(spacing:5){
                ForEach(LandUse.headings,id:\.self){item in tile(item)}
            }
            if primary.service {
                Picker(t("serviceZone"),selection:Binding(get:{serviceField},set:chooseField)){
                    ForEach(ServiceField.allCases,id:\.self){field in Text(t(field.rawValue)).tag(field)}
                }.pickerStyle(.segmented).labelsHidden()
            }
            if areaTool {
                HStack(spacing:6) {
                    Picker(t("deckBase"),selection:$s.use) {
                        ForEach(Use.allCases.filter{$0.primary==primary},id:\.self){item in
                            Text(t(item.rawValue)).tag(item)
                        }
                    }.labelsHidden()
                    Spacer(minLength:0)
                    Picker(t("growthScale"),selection:$s.planning.scale) {
                        Text(t("growthFit")).tag(BuildingEdition?.none)
                        ForEach(BuildingEdition.allCases,id:\.self){e in Text(t("growth"+e.rawValue)).tag(Optional(e))}
                    }.labelsHidden().help(t("growthScale"))
                }
            }
        }
    }
    private var summary:some View {
        let m=picture
        let locked=focus?.unlock.map{!town.allows($0)} ?? false
        return HStack(spacing:8) {
            Button{s.exhibit = .building(m)}label:{
                ZStack(alignment:.topLeading){
                    LightTable(tint:tint,selected:true)
                    ModelArt(m.portrait(pattern:s.planning.pattern)).equatable().frame(maxWidth:.infinity,maxHeight:.infinity).scaleEffect(1.095)
                    Image(systemName:"view.3d").font(.system(size:11,weight:.bold))
                        .padding(5).background(.black.opacity(0.35),in:Circle()).padding(5)
                }.frame(width:118,height:91).clipShape(RoundedRectangle(cornerRadius:10))
            }.buttonStyle(.plain).help(t("garageLookup"))
            VStack(alignment:.leading,spacing:6) {
                Text(t(focus?.label ?? s.use.rawValue)).instrument(14.4,weight:.bold).foregroundStyle(tint)
                if let required=focus?.unlock,locked {
                    Label(t(required.rawValue)+"  ·  \(required.points) "+t("growthPoints"),systemImage:"lock.fill")
                        .font(.system(size:11,weight:.medium)).foregroundStyle(StudioPalette.amber)
                        .lineLimit(2).minimumScaleFactor(0.88).fixedSize(horizontal:false,vertical:true)
                }else if areaTool {
                    let area=s.planning.limit(s.use)?.size ?? m.housingStyle(s.planning.pattern)?.footprint ?? m.footprint
                    Label("\(Int(area.x)) × \(Int(area.y)) m   ·   \(m.floors) "+t("growthLevels"),systemImage:"square.3.layers.3d")
                        .instrument(11.5).foregroundStyle(dim)
                }else{
                    Label(focus.map{hud.money($0.premium)} ?? t("growthBack"),systemImage:"arrow.up.forward.square")
                        .instrument(11.5).foregroundStyle(dim)
                }
                HStack(spacing:10){
                    if m.housing>0 {Label((m.housing*(m.housingStyle(s.planning.pattern)?.buildings ?? 1)).formatted(),systemImage:"person.2.fill").help(t("residents"))}
                    if m.jobs>0 {Label(m.jobs.formatted(),systemImage:"briefcase.fill").help(t("deckJobs"))}
                    if focus?.sector==nil,let output=focus?.product(1){Text(t(output.rawValue)).foregroundStyle(dim)}
                }.instrument(11.5)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.padding(6).recess(13)
    }
    private func branchTile(_ item:SpecialUse?)->some View {
        let on=item==focus
        let title=item?.label ?? "zoneGeneral"
        let locked=item?.unlock.map{!town.allows($0)} ?? false
        let model=BuildingAsset(s.use,.district,branch:item)
        return Button{
            s.planning.focus=item
            s.planning.extraction=nil
            if item?.areaOnly==true {s.startIndustrialArea()}
        }label:{
            HStack(spacing:4) {
                ModelArt(model.portrait(pattern:s.planning.pattern),small:true).equatable().frame(width:42,height:37).scaleEffect(1.16)
                Text(t(title)).font(.system(size:11.8,weight:on ? .bold:.medium))
                    .foregroundStyle(on ? tint:StudioPalette.paper).lineLimit(2).minimumScaleFactor(0.837)
                    .frame(maxWidth:.infinity,alignment:.leading)
                if locked {Image(systemName:"lock.fill").foregroundStyle(dim).font(.system(size:9))}
                else if on{Image(systemName:"checkmark.circle.fill").font(.system(size:12)).foregroundStyle(tint)}
            }.padding(.leading,3).padding(.trailing,6).frame(height:42)
                .recess(9,selected:on,color:tint)
        }.buttonStyle(.plain).help(t(title))
    }
    @ViewBuilder private var branchPicker:some View{
        if primary != .civic {
            if !hasPrograms {
                Text(t("zoneSecond")).instrument(12.3).foregroundStyle(dim)
            }
            summary
            LazyVGrid(columns:columns,spacing:5) {
                if serviceField != .creativeSector {branchTile(nil)}
                ForEach(primary.service ? serviceField.branches:primary.branches,id:\.self){item in branchTile(item)}
            }
            if primary.service && serviceField == .creativeSector {
                hud.chip(SpecialUse.policyInstitute.label,false){s.placeIndividual(.policyInstitute)}
                Text(t("civicAdviceHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
            if let focus {detail(focus)}
        }
    }
    @ViewBuilder private var methods:some View{
        if upgrade {
            HStack(spacing:4){
                ForEach(ZoneTool.allCases,id:\.self){m in
                    let icon=m == .singleParcel ? "square.dotted":m == .streetSide ? "road.lanes":m == .zoneBrush ? "paintbrush.fill":m == .streetBlock ? "square.split.2x2":"pentagon"
                    Button{s.planning.method=m;s.planning.outline=[];s.radius=clamp(s.radius,18,420)}label:{
                        VStack(spacing:4){
                            Image(systemName:icon).font(.system(size:13,weight:.semibold)).frame(height:15)
                            Text(t(m.rawValue)).font(.system(size:11.4,weight:.semibold,design:.rounded))
                                .lineLimit(2).minimumScaleFactor(0.84).multilineTextAlignment(.center)
                        }.padding(.vertical,5)
                            .frame(maxWidth:.infinity,minHeight:43,maxHeight:.infinity,alignment:.top)
                    }.buttonStyle(TouchPoint(on:s.planning.method==m,hue:tint))
                }
            }.fixedSize(horizontal:false,vertical:true)
            if s.planning.method == .zoneBrush {hud.slider("radius",$s.radius,18...420,1)}
            if s.planning.method == .zonePolygon {
                hud.chip("zoneClose",s.planning.outline.count>2){s.paintBoundary(s.planning.outline)}
                    .disabled(s.planning.outline.count<3)
            }
        }
    }
    private var zoned:some View {
        VStack(alignment:.leading,spacing:7){
            hud.feature("zonePreview",$s.planning.show)
            if !town.regions.isEmpty{
                Picker(t("zoneActive"),selection:$s.planning.selected){
                    Text("—").tag(Int?.none)
                    ForEach(town.regions,id:\.id){a in
                        Text("#\(a.id)  "+t(a.extraction?.rawValue ?? a.specialization?.label ?? a.production?.family?.rawValue ?? a.base.rawValue)).tag(Optional(a.id))
                    }
                }
                if let area=town.regions.first(where:{$0.id==s.planning.selected}){
                    let sites=town.lots.filter{$0.areaID==area.id && area.outline.contains($0.center)}
                    hud.row("zoneLots","\(sites.count)   ·   \(Int(area.outline.area)) m²")
                    if area.base.primary == .industrial {
                        let works=sites.filter{$0.kind == .works}
                        let occupied=sites.reduce(Float.zero){$0+$1.footprint.x*$1.footprint.y}
                        hud.row("yardOccupancy",hud.percent(min(1,occupied/Float(area.outline.area))),accent)
                        hud.row("yardTenants","\(works.count)  /  \(sites.count-works.count)")
                        if let required=area.requiredLines {
                            let active=Set(works.filter{$0.active && $0.enterprise?.solvent != false}.map(\.product))
                            let missing=required.filter{!active.contains($0)}
                            Text(t("yardMissing")+"  "+(missing.isEmpty ? "—":missing.map{t($0.rawValue)}.joined(separator:" · ")))
                                .font(.caption).foregroundStyle(missing.isEmpty ? accent:StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    hud.chip("zoneRemove",false){s.clearPolicy()}
                }
            }
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:11){
            methods
            HStack(spacing:10){
                hud.districts
                Spacer(minLength:0)
                hud.feature("districtColor",$s.showDistrict)
            }
            groups
            if primary == .industrial && areaTool {
                YardControls(s:s,manual:false)
            }
            if primary == .industrial || primary == .commercial {
                IndividualBuildings(s:s,primary:primary)
            }
            if primary == .residential {
                Picker(t("homePattern"),selection:$s.planning.pattern) {
                    ForEach(ResidentialPattern.allCases,id:\.self){p in
                        Text(t(p.rawValue)).tag(p)
                    }
                }.labelsHidden().pickerStyle(.segmented)
                if s.planning.pattern == .housingCourt {
                    if !areaTool {
                        hud.chip("autoCourtBlock",false){s.planning.method = .streetBlock}
                    }
                    Text(t("courtGrowthHint")).font(.caption).foregroundStyle(dim)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            if hasPrograms {
                Picker(t("zoneSecond"),selection:$s.planning.programTab){
                    Text(t("zoneSecond")).tag(false)
                    Text(t("productionDesk")).tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                if s.planning.programTab {SupplyControls(s:s)}
                else {branchPicker}
            }else{branchPicker}
            if !upgrade {
                if let v=town.exchange.demand?.byUse[focus?.target ?? s.use]{hud.row("rci",hud.percent(v),accent)}
                hud.row("paid",hud.money(s.use.build+(focus?.premium ?? 0)),accent)
                hud.feature("zoneOn",$s.wholeRow)
            }else if areaTool {
                hud.feature("zoneAutomatic",$s.planning.active)
                Text(t("zoneGrowthInfo")).foregroundStyle(dim).font(.caption).fixedSize(horizontal:false,vertical:true)
            }
            zoned
        }
    }
}
extension HUD {
    @ViewBuilder func specializationInfo(_ l:Lot)->some View{
        if l.kind.primary != .civic {
            row("zoneParent",t(l.industry?.field?.rawValue ?? l.kind.primary.heading))
            if l.owner>0 {
                chip("holding"+String(l.owner),false){s.competitionPolicy(group:l.owner)}
            }else if let split=l.enterprise?.control?.separated {
                row("holding",t("independentFirm"))
                if split+168>s.city.town.hour {row("splitRecovery","\(split+168-s.city.town.hour) h")}
            }
            if let support=l.supportService {row("supportInput",t(support.rawValue)+"  × \(l.stock[support] ?? 0) · \(l.enterprise?.subscriptionHours ?? 0) h")}
            if l.industry == .cloudDistrict {
                feature("useAccelerators",Binding(get:{l.product == .cloudCompute},set:{enable in
                    s.modifyLot{$0.setCompute(enable)}
                }))
                row("zoneProduct",t(l.product.rawValue),accent)
                row("dataReadiness",percent(l.dataReadiness))
                row("cardLife","\(l.enterprise?.computeHours ?? 0) h")
                Text(t("centreHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
            if l.industry == .spaceport {row("launchFleet",t(l.edition == .regional ? "heavyLift":"slimLift"))}
            if let compound=l.compound {
                row("homePattern",t("housingCourt")+"  ·  "+String(compound.buildings)+" "+t("courtBlocks"),accent)
            }
            row("zoneSecond",t(l.industry?.label ?? "zoneGeneral"),accent)
            if let stamp=l.license{
                row("zoneLevel","\(stamp.grade) / 5")
                ProgressView(value:Double(max(0,stamp.progress))).tint(accent)
                row("zoneFit",percent(stamp.suitability))
            }
            if let yard=l.yard {
                row("yardActual","\(yard.width) × \(yard.depth) m  ·  \(yard.area) m²")
            }
            if l.leisureSite==nil && l.industry?.individual != true {chip("zoneChoose",false){
                s.action = .zoneUpgrade;s.use=l.license?.parent ?? l.kind
                s.planning.focus=l.industry;s.planning.method = .singleParcel
            }}
        }
    }

}
