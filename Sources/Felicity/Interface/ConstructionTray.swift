import SwiftUI
import AppKit
import FelicityContracts

extension Studio {
    /// Bypass overlays for the English line so a translated pack cannot
    /// accidentally print the same text on both baselines.
    func englishSubtitle(_ asset:BuildingAsset)->String? {
        guard chinese, asset.leisureSite != .commonwealthSquare,
              let name=words.en.messages["world."+asset.label.lowercased()]?.pattern,
              name != text(asset.label) else {return nil}
        return name
    }
}

struct DistrictPicker:View {
    @ObservedObject var s:Studio
    var body:some View {
        Menu {
            ForEach(s.city.town.districts.indices,id:\.self){index in
                Button {
                    s.district=index;s.refreshNeeded=true
                } label:{
                    if s.district==index {Label(s.districtName(index),systemImage:"checkmark")}
                    else {Text(s.districtName(index))}
                }
            }
        }label:{
            HStack(spacing:6){
                Circle().fill(districtColor(s.district)).frame(width:9,height:9)
                Text(s.districtName(s.district)).instrument(12)
                Spacer(minLength:1)
                Image(systemName:"chevron.down").font(.system(size:10,weight:.bold)).foregroundStyle(dim)
            }.padding(.horizontal,10).frame(height:30).recess(9)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).help(s.text("deckAt"))
    }
}

