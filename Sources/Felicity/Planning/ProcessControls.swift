import SwiftUI

struct ProcessControls:View {
    @ObservedObject var s:Studio
    @Binding var target:WorksProcess
    var product:Product?
    var current:WorksProcess?
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private func switchFor(_ unit:TreatmentUnit)->Binding<Bool> {
        Binding(get:{target.units.contains(unit)},set:{v in
            if v {target.units.insert(unit)}else{target.units.remove(unit)}
        })
    }
    private func meter(_ name:String,_ ratio:Float,_ color:Color)->some View {
        VStack(alignment:.leading,spacing:4){
            HStack{
                Text(t(name)).foregroundStyle(dim)
                Spacer()
                Text(h.percent(ratio)).monospacedDigit()
            }.instrument(11)
            Capsule().fill(Color.white.opacity(0.1)).frame(height:4).overlay(alignment:.leading){
                GeometryReader{g in Capsule().fill(color).frame(width:g.size.width*CGFloat(clamp(ratio,0,1)))}
            }
        }
    }
    private var comparison:some View {
        let ratio=target.intensity
        let resources=target.utilities
        let exposure=product?.footprintFactors ?? V4(repeating:1)
        return VStack(alignment:.leading,spacing:7){
            Text(t("processCompare")).instrument(11.5,weight:.medium).foregroundStyle(dim)
            HStack(spacing:12) {
                meter("directAir",exposure.x==0 ? 0:ratio.x,StudioPalette.amber)
                meter("directGround",exposure.y==0 ? 0:ratio.y,StudioPalette.amber)
                meter("directNoise",ratio.z,StudioPalette.amber)
            }
            h.row("worksUtility",h.percent(resources.x)+"  /  "+h.percent(resources.y))
            h.row("dailyWorksCost",h.money(target.daily))
            if let current {h.row("refitPrice",h.money(target.price(after:current)),accent)}
            else {h.row("processInvestment",h.money(target.investment),accent)}
        }.padding(9).recess(10)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            Picker(t("processLine"),selection:$target.line){
                ForEach(ProductionLine.allCases,id:\.self){line in Text(t(line.rawValue)).tag(line)}
            }.pickerStyle(.segmented).labelsHidden().help(t("processLine"))
            LazyVGrid(columns:[GridItem(.flexible(),alignment:.leading),GridItem(.flexible(),alignment:.leading)],spacing:7){
                ForEach(TreatmentUnit.allCases,id:\.self){unit in h.feature(unit.rawValue,switchFor(unit))}
            }
            comparison
            HStack(spacing:5){
                h.chip("cleanRetrofit",target == .clean){target = .clean}
                h.chip("processReset",false){target=current ?? WorksProcess()}
            }
        }
    }
}

