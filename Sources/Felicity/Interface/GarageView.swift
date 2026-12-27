import SwiftUI

struct DutyStrip:View {
    @ObservedObject var s:Studio
    var body:some View {
        HStack(spacing:5){
            ForEach(FleetPage.allCases,id:\.self) { page in
                Button {
                    if page == .controlRoom {s.changeTool(.traffic)}
                    else {s.trip=nil;s.fleetPage=page}
                } label:{
                    Text(s.text(page.rawValue)).instrument(12.5).frame(maxWidth:.infinity,minHeight:32)
                }.buttonStyle(TouchPoint(on:s.fleetPage==page,hue:page == .controlRoom ? StudioPalette.coral:accent))
            }
        }
    }
}

struct GarageView:View {
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private func t(_ key:String)->String {s.text(key)}
    private var town:Town {s.city.town}
    private var base:Lot? {s.customFleetSite}
    private var role:FleetDuty {s.duty}
    private var options:[VehicleModel] {role.choices}
    private var global:[VehicleModel] {town.models(role)}
    private var selected:[VehicleModel] {town.models(role,at:base)}
    private var hue:Color {role.color}
    private var focused:VehicleModel {
        s.garageFocus.flatMap{options.contains($0) ? $0:nil} ?? selected.first ?? options[0]
    }
    private func restricted(_ model:VehicleModel)->Bool{
        guard let group=role.regulatedClass,!model.aerial else{return false}
        // The 12 m coach chassis is shared by the fuel and battery bodies.
        if role == .coachDuty && model == .city12 {return false}
        return town.cityPolicy.law.denies(group,power:model.power)
    }
    private func needsDeck(_ model:VehicleModel)->Bool{
        role == .airPatrol && base?.flightLine?.supports(model) == false
    }
    private func state(_ model:VehicleModel)->String?{
        if needsDeck(model){return "garageNeedsRoof"}
        if !global.contains(model) && base != nil {return "garageCityBlocked"}
        if restricted(model){return "garagePolicy"}
        if model.aerial && !model.canDepart(town.environment,span:0){return "garageWeather"}
        return nil
    }
    @State private var choosingRole=false
    private func roleOption(_ d:FleetDuty)->some View {
        Button{choosingRole=false;s.useFleet(d)}label:{
            HStack(spacing:8){
                let v=town.models(d,at:base).first ?? d.choices[0]
                ModelArt(v,d.paint,small:true).equatable().frame(width:54,height:44)
                Text(t(d.rawValue)).instrument(12)
                Spacer(minLength:0)
                if role==d {Image(systemName:"checkmark.circle.fill").foregroundStyle(d.color)}
            }.padding(.horizontal,7).contentShape(Rectangle()).recess(9,selected:role==d,color:d.color)
        }.buttonStyle(.plain)
    }
    private var selector:some View {
        Button{choosingRole.toggle()}label:{
            HStack(spacing:9) {
                Image(systemName:role.symbol).font(.system(size:17,weight:.semibold))
                    .frame(width:34,height:34).foregroundStyle(ink)
                    .background(hue,in:RoundedRectangle(cornerRadius:9))
                VStack(alignment:.leading,spacing:1){
                    Text(t("garageType")).foregroundStyle(dim).instrument(10.5)
                    Text(t(role.rawValue)).instrument(15,weight:.bold)
                }
                Spacer()
                Text("\(selected.count) / \(options.count)").instrument(13).foregroundStyle(hue)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:12,weight:.semibold))
            }.padding(.horizontal,9).frame(height:50).recess(12).contentShape(Rectangle())
        }.buttonStyle(.plain).popover(isPresented:$choosingRole,arrowEdge:.trailing){
            VStack(alignment:.leading,spacing:8) {
                Text(t("garageType")).instrument(15,weight:.bold)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:7) {
                    ForEach(base?.duties ?? FleetDuty.groups.flatMap{$0},id:\.self){d in roleOption(d)}
                }
            }.padding(13).frame(width:430).preferredColorScheme(.dark)
        }
    }
    @ViewBuilder private var context:some View {
        if let l=base {
            HStack(spacing:9) {
                if let m=l.asset ?? l.adaptedAirAsset {ModelArt(m.id,small:true).frame(width:44,height:37)}
                else {Image(systemName:l.kind.group.symbol).foregroundStyle(swatch(l.kind.group.color)).frame(width:32)}
                VStack(alignment:.leading,spacing:2){
                    Text(s.vehicleName(l)).instrument(13.5,weight:.bold)
                    Text(t(l.fleet?.enabled[role]==nil ? "garageDefault":"garageLocal")+"  ·  "+s.districtName(l.district))
                        .foregroundStyle(dim).instrument(11,weight:.medium)
                }
                Spacer(minLength:0)
                BadgeButton(symbol:"scope",title:t("garageLink")){s.selectFacility(l.id)}
                BadgeButton(symbol:"globe.asia.australia.fill",title:t("garageAll")){s.showGarage(task:role)}
            }
        }else{
            HStack(spacing:6){
                Image(systemName:"globe.asia.australia.fill").foregroundStyle(hue)
                Text(t("garageAll")).instrument(13)
                Spacer()
                Button{s.exhibit = .vehicle(focused,role.paint)}label:{
                    Label(t("exteriorList"),systemImage:"view.3d").instrument(11.5)
                        .padding(.horizontal,9).frame(height:24)
                }.buttonStyle(TouchPoint())
            }
        }
        selector
        let tasks=base?.duties ?? [.taxiDuty,.airAmbulance,.airPatrol,.postDuty,.mealDuty,.parcelDuty,.logisticsDuty]
        if tasks.count>1 {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:min(7,tasks.count)),spacing:5){
                ForEach(tasks,id:\.self){d in
                    Button{s.useFleet(d)}label:{
                        Image(systemName:d.symbol).font(.system(size:14,weight:.semibold))
                            .foregroundStyle(role==d ? ink:d.color).frame(maxWidth:.infinity,minHeight:29)
                    }.buttonStyle(TouchPoint(on:d==role,hue:d.color)).help(t(d.rawValue)).accessibilityLabel(t(d.rawValue))
                }
            }
        }
    }
    private func modelDetails(_ type:VehicleModel)->some View {
        let aerial=type.aerial
        let power=t(type.power.rawValue)
        let length=h.value(type.long,1)+" m"
        return VStack(alignment:.leading,spacing:7) {
            HStack(spacing:2) {
                Button{s.exhibit = .vehicle(type,role.paint)}label:{
                    ZStack(alignment:.topLeading) {
                        LightTable(tint:hue,selected:true)
                        ModelArt(type,role.paint).equatable()
                            .frame(maxWidth:.infinity,maxHeight:.infinity).scaleEffect(1.08)
                        Image(systemName:"arrow.up.left.and.arrow.down.right")
                            .font(.system(size:10,weight:.heavy)).padding(6)
                            .background(.black.opacity(0.48),in:Circle()).padding(6)
                    }.frame(height:124).clipShape(RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain).help(t("garageLookup"))
                VStack(alignment:.leading,spacing:9){
                    GaugeLabel(title:t("garagePower"),value:power,icon:type.fuel ? "fuelpump.fill":"bolt.fill",color:hue)
                    GaugeLabel(title:t("garageSpeed"),value:"\(Int(type.topSpeed)) km/h",icon:"speedometer",color:hue)
                    if aerial {
                        GaugeLabel(title:t("garageRange"),value:h.value(type.flyingRange/1000)+" km",icon:"location",color:hue)
                    }else{
                        GaugeLabel(title:t("garageSize"),value:length,icon:"ruler",color:hue)
                    }
                }.padding(.leading,7).frame(width:117,alignment:.leading)
            }
            HStack(spacing:4){
                Text(t(type.label)).instrument(13.5,weight:.bold)
                Spacer(minLength:0)
                if let status=state(type) { Text(t(status)).foregroundStyle(StudioPalette.amber).instrument(10.5) }
                else if selected.contains(type){Text(t("garagePicked")).foregroundStyle(hue).instrument(11)}
            }
        }
    }
    private func item(_ vehicle:VehicleModel)->some View {
        let on=selected.contains(vehicle)
        let focus=vehicle==focused
        let unavailable=base != nil && (!global.contains(vehicle) || needsDeck(vehicle))
        return HStack(spacing:0) {
            Button{s.garageFocus=vehicle}label:{
                VStack(alignment:.leading,spacing:2){
                    ModelArt(vehicle,role.paint).equatable().frame(maxWidth:.infinity,minHeight:58,maxHeight:58)
                        .scaleEffect(vehicle.isRail ? 1.26:1.19)
                    Text(t(vehicle.label)).instrument(10.8).foregroundStyle(on ? .white:dim)
                        .frame(maxWidth:.infinity,alignment:.center)
                }.padding(.horizontal,6).padding(.top,2).padding(.bottom,7)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).opacity(unavailable ? 0.44:1).help(t("garageFocus"))
        }
        .frame(maxWidth:.infinity)
        .background {
            LinearGradient(colors:[on ? hue.opacity(0.18):.white.opacity(0.08),.clear],startPoint:.top,endPoint:.bottom)
                .clipShape(RoundedRectangle(cornerRadius:11))
        }
        .recess(11,selected:focus,color:hue)
        .overlay(alignment:.topLeading) {
            Button {
                s.garageFocus=vehicle
                if needsDeck(vehicle) {s.toast("garageAddRoof")}
                else if unavailable {s.toast("garageGlobalOff")}else{s.toggleVehicle(vehicle)}
            }label:{
                Image(systemName:unavailable ? "lock.fill":on ? "checkmark.square.fill":"square")
                    .font(.system(size:15.5,weight:.bold)).foregroundStyle(on ? hue:dim)
                    .frame(width:29,height:28).contentShape(Rectangle())
            }.buttonStyle(.plain).help(t(needsDeck(vehicle) ? "garageAddRoof":unavailable ? "garageGlobalOff":"garageMultipick"))
                .accessibilityLabel(t(vehicle.label)).accessibilityValue(t(on ? "garagePicked":"garageOut"))
        }.overlay(alignment:.topTrailing) {
            if !unavailable && state(vehicle) != nil {
                Image(systemName:"exclamationmark.circle.fill").font(.system(size:12))
                    .foregroundStyle(StudioPalette.amber).padding(7).help(t(state(vehicle) ?? "garagePolicy"))
            }
        }
    }
    private func readiness(_ site:Lot,_ line:FlightLine)->some View {
        let onCall=town.publicWorks?.operations.filter{$0.provider==site.id && $0.kind.flight} ?? []
        return VStack(alignment:.leading,spacing:5){
            ForEach(0..<line.count,id:\.self) {bay in
                let run=onCall.first{$0.landingPad==bay}
                let model=run?.vehicle ?? line.assigned(bay,from:selected,shift:town.hour/24)
                let dock=bay<line.chargers
                HStack(spacing:6){
                    Image(systemName:dock ? "dot.radiowaves.left.and.right":"airplane.circle.fill")
                        .frame(width:16).foregroundStyle(hue)
                    Text(t(dock ? "garageDroneBay":"garageHelideck")+" \(1+(dock ? bay:bay-line.chargers))")
                        .foregroundStyle(dim)
                    Spacer(minLength:3)
                    Text(t(model?.label ?? "garageStandIdle")).lineLimit(1).minimumScaleFactor(0.75)
                    if run != nil {Image(systemName:"location.fill").foregroundStyle(hue).help(t("garageAirborne"))}
                }.instrument(11.5)
            }
            if line.helidecks==0 {
                Button{s.selectFacility(site.id);s.dispatcher.expansions=true}label:{
                    Label(t("garageAddRoof"),systemImage:"plus.circle.fill")
                        .font(.system(size:11.5,weight:.medium)).foregroundStyle(hue).fixedSize(horizontal:false,vertical:true)
                }.buttonStyle(.plain)
            }
        }.padding(9).recess(10)
    }
    private var roster:some View {
        VStack(alignment:.leading,spacing:9){
            HStack(spacing:6){
                Button{s.setRoster([focused])}label:{
                    Text(t("garageOnly")).instrument(12).frame(maxWidth:.infinity,minHeight:29)
                }.buttonStyle(TouchPoint(on:selected==[focused],hue:hue))
                    .disabled(base != nil && (!global.contains(focused) || needsDeck(focused)))
                Button{s.setRoster(nil)}label:{
                    Text(t(base==nil ? "garageEnableAll":"garageRestore")).instrument(12).frame(maxWidth:.infinity,minHeight:29)
                }.buttonStyle(TouchPoint())
            }
            if let site=base,let line=site.flightLine,line.duty==role {
                readiness(site,line)
            }
            if selected.isEmpty {
                Text(t("garageBlocked")).foregroundStyle(StudioPalette.coral).fixedSize(horizontal:false,vertical:true)
            }else if selected.allSatisfy(restricted) {
                Button{s.chooseCivic(.paintDistrict);s.cityWide=true}label:{
                    Label(t("garageFuel"),systemImage:"exclamationmark.triangle.fill")
                        .foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
                }.buttonStyle(.plain)
            }
            LazyVGrid(columns:[GridItem(.flexible(),spacing:7),GridItem(.flexible())],spacing:7){
                ForEach(options){vehicle in item(vehicle)}
            }
            Text(t(role.tip)).foregroundStyle(dim).font(.system(size:11.5,weight:.medium))
                .fixedSize(horizontal:false,vertical:true)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            context
            if role == .taxiDuty && (base==nil || base?.kind == .taxiStand) {HireBoard(s:s)}
            if !s.cabDetails || role != .taxiDuty || base?.kind == .station {
                modelDetails(focused)
                roster
            }
            if base==nil {Text(t("garageNote")).foregroundStyle(dim).font(.caption).fixedSize(horizontal:false,vertical:true)}
        }
    }
}

