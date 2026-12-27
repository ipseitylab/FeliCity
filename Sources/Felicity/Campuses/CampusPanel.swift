import SwiftUI
import simd

extension CampusUnit {
    var artwork:String {shared ? asset.id:"campus-"+rawValue}
}
extension CampusKind {
    var iconArt:String {
        switch self {
        case .medicalPark:CampusUnit.outpatientHall.artwork
        case .polytechnic:CampusUnit.workshopHall.artwork
        case .artsInstitute:CampusUnit.artsStudio.artwork
        case .universityPark:CampusUnit.rectorate.artwork
        case .airPortCity:CampusUnit.passengerTerminal.artwork
        }
    }
}
struct Merit:View {
    let level:Int
    var body:some View{
        HStack(spacing:2) {
            ForEach(1...5,id:\.self){i in
                Image(systemName:"star.fill").foregroundStyle(i<=level ? StudioPalette.amber:Color.white.opacity(0.182)).font(.system(size:11))
            }
        }.accessibilityLabel("\(level) / 5")
    }
}
struct CampusPanel:View {
    @ObservedObject var s:Studio
    var h:HUD {HUD(s:s)}
    var choice:CampusControl {s.campus}
    var town:Town {s.city.town}
    var selected:Campus? {s.activeEstate}
    var tone:Color {swatch(selected?.kind.color ?? choice.kind.color)}
    func t(_ key:String)->String {s.text(key)}
    func title(_ entry:Campus)->String {entry.name ?? t(entry.kind.rawValue)+"  \(entry.id)"}
    func note(_ key:String,_ color:Color=dim)->some View{
        Text(t(key)).font(.system(size:11.4,weight:.medium)).foregroundStyle(color).fixedSize(horizontal:false,vertical:true)
    }
    func separator(_ label:String,_ icon:String)->some View {
        HStack(spacing:6){
            Image(systemName:icon).foregroundStyle(tone)
            Text(t(label)).instrument(12.5,weight:.bold).lineLimit(1)
            Rectangle().fill(.white.opacity(0.13)).frame(height:1)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            if !town.estates.isEmpty {picker}
            if choice.tool == .chooseGround || selected==nil {drafting}
            else if let c=selected {
                summary(c)
                HStack(spacing:4) {
                    ForEach(EstateTool.allCases.filter{$0 != .chooseGround && (c.kind.airport || $0 != .airsidePlan)},id:\.self){page in
                        h.chip(page.rawValue,page==choice.tool){s.setEstateTool(page)}
                    }
                }
                if choice.tool == .addFacilities {catalogue(c)}
                else if choice.tool == .airsidePlan {pavement(c)}
                else {
                    if let office=c.medicine {clinical(c,office)}
                    if let year=c.college { UniversityPanel(s:s, campus:c, year:year) }
                    if let air=c.flights {airline(c,air)}
                    if c.college == nil || choice.universityPage == .uniOverview { estateOptions(c) }
                }
            }
        }.onChange(of:choice.placement){_,_ in s.refreshNeeded=true}
    }
    private var picker:some View {
        HStack(spacing:6){
            ChoiceField(s,t("campusPlanner"),selection:Binding(get:{selected?.id ?? 0},set:{id in
                if let region=town.estates.first(where:{$0.id==id}){
                    let run = region.kind.academic && !town.members(id).isEmpty
                    s.pickCampus(region,tab:run ? .runCampus : .addFacilities,center:true)
                }
            }),choices:self.town.estates.map(\.id)){id in
                guard let c=town.estates.first(where:{$0.id==id}) else{return GameOption(t("pickEstate"),"scope")}
                return GameOption(title(c),"building.2.fill",t(c.kind.rawValue),art:c.kind.iconArt,hue:swatch(c.kind.color),badge:"#\(id)")
            }.disabled(town.estates.isEmpty)
            if let c=selected {h.icon("platformLocate","scope"){s.pickCampus(c,tab:choice.tool == .chooseGround ? .addFacilities:choice.tool,center:true)}}
            h.icon("newEstate","plus"){s.setEstateTool(.chooseGround);s.campus.selected=nil;s.siteID=nil}
        }
    }
    private func summary(_ c:Campus)->some View {
        let count=town.lots.lazy.filter{$0.wing?.campus==c.id}.count
        return HStack(spacing:10){
            ZStack {LightTable(tint:tone);ModelArt(c.kind.iconArt).equatable().scaleEffect(1.07)}
                .frame(width:100,height:73).clipShape(RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:5){
                Text(title(c)).instrument(15.4,weight:.bold).lineLimit(1).truncationMode(.middle)
                Merit(level:c.level)
                Text(h.value(Float(c.area.area/10000))+" ha   ·   \(count) "+t("unitCount")).instrument(11.5).foregroundStyle(dim)
            }
            Spacer(minLength:0)
        }.padding(7).recess(13)
    }
    @ViewBuilder private var drafting:some View{
        if choice.planningAirport {
            HStack{
                Label(t("airportBlueprint"),systemImage:"airplane")
                    .instrument(14,weight:.semibold).foregroundStyle(tone)
                Spacer()
                Button(t("campusType")){s.campus.masterPlan=false;s.campus.clearAirport()}
                    .instrument(11.5).buttonStyle(.borderless)
            }
        }else if !choice.expanding {
            separator("campusType","square.grid.2x2.fill")
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:2),spacing:7) {
                ForEach(CampusKind.allCases,id:\.self){kind in
                    let on=kind==choice.kind,hue=swatch(kind.color)
                    Button {
                        s.campus.kind=kind;s.campus.clearAirport();s.campus.outline=[]
                        if kind.airport {s.campus.diameter=2000}
                        else if choice.diameter>950 {s.campus.diameter=330}
                    }label:{
                        VStack(spacing:2){
                            ZStack{
                                LightTable(tint:hue,selected:on)
                                ModelArt(kind.iconArt).equatable().scaleEffect(1.19).padding(2)
                                if on {Image(systemName:"checkmark.circle.fill").foregroundStyle(ink,hue)
                                    .padding(6).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing)}
                            }.frame(height:64).clipShape(RoundedRectangle(cornerRadius:8))
                            Text(t(kind.rawValue)).instrument(12.3,weight:.bold).lineLimit(1).minimumScaleFactor(0.72).frame(height:24)
                        }.padding(3).frame(maxWidth:.infinity)
                    }.buttonStyle(TouchPoint(on:on,hue:hue))
                }
            }
        }
        if choice.kind.airport && !choice.expanding {
            Picker(t("airportBlueprint"),selection:$s.campus.masterPlan){
                Text(t("manualAirport")).tag(false)
                Text(t("airportBlueprint")).tag(true)
            }.pickerStyle(.segmented).labelsHidden().onChange(of:choice.masterPlan){_,_ in
                s.campus.outline=[];s.campus.clearAirport();s.message=""
            }
        }
        if choice.planningAirport {masterPlan}
        else {outlineTools}
    }
    @ViewBuilder private var outlineTools:some View {
        separator("estateBoundary","pentagon")
        Picker(t("estateBoundary"),selection:$s.campus.shape) {
            ForEach(EstateShape.allCases,id:\.self){item in Text(t(item.rawValue)).tag(item)}
        }.labelsHidden().pickerStyle(.segmented).onChange(of:choice.shape){_,_ in s.campus.outline=[]}
        if choice.shape == .campusBrush {h.slider("estateDiameter",$s.campus.diameter,100...(choice.kind.airport ? 4900:1400),10)}
        note(choice.shapeHint)
        if choice.kind.airport {note("airportAreaGuide",StudioPalette.amber)}
        if !choice.outline.isEmpty {
            HStack {
                h.chip("turnBack",false){s.undoCampusPoint()}
                if choice.shape == .campusPolygon {h.chip("paintEstate",true){s.finishCampus()}.disabled(choice.outline.count<3)}
            }
        }
        if let c=selected {h.chip("cancel",false){s.pickCampus(c)}}
    }
    private func tile(_ unit:CampusUnit)->some View {
        let selected=choice.placing && choice.placement.unit==unit
        return Button{s.selectUnit(unit)}label:{
            VStack(alignment:.leading,spacing:4){
                ZStack{
                    LightTable(tint:tone,selected:selected)
                    ModelArt(unit.artwork).equatable().scaleEffect(1.16)
                }.frame(height:72).clipShape(RoundedRectangle(cornerRadius:8))
                Text(t(unit.rawValue)).instrument(12,weight:.bold).lineLimit(1).minimumScaleFactor(0.71).padding(.horizontal,5)
                Text(h.compactMoney(unit.price)).instrument(11.5).opacity(0.84).padding(.horizontal,5)
            }.padding(.top,3).padding(.horizontal,3).padding(.bottom,6)
        }.buttonStyle(TouchPoint(on:selected,hue:tone))
    }
    @ViewBuilder private func catalogue(_ c:Campus)->some View {
        if choice.placing {
            let unit=choice.placement.unit
            HStack{
                Text(t(unit.rawValue)).instrument(14,weight:.bold)
                Spacer()
                Text("\(Int(unit.dimensions.x)) × \(Int(unit.dimensions.y)) m").instrument(11).foregroundStyle(dim)
                h.icon("cancel","xmark"){s.campus.placing=false;s.draft=Draft()}
            }
            if unit.department {
                ChoiceField(s,t("medicalField"),selection:$s.campus.placement.clinic,choices:Specialty.allCases,card:s.departmentCard)
            }
            if unit.faculty {
                ChoiceField(s,t("fieldOfStudy"),selection:$s.campus.placement.faculty,choices:Subject.allCases,card:s.facultyCard)
                if choice.placement.faculty == .businessSchool {note("uniBusinessHint",accent)}
                else if unit == .artsStudio {note("uniStudioHint",accent)}
            }
            if unit == .residenceHall {note("uniHallHint")}
            Picker(t("campusAlignment"),selection:$s.campus.placement.mode) {
                ForEach(SitingMode.allCases,id:\.self){m in Text(t(m.rawValue)).tag(m)}
            }.pickerStyle(.segmented).labelsHidden()
            if choice.placement.mode == .freeOrientation {h.slider("campusBearing",$s.campus.placement.bearing,0...359,1,"°")}
            note("campusFrontHelp")
            if let road=s.draft.building?.lot.wing?.approach {h.row("campusDriveway",h.value(road.metres,0)+" m",accent)}
        }else if let i=s.siteIndex,town.lots[i].wing?.campus==c.id {wing(town.lots[i])}
        else{note("campusLayoutHelp")}
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:2),spacing:7){
            ForEach(c.kind.modules,id:\.self){u in tile(u)}
        }
    }
    @ViewBuilder private func wing(_ lot:Lot)->some View {
        if let w=lot.wing {
            VStack(alignment:.leading,spacing:8) {
                HStack{
                    Text(t(w.unit.rawValue)+"  #\(lot.id)").instrument(13,weight:.bold)
                    Spacer();h.icon("cancel","xmark"){s.siteID=nil}
                }
                if let d=w.clinic {
                    Picker(t("medicalField"),selection:Binding(get:{d},set:{s.amendWing(lot,clinic:$0)})){
                        ForEach(Specialty.allCases,id:\.self){v in Text(t(v.rawValue)).tag(v)}
                    }
                }
                if let d=w.faculty {
                    Picker(t("fieldOfStudy"),selection:Binding(get:{d},set:{s.amendWing(lot,subject:$0)})){
                        ForEach(Subject.allCases,id:\.self){v in Text(t(v.rawValue)).tag(v)}
                    }
                }
                if lot.born+3>town.hour {h.row("campusOpening","\(lot.born+3-town.hour) h",StudioPalette.amber)}
                if w.unit.beds != nil {h.row("careBeds","\(lot.beds)")}
                if w.unit.seats>0 {
                    h.row("studentPlaces",lot.teachingSeats.formatted())
                    h.row("uniLocal",(lot.settlement?.enrolled ?? 0).formatted(),tone)
                }
                if w.unit == .residenceHall { h.row("uniHallBeds",lot.standardHomes.formatted()) }
                h.row("onsiteStaff","\(lot.workers) / \(lot.jobs)")
                HStack {
                    h.chip("inspect",false){s.selectFacility(lot.id)}
                    h.chip("relocateSite",false){s.beginTransfer(lot)}
                    if !lot.duties.isEmpty {h.chip("playMotors",false){s.showGarage(lot)}}
                }
            }.padding(10).recess(12)
        }
    }
    @ViewBuilder func estateOptions(_ current:Campus)->some View {
        separator("estateSettings","slider.horizontal.3")
        TextField(t("estateName"),text:Binding(get:{current.name ?? ""},set:{new in
            s.configureCampus(current.id){$0.name=new.isEmpty ? nil:String(new.prefix(44))}
        })).textFieldStyle(.roundedBorder)
        HStack{
            h.chip("reshapeCampus",false){s.setEstateTool(.chooseGround);s.campus.expanding=true}
            if town.members(current.id).isEmpty && current.flights?.pavements.isEmpty != false {
                h.chip("retireCampus",false){s.retireCampus()}
            }
        }
    }
}