struct SupplyControls:View {
    @State private var examined:Product?
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private var planning:PlanningSelection {s.planning}
    private var program:ProductionDistrict {planning.production}
    private var product:Product? {planning.focus?.product(1) ?? program.stage ?? program.family?.final}
    private var target:Use {planning.focus?.target ?? s.use}
    private var familyAvailable:Bool {
        (planning.focus==nil || planning.focus == .distribution) && target != .leisure && target != .hotel
    }
    private func t(_ key:String)->String{s.text(key)}
    private var setup:Binding<WorksProcess> {
        Binding(get:{s.planning.production.equipment ?? WorksProcess()},set:{s.planning.production.equipment=$0})
    }
    @ViewBuilder private var family:some View {
        if familyAvailable {
            let choices=SupplyFocus.districtChoices.filter{target.primary == .industrial || $0.anchor?.primary != .commercial}
            Picker(t("productionSeries"),selection:Binding(get:{program.applicable(to:s.use,branch:planning.focus)?.family.flatMap{choices.contains($0) ? $0:nil}},set:{v in
                s.planning.production.family=v;s.planning.production.stage=nil
            })){
                Text(t("inheritGoods")).tag(SupplyFocus?.none)
                ForEach(choices,id:\.self){f in Text(t(f.rawValue)).tag(Optional(f))}
            }
            if let f=program.family,choices.contains(f) {
                if target == .works {
                    Picker(t("productionStage"),selection:$s.planning.production.stage) {
                        Text(t("balancedDistrict")).tag(Product?.none)
                        ForEach(f.industrialStages.filter{$0 != .flour},id:\.self){a in Text(t(a.rawValue)).tag(Optional(a))}
                    }
                } else {h.row("zoneProduct",t(f.retailProduct.rawValue),accent)}
                if let anchor=f.anchor {
                    Text(t("chainFinishHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                    HStack{
                        h.chip(anchor.label,false){s.placeIndividual(anchor)}
                        if let shop=f.shop {h.chip(shop.label,false){s.placeIndividual(shop)}}
                    }
                }
                if let anchor=f.anchor {IndustryLinks(s:s,branch:anchor)}
                ChainInventory(s:s,product:f.final)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if target == .works && s.action == .site && planning.focus != .spaceport {YardControls(s:s,manual:true)}
            if planning.focus == .agricultural && planning.commodity==nil {
                Text(t("farmProcessing")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                HStack {
                    h.chip(SpecialUse.bakery.label,false){s.placeIndividual(.bakery)}
                    h.chip(SpecialUse.mealCounter.label,false){s.placeIndividual(.mealCounter)}
                }
                ChainInventory(s:s,product:.preparedMeals)
            }else if let branch=planning.focus,let chain=branch.chain {
                h.row("zoneProduct",t(chain.final.rawValue),accent)
                if let partner=branch.tradingPartner {PartnerPlacement(s:s,partner:partner)}
                h.chip("planSuppliers",false){
                    s.chooseCivic(.zoneUpgrade);s.changeBase(.works)
                    let farm=chain == .breadChain || chain == .kitchenChain
                    s.planning.production.family=farm ? nil:chain
                    s.planning.production.stage=nil;s.planning.extraction=nil
                    s.planning.focus=farm ? .agricultural:nil
                    s.planning.programTab = !farm
                }
                IndustryLinks(s:s,branch:branch)
                ChainInventory(s:s,product:chain.final)
            }else if let branch=planning.focus,branch.advancedSector || branch.dedicatedProduct != nil {
                let options=branch.sector ?? [branch.dedicatedProduct].compactMap{$0}
                if let first=options.first {
                    let item=examined.flatMap{options.contains($0) ? $0:nil} ?? first
                    if options.count>1 {
                        Picker(t("zoneProduct"),selection:Binding(get:{item},set:{examined=$0})){
                            ForEach(options,id:\.self){p in Text(t(p.rawValue)).tag(p)}
                        }
                    }else{h.row("zoneProduct",t(item.rawValue),accent)}
                    h.row("zoneInputs",item.ingredient.map{t($0.rawValue)}.joined(separator:" + "))
                    IndustryLinks(s:s,branch:branch)
                    ChainInventory(s:s,product:item)
                }
            }else{family}
            Picker(t("supplyTerms"),selection:$s.planning.production.terms){
                Text(t("inheritTerms")).tag(PurchaseTerms?.none)
                ForEach(PurchaseTerms.allCases,id:\.self){rule in Text(t(rule.rawValue)).tag(Optional(rule))}
            }
            if target == .works {
                Divider()
                h.feature("setEquipment",Binding(get:{program.equipment != nil},set:{
                    s.planning.production.equipment=$0 ? WorksProcess():nil
                }))
                if program.equipment != nil {
                    ProcessControls(s:s,target:setup,product:product)
                    Text(t("processBudgetHint")).instrument(11.5).foregroundStyle(dim)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
        }.padding(.horizontal,4)
    }
}
private struct PartnerPlacement:View {
    @ObservedObject var s:Studio
    let partner:SpecialUse
    var body:some View {
        HStack {
            Text(s.text(partner.primary == .commercial ? "retailPartner":"factoryPartner"))
                .font(.caption).foregroundStyle(dim)
            HUD(s:s).chip(partner.label,false){s.placeIndividual(partner)}
        }
    }
}

/// Current inventory, requested inputs and stock-outs along the chain.
struct ChainInventory:View {
    @ObservedObject var s:Studio
    let product:Product
    private func t(_ key:String)->String{s.text(key)}
    var body:some View {
        let quotes=s.city.town.exchange.quotes
        VStack(alignment:.leading,spacing:6){
            HStack{
                Text(t("productionStage"))
                Spacer()
                Text(t("chainMarket"))
            }.foregroundStyle(dim)
            ForEach(product.supplyStages,id:\.self){p in
                let q=quotes?[p] ?? Quotation(price:p.value)
                HStack(spacing:6){
                    Image(systemName:p.ingredient.isEmpty ? "leaf.fill":p==product ? "shippingbox.fill":"gearshape.2.fill")
                        .foregroundStyle(p==product ? accent:dim)
                        .frame(width:18)
                    Text(t(p.rawValue))
                    Spacer()
                    Text("\(q.offered)  /  \(q.wanted)  /  \(q.shortage)").monospacedDigit()
                        .foregroundStyle(q.shortage>0 ? StudioPalette.amber:StudioPalette.paper)
                }.help(p.ingredient.map{t($0.rawValue)}.joined(separator:" + "))
            }
        }.instrument(11.7).padding(9).recess(10)
    }
}


struct WorksInspector:View {
    @ObservedObject var s:Studio
    let site:Lot
    @State private var editing:WorksProcess?
    private var h:HUD {HUD(s:s)}
    private var draft:Binding<WorksProcess> {
        Binding(get:{editing ?? site.process},set:{editing=$0})
    }
    private func apply(){
        guard let i=s.siteIndex,site.id==s.city.town.lots[i].id,let editing else{return}
        var town=s.city.town
        do {
            try town.refitIndustry([i],process:editing)
            try s.commitTown(town,before:[site],after:[town.lots[i]])
            self.editing=nil
        }catch{s.toast(s.local(error))}
    }
    var body:some View {
        let e=site.siteEmissions
        DisclosureGroup(isExpanded:$s.planning.inspectProduction){
            VStack(alignment:.leading,spacing:9){
                if site.industry == .spaceport {LaunchProgramme(s:s,lot:site)}
                if site.industry == .dryDock {Text(s.text("dockHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)}
                if let branch=site.industry {IndustryLinks(s:s,branch:branch)}
                if site.kind == .works {
                    h.row("processLine",s.text(site.process.line.rawValue),accent)
                    h.row("runningLoad",h.percent(site.processLoad))
                    h.row("directOutput",h.value(e.x,4)+"  /  "+h.value(e.y,4))
                    ProcessControls(s:s,target:draft,product:site.product,current:site.process)
                    h.chip("fitProduction",editing != nil){apply()}
                        .disabled(editing==nil || editing==site.process || s.busy)
                }
                Picker(s.text("supplyTerms"),selection:Binding(get:{site.procurement},set:{v in
                    s.modifyLot{$0.purchaseTerms=v}
                })) {
                    ForEach(PurchaseTerms.allCases,id:\.self){term in Text(s.text(term.rawValue)).tag(term)}
                }
                HStack{
                    h.chip("supplierMap",s.activeLayer == .supplier){s.inspectChain(site,.supplier)}
                    h.chip("customerMap",s.activeLayer == .customer){s.inspectChain(site,.customer)}
                }
                if let partner=site.industry?.tradingPartner {PartnerPlacement(s:s,partner:partner)}
                else if site.farmKitchen {PartnerPlacement(s:s,partner:.mealCounter)}
                else if site.industry == .agricultural && site.product == .flour {PartnerPlacement(s:s,partner:.bakery)}
                ChainInventory(s:s,product:site.product)
            }.padding(.vertical,7)
        }label:{Label(s.text("productionDesk"),systemImage:"shippingbox").instrument(12.5,weight:.semibold)}
    }
}

struct IndividualBuildings:View {
    @ObservedObject var s:Studio
    let primary:LandUse
    var body:some View {
        Menu {
            ForEach(SpecialUse.allCases.filter{$0.individual && $0.primary==primary},id:\.self){branch in
                Button{s.placeIndividual(branch)}label:{
                    if let unlock=branch.unlock,!s.city.town.allows(unlock) {
                        Label(s.text(branch.label)+" · "+s.text(unlock.rawValue),systemImage:"lock.fill")
                    }else{Text(s.text(branch.label))}
                }
            }
        }label:{
            Label(s.text(primary == .industrial ? "factoryMenu":"storeMenu"),systemImage:"building.2")
                .instrument(12,weight:.semibold)
        }.menuStyle(.borderlessButton).fixedSize()
    }
}

struct YardControls:View {
    @ObservedObject var s:Studio
    let manual:Bool
    private var h:HUD {HUD(s:s)}
    private var enabled:Binding<Bool> {manual ? $s.planning.customYard:$s.planning.fillYards}
    var body:some View {
        let yard=s.planning.yardSize
        VStack(alignment:.leading,spacing:7) {
            h.feature(manual ? "customYard":"fillYards",enabled)
            if enabled.wrappedValue {
                DisclosureGroup {
                    h.intSlider("yardWidth",$s.planning.yardSize.width,36...120,1," m")
                    h.intSlider("yardDepth",$s.planning.yardSize.depth,29...120,1," m")
                    Text(s.text(manual ? "manualYardHint":"yardFillHint")).font(.caption).foregroundStyle(dim)
                        .fixedSize(horizontal:false,vertical:true)
                }label:{
                    h.row(manual ? "yardActual":"yardLimit","\(yard.width) × \(yard.depth) m · \(yard.area) m²",accent)
                }
            }
        }.onChange(of:yard){_,_ in s.refreshNeeded=true}
            .onChange(of:enabled.wrappedValue){_,_ in s.refreshNeeded=true}
    }
}