struct FacilityPortrait:View {
    @ObservedObject var s:Studio
    let lot:Lot
    var body:some View {
        let color=swatch((lot.leisureSite?.collection.group ?? lot.kind.group).color)
        if let asset=lot.appearance ?? lot.adaptedAirAsset ?? lot.industry.map({BuildingAsset(lot.license?.parent ?? lot.kind,.district,branch:$0)}) {
            Button{s.exhibit = .building(asset)}label:{
                ZStack(alignment:.bottomLeading){
                    LightTable(tint:color,selected:true)
                    ModelArt(asset.portrait(pattern:lot.pattern)).equatable().scaleEffect(1.07)
                        .frame(maxWidth:.infinity,maxHeight:.infinity).padding(.bottom,8)
                    LinearGradient(colors:[.clear,ink.opacity(0.85)],startPoint:.center,endPoint:.bottom)
                    HStack {
                        VStack(alignment:.leading,spacing:2) {
                            Text(s.text(asset.label)).instrument(15,weight:.bold)
                            Text(s.text(lot.leisureSite?.collection.rawValue ?? lot.kind.rawValue)+"  ·  #\(lot.id)").instrument(11).foregroundStyle(dim)
                        }
                        Spacer()
                        Image(systemName:"arrow.up.left.and.arrow.down.right").padding(8)
                            .background(.black.opacity(0.22),in:Circle())
                    }.padding(11)
                }.frame(height:145).clipShape(RoundedRectangle(cornerRadius:13))
            }.buttonStyle(.plain).help(s.text("garageLookup"))
        }else{
            HUD(s:s).title(lot.kind.rawValue,"building.2")
        }
    }
}

