import SwiftUI

struct CouncilView:View {
    @ObservedObject var s:Studio
    @State private var editing=false
    @State private var name=""
    @FocusState private var naming:Bool
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private var town:Town{s.city.town}
    private var city:CouncilPolicy{town.cityPolicy}
    private var ward:District{town.districts[s.district]}
    private var id:Int? {s.cityWide ? nil:s.district}
    private var hue:Color {s.cityWide ? StudioPalette.sky:districtColor(s.district)}
    private var raw:TrafficLaw {s.cityWide ? city.law:ward.law}
    private var applied:TrafficLaw {s.cityWide ? city.law:town.law(s.district)}
    private func scope(_ wide:Bool)->some View {
        let on=wide==s.cityWide
        return Button {
            s.cityWide=wide;s.districtTrail=[];s.paintDistrict=false
            if !wide && [1,5,6,9].contains(s.lawTab) {s.lawTab=0}
            editing=false
        }label:{
            Label(t(wide ? "lawCityTab":"lawDistrictTab"),systemImage:wide ? "building.2.fill":"map.fill")
                .instrument(13).frame(maxWidth:.infinity,minHeight:34)
        }.buttonStyle(TouchPoint(on:on,hue:hue))
    }
    private var banner:some View {
        let stats=s.cityWide ? WardFacts(population:town.population,employed:town.occupiedJobs,properties:town.lots.count):
            s.districtCursor.population(town,in:s.district)
        return HStack(spacing:6){
            ModelArt(BuildingAsset(s.cityWide ? .office:.mixed,.regional).id).equatable()
                .frame(width:77,height:62).scaleEffect(1.23)
            VStack(alignment:.leading,spacing:5) {
                Text(s.cityWide ? s.mapName:s.districtName(s.district)).instrument(15,weight:.bold)
                HStack(spacing:9){
                    Label(stats.population.formatted(),systemImage:"person.2.fill").help(t("lawResidents"))
                    Label(stats.properties.formatted(),systemImage:"building.fill").help(t("lawLocations"))
                }.instrument(11.5).foregroundStyle(hue)
                if !s.cityWide {Text(t("lawSpace")+"   "+h.value(stats.area,3)+" km²").instrument(10.5).foregroundStyle(dim)}
            }
            Spacer(minLength:1)
            if !s.cityWide {BadgeButton(symbol:"scope",title:t("lawLocate")){s.centerDistrict()}}
            BadgeButton(symbol:s.showDistrict ? "eye.fill":"eye.slash",title:t("lawMarks"),active:s.showDistrict,tint:hue){
                s.showDistrict.toggle()
                if !s.showDistrict {s.paintDistrict=false}
            }
        }.padding(.horizontal,9).frame(height:78).recess(13)
    }
    private func border(_ key:String,_ symbol:String,draw:Bool,remove:Bool=false)->some View{
        let on=s.paintDistrict==draw && (!draw || s.eraseDistrict==remove)
        return Button {
            s.districtTrail=[];s.paintDistrict=draw;s.eraseDistrict=remove;s.showDistrict=true
        }label:{
            Label(t(key),systemImage:symbol).instrument(11.5).frame(maxWidth:.infinity,minHeight:28)
        }.buttonStyle(TouchPoint(on:on,hue:remove ? StudioPalette.coral:hue))
    }
    private var selectWard:some View {
        VStack(spacing:8){
            HStack(spacing:6){
                if editing {
                    TextField(t("lawDistrictName"),text:$name).textFieldStyle(.plain)
                        .padding(.horizontal,10).frame(height:30).recess(9,selected:true,color:hue)
                        .focused($naming).onSubmit{finishName()}
                    BadgeButton(symbol:"checkmark",title:t("done"),active:true,tint:hue){finishName()}
                }else{
                    DistrictPicker(s:s).frame(maxWidth:.infinity,alignment:.leading)
                    BadgeButton(symbol:"pencil",title:t("lawName")){
                        name=ward.name ?? "";editing=true;naming=true
                    }
                }
                BadgeButton(symbol:"plus",title:t("deckPlus")){editing=false;s.newDistrict()}
            }
            HStack(spacing:5){
                border("lawPick","cursorarrow",draw:false)
                border("lawDraw","paintbrush.fill",draw:true)
                border("lawErase","eraser.fill",draw:true,remove:true)
            }
            if s.paintDistrict {h.slider("radius",$s.radius,8...370,1)}
        }.onChange(of:s.district){_,_ in editing=false}
    }
    private func finishName(){s.nameDistrict(s.district,name);editing=false;naming=false}
    private func rule(_ category:FleetClass?,_ value:EmissionRule)->some View{
        let checked=category.map{applied[$0]==value} ?? FleetClass.allCases.allSatisfy{applied[$0]==value}
        let locked = !s.cityWide && (category.map{city.law[$0].rawValue>value.rawValue} ?? false)
        let inherited = !s.cityWide && (category.map{city.law[$0].rawValue>raw[$0].rawValue} ?? false)
        let tint:Color=value == .electricOnly ? StudioPalette.meadow:value == .excludeCombustion ? StudioPalette.amber:hue
        return Button{s.setRestriction(category,value,for:id)}label:{
            Group {
                if locked {Image(systemName:"lock.fill").foregroundStyle(dim.opacity(0.48)).font(.system(size:10))}
                else if checked {
                    Image(systemName:inherited ? "lock.fill":"checkmark")
                        .foregroundStyle(ink).font(.system(size:11,weight:.heavy))
                }else{
                    Circle().strokeBorder(.white.opacity(0.33),lineWidth:1).frame(width:10,height:10)
                }
            }.frame(maxWidth:.infinity,minHeight:26)
        }.buttonStyle(TouchPoint(on:checked,hue:tint,radius:7))
            .disabled(locked).accessibilityLabel(t(category?.label ?? "lawAll")+" · "+t(value.label))
            .help(locked || checked && inherited ? t("lawUpper"):t(value.label))
    }
    private func controls(_ category:FleetClass?)->some View {
        HStack(spacing:4){
            HStack(spacing:5){
                Image(systemName:category?.icon ?? "square.stack.3d.up.fill")
                    .font(.system(size:12)).foregroundStyle(category==nil ? hue:dim).frame(width:17)
                Text(t(category?.label ?? "lawAll")).instrument(11.5)
            }.frame(width:102,alignment:.leading)
            ForEach(EmissionRule.allCases,id:\.self){v in rule(category,v)}
        }
    }
    private var access:some View{
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:4){
                Text(t("lawGrid")).instrument(12.5,weight:.bold).frame(width:102,alignment:.leading)
                ForEach(EmissionRule.allCases,id:\.self){v in
                    Text(t(v.label)).instrument(11.5).foregroundStyle(dim).frame(maxWidth:.infinity)
                }
            }
            controls(nil)
            Divider()
            ForEach(FleetClass.allCases,id:\.self){category in controls(category)}
            if let id {
                HStack(spacing:9){
                    Button{s.adopt(.access(id,raw,TrafficLaw()))} label:{
                        Label(t("lawPull"),systemImage:"arrow.uturn.backward").instrument(11).padding(7)
                    }.buttonStyle(TouchPoint()).disabled(raw.bits==0)
                    Text(t("lawAuthority")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                }
            }
            Text(t("lawRuleTip")).font(.system(size:11.5,weight:.medium)).foregroundStyle(dim)
                .fixedSize(horizontal:false,vertical:true).padding(.top,3)
            Divider()
            h.feature("motorcycleBan",Binding(get:{applied.motorcyclesBanned},
                set:{s.setMotorcycleBan($0,for:id)})).disabled(!s.cityWide && city.law.motorcyclesBanned)
            Text(t("motorcycleBanTip")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
    private var talent:some View {
        let tier=city.talent
        let report=town.attraction ?? TalentReport()
        return VStack(alignment:.leading,spacing:11){
            HStack(spacing:7){
                Image(systemName:"graduationcap.fill").foregroundStyle(StudioPalette.amber)
                Text(t("talentAttract")).instrument(14,weight:.bold)
                Spacer()
                Text(t("lawGrantArea")).instrument(10.5).foregroundStyle(dim)
            }
            HStack(spacing:5) {
                ForEach(TalentPlan.allCases,id:\.self){choice in
                    Button{if choice != tier {s.adopt(.grant(tier,choice))}}label:{
                        VStack(spacing:6) {
                            Text(t(choice.label)).instrument(11.5)
                            Text("+\(choice.extraPercent)%").instrument(13,weight:.bold)
                        }.frame(maxWidth:.infinity,minHeight:49)
                    }.buttonStyle(TouchPoint(on:choice==tier,hue:StudioPalette.meadow))
                }
            }
            Text(t("talentInfo")).font(.system(size:12)).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:10) {
                GaugeLabel(title:t("talentExtra"),value:"+\(tier.extraPercent)%",icon:"house.fill",color:StudioPalette.meadow)
                    .frame(maxWidth:.infinity,alignment:.leading)
                GaugeLabel(title:t("talentPay"),value:h.money(tier.grant),icon:"banknote.fill",color:StudioPalette.amber)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.padding(12).recess(12)
            PanelRows {
                h.row("talentRent",h.money(tier.rentSupport))
                h.row("talentShared","\(report.sharing.formatted()) / \(report.slots.formatted())")
                h.row("talentPeople",report.recruited.formatted(),accent)
                if report.unfunded>0 {h.row("talentUnfunded",report.unfunded.formatted(),StudioPalette.coral)}
                h.row("talentCost",h.money(report.expense),StudioPalette.amber)
                h.row("talentTotal",h.money(report.total))
            }
            Text(t(tier == .standardGrowth ? "talentWindDown":"lawRollover")).font(.caption)
                .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func measure(_ title:String,_ icon:String,key:AreaService,global:Bool,area:Bool)->some View {
        let on=s.cityWide ? global:area
        let inherited = !s.cityWide && global
        return HStack(spacing:9) {
            Image(systemName:icon).font(.system(size:16)).foregroundStyle(hue).frame(width:25)
            Text(t(title)).instrument(13)
            Spacer(minLength:2)
            if inherited {Label(t("lawInherit"),systemImage:"lock.fill").instrument(11).foregroundStyle(hue)}
            Toggle("",isOn:Binding(get:{on || inherited},set:{value in
                if !inherited {s.adopt(.service(id,key,on,value))}
            })).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(hue).disabled(inherited)
        }.padding(10).recess(12)
    }
    private var services:some View {
        VStack(alignment:.leading,spacing:11){
            measure("greenPolicy","leaf.fill",key:.green,global:city.green,area:ward.green)
            measure("freeTransit","tram.fill",key:.freeTransit,global:city.freeTransit,area:ward.freeTransit)
            Divider()
            h.title("lawBasic","banknote")
            if let id {
                h.intSlider("lawIncome",h.municipal(\.districts[id].tax),0...30)
                h.intSlider("budget",h.municipal(\.districts[id].service),50...150,5)
            }else{
                h.intSlider("tax",h.municipal(\.tax),0...35)
                h.intSlider("budget",h.municipal(\.budget),50...150,5)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11){
            HStack(spacing:6){scope(true);scope(false)}
            if let proposal=s.proposedRules {ProposedRules(s:s,proposal:proposal)}
            banner
            if !s.cityWide {selectWard}
            PolicyGroups(s:s,hue:hue)
            if s.lawTab==4 {EnforcementPanel(s:s,ward:id)}
            else if s.lawTab==3 {CycleLawCard(s:s,district:id)}
            else if s.lawTab==2 {CareChoices(s:s,district:id)}
            else if s.lawTab==5 && s.cityWide {AppLabor(s:s)}
            else if s.lawTab==6 && s.cityWide {StationSecurityPanel(s:s)}
            else if s.lawTab==7 {services}
            else if s.lawTab==9 && s.cityWide {CompetitionPanel(s:s)}
            else if s.lawTab==8 {EnvironmentalOrdinances(s:s,id:id)}
            else if s.lawTab==1 && s.cityWide {talent}
            else {access}
        }.onChange(of:s.cityWide){_,all in if !all && [1,5,6,9].contains(s.lawTab){s.lawTab=0}}
    }
}