struct ConstructionTray:View {
    @ObservedObject var s:Studio
    let width:CGFloat
    let compact:Bool
    private var h:HUD {HUD(s:s)}
    private var asset:BuildingAsset {s.selectedAsset}
    private var group:BuildingGroup {asset.group}
    private func built(_ model:BuildingAsset)->Int? {
        if model.use.uniqueInstitution,let i=s.built.geometry.cache.parcels.institutions[model.use],
           s.city.town.lots.indices.contains(i),s.city.town.lots[i].kind==model.use {
            return s.city.town.lots[i].id
        }
        guard let site=model.leisureSite,site.unique else{return nil}
        return s.built.geometry.cache.parcels.landmarks[site]
    }
    private var hue:Color {swatch(group.color)}
    private var pictureHeight:CGFloat {compact ? 88:119}
    private var detailsWidth:CGFloat {width>1080 ? 303:286}
    @FocusState private var searchFocus:Bool
    @State private var configureIndustry=false
    private func t(_ key:String)->String {s.text(key)}
    private func familyName(_ use:Use)->String {t(use == .traumaBase ? "deckAir":use.rawValue)}
    private var models:[BuildingAsset] {
        switch s.library.list {
        case .family:return asset.variants
        case .recent:return s.library.recent.compactMap{BuildingAsset.index[$0]}
        case .starred:return BuildingAsset.catalogue.filter{s.library.favorite.contains($0.id)}
        case .search:
            let term=s.library.term.trimmingCharacters(in:.whitespacesAndNewlines)
            if term.isEmpty {return BuildingAsset.catalogue}
            let search=CatalogueQuery(term)
            return BuildingAsset.catalogue.filter{search.matches($0,words:s.words)}
        }
    }
    private func switchShelf(_ list:ShelfFilter) {
        s.library.list = s.library.list == list ? .family:list
        searchFocus=s.library.list == .search
    }
    private func collection(_ g:BuildingGroup)->some View {
        let selected=(g==group || g == .shops && group == .business) && s.library.list == .family
        let color=swatch(g.color)
        return Button {
            if group != g,!(g == .shops && group == .business) {
                if g == .landmarksGroup {s.chooseAsset(BuildingAsset(.skyBeacon))}
                else if let u=g.types.first {s.chooseAsset(BuildingAsset(u,s.edition))}
            }
            s.library.list = .family;searchFocus=false
        }label:{
            HStack(spacing:7){
                Image(systemName:g.symbol).font(.system(size:15,weight:.semibold))
                    .foregroundStyle(selected ? ink:color)
                if selected {Text(t(g == .shops ? "serviceZone":g.label)).instrument(12,weight:.bold)}
            }.padding(.horizontal,selected ? 11:0).frame(minWidth:32,maxWidth:.infinity,minHeight:33)
        }.buttonStyle(TouchPoint(on:selected,hue:color)).help(t(g == .shops ? "serviceZone":g.label)).accessibilityLabel(t(g == .shops ? "serviceZone":g.label))
            .fixedSize(horizontal:selected,vertical:true)
    }
    private var toolbar:some View {
        HStack(spacing:5){
            ForEach(BuildingGroup.allCases.filter{$0 != .business},id:\.self){collection($0)}
            Divider().frame(height:24).padding(.horizontal,3)
            BadgeButton(symbol:"magnifyingglass",title:t("deckSearch"),active:s.library.list == .search){switchShelf(.search)}
            BadgeButton(symbol:"star.fill",title:t("deckStar"),active:s.library.list == .starred,tint:StudioPalette.amber){switchShelf(.starred)}
            BadgeButton(symbol:"clock.arrow.circlepath",title:t("deckHistory"),active:s.library.list == .recent){switchShelf(.recent)}
            Divider().frame(height:24).padding(.horizontal,3)
            BadgeButton(symbol:"scope",title:t("inspect")){s.chooseCivic(.inspect)}
            BadgeButton(symbol:"trash",title:t("deckRemove"),tint:StudioPalette.coral){s.chooseCivic(.demolish)}
            BadgeButton(symbol:"xmark",title:t("deckClose")){s.panel=false}
        }
    }
    private func categoryName(_ title:String)->some View {
        Text(title).font(.system(size:12.5,weight:.semibold,design:.rounded))
            .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            .padding(.horizontal,width>1080 ? 12:8).frame(height:28)
    }
    @ViewBuilder private func subbar(_ count:Int)->some View {
        HStack(spacing:6) {
            if s.library.list == .family {
                if group == .shops || group == .business {
                    Menu {
                        Button(t("consumerSector")){s.chooseAsset(BuildingAsset(.retail,s.edition))}
                        ForEach([ServiceField.knowledgeSector,.creativeSector],id:\.self){field in
                            SwiftUI.Section(t(field.rawValue)){
                                ForEach(field.branches,id:\.self){b in
                                    Button(t(b.label)){s.chooseAsset(BuildingAsset(.office,s.edition,branch:b))}
                                }
                                if field == .creativeSector {
                                    Button(t(SpecialUse.policyInstitute.label)){s.placeIndividual(.policyInstitute)}
                                }
                            }
                        }
                    } label: {Text(t(s.planning.focus?.field?.rawValue ?? (group == .shops ? "consumerSector":"knowledgeSector"))).instrument(12)}
                    .menuStyle(.borderlessButton).fixedSize()
                }
                if group == .industry || group == .shops {
                    IndividualBuildings(s:s,primary:s.use.primary)
                }
                if let branch=s.planning.focus {
                    Button{s.planning.focus=nil;s.refreshNeeded=true}label:{
                        Label(t(branch.label),systemImage:"xmark.circle.fill").instrument(12.5).padding(.horizontal,9).frame(height:28)
                    }.buttonStyle(TouchPoint(on:true,hue:hue))
                }
                ForEach(group.types,id:\.self){item in
                    Button {s.chooseAsset(BuildingAsset(item,s.edition))}label:{
                        categoryName(familyName(item))
                    }.buttonStyle(TouchPoint(on:s.use==item && s.planning.focus==nil && asset.leisureSite==nil,hue:hue))
                }
                ForEach(LeisureCollection.allCases.filter{$0.group==group},id:\.self){series in
                    Button {
                        if let first=series.models.first {s.chooseAsset(first)}
                    } label: {
                        categoryName(t(series.rawValue))
                    }.buttonStyle(TouchPoint(on:asset.leisureSite?.collection==series,hue:hue))
                }
            }else{
                BadgeButton(symbol:"chevron.backward",title:t("deckCategory"),extent:28){switchShelf(.family)}
                if s.library.list == .search {
                    HStack(spacing:7){
                        Image(systemName:"magnifyingglass").foregroundStyle(dim)
                        TextField(t("deckFind"),text:$s.library.term).textFieldStyle(.plain)
                            .focused($searchFocus).onSubmit{searchFocus=false}
                        if !s.library.term.isEmpty {
                            Button{s.library.term=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,10).frame(maxWidth:385,minHeight:28).recess(9,selected:searchFocus)
                }else{
                    Text(t(s.library.list == .recent ? "deckHistory":"deckStar")).instrument(14,weight:.bold)
                }
            }
            Spacer(minLength:2)
            Text(t("deckAssets")+"  \(count)").foregroundStyle(dim).instrument(11.5).fixedSize()
            Button{s.chooseCivic(.zoneUpgrade)}label:{
                Label(t(group == .industry ? "planIndustry":"playzone"),systemImage:"square.3.layers.3d").instrument(12).padding(.horizontal,10).frame(height:27)
            }.buttonStyle(TouchPoint()).fixedSize()
        }.frame(height:28)
    }
    private func price(_ asset:BuildingAsset)->Int64 {
        let base=asset.housingStyle(s.planning.pattern)?.construction(asset.price) ?? asset.price
        let program=s.planning.production.applicable(to:asset.use,branch:asset.specialization)
        let land=s.planning.manualYard(asset)?.extraCost(asset) ?? 0
        return base+land+(asset.specialization?.premium ?? 0)+(program?.equipment?.investment ?? 0)
    }
    private func card(_ m:BuildingAsset,single:Bool=false)->some View {
        let selected=asset==m
        let starred=s.library.favorite.contains(m.id)
        let tint=swatch(m.group.color)
        let subtitle=s.englishSubtitle(m)
        let tallCaption=subtitle != nil || m.leisureSite != nil
        let cost=Text(h.compactMoney(price(m))).foregroundStyle(selected ? tint:dim)
        return Button{s.chooseAsset(m);searchFocus=false} label:{
            VStack(spacing:0){
                ZStack(alignment:.topLeading) {
                    LightTable(tint:tint,selected:selected)
                    ModelArt(m.portrait(pattern:s.planning.pattern)).equatable().frame(maxWidth:.infinity,maxHeight:.infinity)
                        .scaleEffect(m.radio==nil ? 1.11:0.86).padding(.top,1)
                    if built(m) != nil {
                        Image(systemName:"building.columns.circle.fill").font(.system(size:19)).foregroundStyle(StudioPalette.amber).padding(8)
                    }else if let unlock=m.specialization?.unlock,!s.city.town.allows(unlock){
                        Image(systemName:"lock.fill").font(.system(size:14)).padding(9).foregroundStyle(StudioPalette.amber)
                    }else if selected {
                        Image(systemName:"checkmark.circle.fill").font(.system(size:18,weight:.semibold))
                            .symbolRenderingMode(.palette).foregroundStyle(ink,tint).padding(9)
                    }else if s.library.list != .family {
                        Image(systemName:m.group.symbol).foregroundStyle(tint).padding(9)
                    }
                }.frame(height:pictureHeight-(tallCaption ? 12:0)).clipped()
                if let english=subtitle {
                    VStack(spacing:1) {
                        Text(t(m.label)).instrument(12,weight:.bold).allowsTightening(true)
                        Text(english).font(.system(size:10.5,weight:.semibold,design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.74).allowsTightening(true).foregroundStyle(dim)
                        cost.instrument(10.7)
                    }.fixedSize(horizontal:false,vertical:true)
                        .padding(.horizontal,5).frame(maxWidth:.infinity).frame(height:44)
                }else if !single {
                    // Keep every price on the same baseline across a row of variants.
                    VStack(spacing:1) {
                        Text(t(m.label)).font(.system(size:compact || tallCaption ? 11.8:12.5,weight:.bold,design:.rounded))
                            .lineLimit(tallCaption ? 2:1).minimumScaleFactor(0.8).allowsTightening(true)
                            .multilineTextAlignment(.center).frame(height:tallCaption ? 28:15)
                        cost.instrument(compact || tallCaption ? 10.7:11.5)
                    }.padding(.horizontal,5).frame(maxWidth:.infinity).frame(height:tallCaption ? 44:32)
                }else{
                    HStack(spacing:7) {
                        Text(t(m.label)).instrument(compact ? 12:13,weight:.bold).allowsTightening(true)
                        Spacer(minLength:0)
                        cost.instrument(compact ? 10.5:11.7).fixedSize()
                    }.padding(.horizontal,compact ? 8:11).frame(height:32)
                }
            }
            .background(selected ? tint.opacity(0.129):Color.black.opacity(0.203)).clipShape(RoundedRectangle(cornerRadius:13))
            .overlay{RoundedRectangle(cornerRadius:13).strokeBorder(selected ? tint:.white.opacity(0.114),lineWidth:selected ? 1.8:0.85)}
            .contentShape(RoundedRectangle(cornerRadius:13))
        }.buttonStyle(.plain).help(m.leisureSite.map{t($0.story)} ?? (t(m.label)+"   ·   "+familyName(m.use)))
        .overlay(alignment:.topTrailing){
            Button{s.favorite(m)} label:{
                Image(systemName:starred ? "star.fill":"star").font(.system(size:12,weight:.semibold))
                    .foregroundStyle(starred ? StudioPalette.amber:.white.opacity(0.83)).frame(width:25,height:25)
                    .background(.black.opacity(0.23),in:Circle())
            }.buttonStyle(.plain).padding(6).help(t("deckFavourite")).accessibilityLabel(t("deckFavourite"))
        }
    }
    private func metric(_ title:String,_ figure:String,_ icon:String)->some View {
        HStack(spacing:0){
            Image(systemName:icon).foregroundStyle(hue).font(.system(size:11.5,weight:.semibold))
                .frame(width:16).padding(.trailing,4)
            Text(t(title)).foregroundStyle(dim).instrument(11,weight:.medium).layoutPriority(1)
            Spacer(minLength:4)
            Text(figure).instrument(12)
        }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }
    @ViewBuilder private var capacity:some View {
        if asset.leisureSite?.unique == true || asset.use.uniqueInstitution {
            metric("landmarkQuota",built(asset)==nil ? "0 / 1":"1 / 1","building.columns")
        }else if asset.specialization == .evFactory {
            let size=s.planning.manualYard(asset)?.size ?? asset.footprint
            metric("dispatchBays",String(DispatchYard(size).capacity),"car.2.fill")
        }else if let permit=s.detailing.permit,permit.asset==asset,permit.modified {
            metric("residents",String(permit.homes),"person.2.fill")
        }else if let radio=asset.radio {
            metric("deviceCapacity",radio.profile.clients.formatted(),"person.2.fill")
        }else if asset.aircraft>0 {
            metric(asset.helidecks==0 ? "garageDroneBay":"deckPads",String(max(asset.helidecks,asset.helidecks==0 ? asset.drones:0)),"airplane.arrival")
        }else if asset.housing>0 {
            metric("residents",String(asset.housing*(asset.housingStyle(s.planning.pattern)?.buildings ?? 1)),"person.2.fill")
        }else if let beds=asset.treatmentPlaces {
            metric("deckBeds",String(beds),"bed.double.fill")
        }else if asset.fleet>0 {
            metric("deckCrew",String(asset.fleet),"car.2.fill")
        }else {
            metric("deckFloors",String(asset.floors),"square.3.layers.3d")
        }
    }
    private var details:some View {
        let estate=asset.housingStyle(s.planning.pattern)
        let yard=s.planning.manualYard(asset)
        let scale=yard?.scale(asset) ?? 1
        let jobs=s.detailing.permit?.asset==asset && s.detailing.permit?.overrideJobs==true ? s.detailing.permit?.workplaces ?? asset.jobs:Int(Float(asset.jobs)*scale)*(estate?.buildings ?? 1)
        let size=yard?.size ?? estate?.footprint ?? asset.footprint
        let lbl="\(Int(size.x))×\(Int(size.y)) m"
        let subtitle=s.englishSubtitle(asset)
        let hasFamily=asset.leisureSite==nil && !asset.use.uniqueInstitution &&
            (asset.use.primary == .civic || asset.use.primary == .business)
        return VStack(alignment:.leading,spacing:compact ? 6:9){
            HStack(spacing:7) {
                Button{s.exhibit = .building(asset)}label:{
                    Image(systemName:"view.3d").foregroundStyle(hue).frame(width:23,height:20)
                }.buttonStyle(.plain).help(t("garageLookup"))
                VStack(alignment:.leading,spacing:0) {
                    Text(t(asset.label)).font(.system(size:15.5,weight:.bold,design:.rounded))
                        .monospacedDigit().allowsTightening(true)
                    if let subtitle {
                        Text(subtitle).instrument(10.5).foregroundStyle(dim)
                    }else if hasFamily {
                        Text(familyName(asset.use)).instrument(11.5).foregroundStyle(dim)
                    }
                }.lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                Spacer(minLength:1)
                if asset.leisureSite != nil || asset.use.uniqueInstitution {
                    if let id=built(asset) {
                        Button {s.selectFacility(id)} label:{
                            Image(systemName:"scope").foregroundStyle(hue)
                        }.buttonStyle(.plain).help(t("deckFocus"))
                    }else if asset.leisureSite?.waterfront == true {Image(systemName:"water.waves").foregroundStyle(hue)}
                }else if asset.use.primary == .residential {
                    Picker(t("homePattern"),selection:$s.planning.pattern){
                        ForEach(ResidentialPattern.allCases,id:\.self){p in Text(t(p.rawValue)).tag(p)}
                    }.labelsHidden().controlSize(.small).fixedSize().help(t("homePattern"))
                       .onChange(of:s.planning.pattern){_,_ in s.refreshNeeded=true}
                }else if asset.use.primary == .industrial || asset.use.primary == .commercial {
                    Button{configureIndustry.toggle()}label:{
                        Label(t("productionDesk"),systemImage:"shippingbox").instrument(11,weight:.medium)
                            .foregroundStyle(hue).padding(4)
                    }.buttonStyle(.plain)
                        .onChange(of:asset.id){_,_ in configureIndustry=false}
                        .popover(isPresented:$configureIndustry){
                            ScrollView {SupplyControls(s:s).padding(14)}.frame(width:350,height:465)
                        }
                }else if subtitle != nil {Text(familyName(asset.use)).instrument(11.5).foregroundStyle(dim)}
            }
            HStack(spacing:12){
                metric("deckSize",lbl,"viewfinder")
                capacity
            }
            HStack(spacing:12){
                metric("deckDaily",h.compactMoney(Int64(Float(asset.upkeep)*scale)*Int64(estate?.buildings ?? 1)),"wrench.adjustable.fill")
                metric("deckJobs",String(jobs),"briefcase.fill")
            }
            if asset.use.uniqueInstitution {
                let issue=s.city.town.institutionIssue(asset.use,parcels:s.built.geometry.cache.parcels)
                Text(t(issue ?? "institutionAvailable")).instrument(11.5,weight:.medium)
                    .foregroundStyle(issue == nil ? hue:StudioPalette.amber).lineLimit(1).minimumScaleFactor(0.7)
            }else if !compact,let site=asset.leisureSite {
                Text(t(site.unique ? (built(asset)==nil ? "landmarkAvailable":"landmarkLimit"):site.waterfront ? "venueNeedsCoast":site.collection.rawValue))
                    .instrument(11.5,weight:.medium).foregroundStyle(hue).lineLimit(1).minimumScaleFactor(0.7)
            }else if let node=asset.radio {
                Text("\(Int(node.profile.radius)) m  ·  "+(node.data ? "\(Int(node.profile.peak)) Mb/s":t("callsOnly"))+"  ·  "+t(node.usesFibre ? "ductBackhaul":"skyBackhaul"))
                    .instrument(11,weight:.medium).foregroundStyle(hue).lineLimit(1).minimumScaleFactor(0.76)
            }else if asset.specialization == .spaceport {
                Text(t(asset.edition == .regional ? "heavyLift":"slimLift")).instrument(11.5,weight:.medium).foregroundStyle(hue)
            }else if !compact,let branch=asset.specialization,branch.individual,let product=branch.product(1) {
                let stock=branch.chain?.shop==branch ? [product]:product.ingredient
                Text(t("zoneInputs")+"  "+stock.map{t($0.rawValue)}.joined(separator:" + "))
                    .instrument(11.5,weight:.medium).foregroundStyle(hue).lineLimit(1).minimumScaleFactor(0.77)
            }else if !compact,let estate {
                Text(t("housingCourt")+"  ·  "+String(estate.buildings)+" "+t("courtBlocks")+"  ·  "+t("courtAccess"))
                    .instrument(11.5,weight:.medium).foregroundStyle(hue)
            }else if !compact {
                Text(t("deckThreshold")).instrument(11.5,weight:.medium).foregroundStyle(dim)
            }
            HStack(spacing:6){
                DistrictPicker(s:s)
                if asset.use.category != 3 && asset.leisureSite == nil {PlacementButton(s:s)}
                BadgeButton(symbol:"square.stack.3d.forward.dottedline.fill",title:t("deckFill"),active:s.wholeRow,tint:hue){
                    s.wholeRow.toggle()
                }.disabled(asset.specialization?.individual == true || asset.leisureSite != nil || asset.use.uniqueInstitution)
                BadgeButton(symbol:"map.fill",title:t("playcityLaw"),active:s.showDistrict,tint:hue){
                    s.chooseCivic(.paintDistrict);s.cityWide=false
                }
                if let i=s.siteIndex {
                    BadgeButton(symbol:"arrow.up.right.square",title:t("deckFocus"),tint:hue){s.selectFacility(s.city.town.lots[i].id)}
                }
            }
        }.padding(.horizontal,5).frame(width:detailsWidth,height:pictureHeight+32)
    }
    @ViewBuilder private func list(_ items:[BuildingAsset])->some View {
        if s.library.list == .family {
            HStack(spacing:9) {ForEach(items){item in card(item,single:items.count==1)}}
        }else if items.isEmpty{
            let status=s.library.list == .starred ? "deckNoStars":s.library.list == .recent ? "deckNoRecent":"deckEmpty"
            Text(t(status)).font(.system(size:13,weight:.medium)).foregroundStyle(dim)
                .frame(maxWidth:.infinity,maxHeight:.infinity).recess(12)
        }else{
            ScrollView(.horizontal){
                LazyHStack(spacing:9){
                    ForEach(items){item in
                        card(item).containerRelativeFrame(.horizontal,count:3,spacing:9)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(.viewAligned).scrollBounceBehavior(.basedOnSize,axes:.horizontal)
        }
    }
    var body:some View {
        let items=models
        VStack(spacing:compact ? 8:10) {
            toolbar
            subbar(items.count)
            HStack(spacing:11){
                details
                Divider().frame(height:pictureHeight+20)
                list(items)
            }.frame(height:pictureHeight+32)
        }.padding(.horizontal,13).padding(.vertical,compact ? 10:12).frame(width:width).cockpit(19,color:hue)
    }
}

struct CatalogueQuery {
    let terms:[String]
    init(_ text:String) {
        let normalized=text.lowercased().replacingOccurrences(of:"×",with:"x")
            .replacingOccurrences(of:" x ",with:"x")
        terms=normalized.split(whereSeparator:{$0.isWhitespace || $0=="#"}).map(String.init)
    }
    func matches(_ m:BuildingAsset,words:Words)->Bool {
        let size=m.standardYard?.size ?? m.footprint
        let footprint="\(Int(size.x))x\(Int(size.y))"
        var keys=[m.label,m.use.rawValue,m.group.label,m.use.primary.label]
        if let site=m.leisureSite {keys += [site.collection.rawValue,site.story]}
        if m.use == .traumaBase {keys.append("deckAir")}
        if let branch=m.specialization {
            keys.append(branch.label)
            if let output=branch.product(1) {keys.append(output.rawValue)}
        }
        let tags=[m.id,m.group.rawValue,m.edition.rawValue,footprint]
        let names=keys.flatMap{k -> [String] in
            let id="world."+k.lowercased()
            return [words.en.messages[id]?.pattern,words.zh.messages[id]?.pattern,
                    words.overlay?.messages[id]?.pattern].compactMap{$0}
        }
        let content=(tags+names).joined(separator:" ").lowercased()
        return terms.allSatisfy{content.contains($0)}
    }
}