struct FacilityFleet:View {
    @ObservedObject var s:Studio
    let lot:Lot
    var body:some View {
        if !lot.duties.isEmpty {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:6) {
                    Text(s.text("deckStations")).instrument(12.5)
                    Spacer()
                    Text(s.text("garageOpen")).font(.caption).foregroundStyle(dim)
                }
                ForEach(lot.duties,id:\.self){task in
                    let types=s.city.town.models(task,at:lot)
                    Button{s.showGarage(lot,task:task)}label:{
                        HStack(spacing:5) {
                            Image(systemName:task.symbol).foregroundStyle(task.color).frame(width:22)
                            Text(s.text(task.rawValue)).instrument(12)
                            Spacer(minLength:1)
                            if types.isEmpty {
                                Text(s.text("garageNotSet")).foregroundStyle(StudioPalette.coral).instrument(11)
                            }else{
                                HStack(spacing:-7){
                                    ForEach(types.prefix(3)){model in
                                        ModelArt(model,task.paint,small:true).equatable().frame(width:45,height:36)
                                    }
                                }
                                if types.count>3 {Text("+\(types.count-3)").instrument(11)}
                            }
                            Image(systemName:"chevron.right").foregroundStyle(dim).font(.system(size:10,weight:.bold))
                        }.padding(.horizontal,9).frame(height:42)
                    }.buttonStyle(TouchPoint())
                }
            }
        }
    }
}
