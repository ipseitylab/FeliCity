import SwiftUI
import AppKit
import simd

extension FleetPaint {
    var title:String {["exteriorStandard","exteriorTaxi","exteriorPolice","exteriorAmbulance","exteriorFire",
                       "exteriorPost","exteriorParcel","exteriorMeal","exteriorPublic","exteriorWorks"][rawValue]}
}
extension VehicleModel {
    var paints:[FleetPaint] {
        var result=Set(FleetDuty.allCases.filter{$0.choices.contains(self)}.map(\.paint))
        result.insert(portraitPaint)
        if self == .courierMoto || self == .courierScooter || self == .airLift || self == .rescueRotor ||
            group == .lightVans || group == .largeTrucks {result.insert(.privateUse)}
        return result.sorted{$0.rawValue<$1.rawValue}
    }
}
extension Exhibition {
    var caption:String {
        switch self {case let .building(v):v.label;case let .vehicle(v,_):v.label}
    }
    var collection:String{
        switch self {case let .building(v):v.leisureSite?.collection.rawValue ?? v.use.rawValue;case let .vehicle(v,_):v.group.rawValue}
    }
    var hue:Color {
        switch self {
        case let .building(v):swatch(v.group.color)
        case let .vehicle(v,paint):FleetDuty.allCases.first{$0.paint==paint && $0.choices.contains(v)}?.color ?? StudioPalette.sky
        }
    }
    var family:[Exhibition] {
        switch self{
        case let .vehicle(model,p):
            model.group.items.map{.vehicle($0,$0.paints.contains(p) ? p:$0.portraitPaint)}
        case let .building(asset):asset.variants.map{.building($0)}
        }
    }
}
/// Only a completed image is published. No vertex arrays are retained by SwiftUI.
struct ModelBrowser:View {
    @ObservedObject var s:Studio
    @State private var pose:PortraitRequest
    @State private var pipeline:ShowroomRenderer?
    @State private var capture:CGImage?
    @State private var origin:PortraitRequest?
    @State private var baseline:Float?
    @State private var problem=false
    @State private var pan=false
    @State private var lightGround=false
    let screen:CGSize
    init(s:Studio,subject:Exhibition,screen:CGSize){
        self.s=s;self.screen=screen
        _pose=State(initialValue:PortraitRequest(subject))
    }
    private var h:HUD{HUD(s:s)}
    private var object:Exhibition{pose.subject}
    private var hue:Color{object.hue}
    private var width:CGFloat{min(1320,screen.width-54)}
    private var height:CGFloat{min(841,screen.height-54)}
    private var small:Bool {height<730}
    private var request:PortraitRequest {
        var packet=pose
        packet.englishSigns = !s.words.active(s.chinese).locale.hasPrefix("zh")
        if case let .building(asset)=object {
            let base=s.siteIndex.map{s.city.town.lots[$0]}
            let matches=(base?.appearance ?? base?.adaptedAirAsset)==asset
            if s.action == .site || s.action == .zoneUpgrade,let court=asset.housingStyle(s.planning.pattern) {
                var form=BuildingForm(asset)
                form.court=court
                packet.building=form
            }else if s.action == .site,let yard=s.planning.manualYard(asset) {
                var form=BuildingForm(asset);form.yard=yard
                packet.building=form
            }else if matches,let site=base {
                packet.building=site.adaptedModel(asset,site.born+3).0
                packet.building?.concertLive=site.isConcertArena && site.id==s.city.town.liveConcertVenue
                if site.industry == .evFactory || site.industry == .evDealer {packet.stock=site.stock[.electricCar] ?? 0}
                packet.apron=site.flightLine
                packet.shift=max(0,s.city.town.hour/24)
            }
            let line=packet.apron ?? asset.flightLine
            if line.count>0 {
                packet.pads=s.city.town.models(line.duty,at:matches ? base:nil)
            }
        }
        return packet
    }
    private func t(_ key:String)->String{s.text(key)}
    private func reset(_ subject:Exhibition) {
        origin=nil;baseline=nil;pan=false
        pose=PortraitRequest(subject)
    }
    private func show(_ thing:Exhibition) {
        if object != thing {capture=nil;reset(thing)}
    }
    private func advance(_ delta:Int) {
        let group=object.family
        guard group.count>1,let i=group.firstIndex(of:object) else{return}
        show(group[(i+delta+group.count)%group.count])
    }
    private func render(_ value:PortraitRequest)async {
        let engine=pipeline ?? ShowroomRenderer(materials:s.renderer.materials)
        pipeline=engine
        do {
            let image=try await engine.render(value)
            guard !Task.isCancelled else{return}
            problem=false;capture=image
            if s.isValidation {s.lastPortrait=value}
        }catch is CancellationError{}catch{
            if !Task.isCancelled {problem=true}
        }
    }
    private func angle(_ title:String,_ heading:Float,_ elevation:Float)->some View {
        Button{
            pose.yaw=heading;pose.pitch=elevation;pose.center = .zero
        }label:{
            Text(t(title)).instrument(12).padding(.horizontal,12).frame(height:29)
        }.buttonStyle(TouchPoint(on:abs(pose.yaw-heading)<0.005 && abs(pose.pitch-elevation)<0.005,hue:hue))
    }
    private var title:some View {
        HStack(spacing:11) {
            Image(systemName:"view.3d").foregroundStyle(hue).font(.system(size:21,weight:.medium))
            VStack(alignment:.leading,spacing:2) {
                Text(t(object.collection)).foregroundStyle(hue).instrument(11.5)
                HStack(alignment:.firstTextBaseline,spacing:9) {
                    Text(t(object.caption)).instrument(19,weight:.bold)
                    if case let .building(asset)=object,let english=s.englishSubtitle(asset) {
                        Text(english).instrument(13).foregroundStyle(dim)
                    }
                }.lineLimit(1).minimumScaleFactor(0.72)
            }
            Spacer()
            if object.family.count>1{
                BadgeButton(symbol:"chevron.backward",title:t("exteriorBack")){advance(-1)}
                BadgeButton(symbol:"chevron.forward",title:t("exteriorChange")){advance(1)}
            }
            Divider().frame(height:25)
            Button{s.exhibit=nil}label:{
                Label(t("exteriorExit"),systemImage:"xmark").instrument(12.5).padding(.horizontal,13).frame(height:31)
            }.buttonStyle(TouchPoint()).keyboardShortcut(.cancelAction)
        }.padding(.horizontal,4).frame(height:49)
    }
    private func rotate(_ size:CGSize)->some Gesture {
        DragGesture(minimumDistance:1,coordinateSpace:.local)
            .onChanged{value in
                if origin==nil {origin=pose}
                guard let start=origin else{return}
                if pan {
                    let a=V2(Float(value.translation.width/size.width),Float(value.translation.height/size.height))
                    pose.center=simd_clamp(start.center+a,V2(repeating:-1.4),V2(repeating:1.4))
                }else{
                    pose.yaw=start.yaw-Float(value.translation.width)*0.009
                    pose.pitch=clamp(start.pitch+Float(value.translation.height)*0.009,0.015,1.563)
                }
            }.onEnded{_ in origin=nil}
            .simultaneously(with:MagnifyGesture().onChanged{value in
                if baseline==nil{baseline=pose.zoom}
                pose.zoom=clamp((baseline ?? 1)*Float(value.magnification),0.53,4)
            }.onEnded{_ in baseline=nil})
    }
    private var scene:some View {
        GeometryReader{container in
            let size=container.size
            ZStack {
                RadialGradient(colors:lightGround ? [swatch(0xe5eaed),swatch(0x9eafb7)]:
                                [swatch(0x435768),swatch(0x122330)],center:.center,startRadius:20,endRadius:size.width*0.71)
                if let capture {
                    Image(decorative:capture,scale:2).resizable().interpolation(.high).aspectRatio(contentMode:.fit)
                        .padding(.vertical,2)
                }else if problem {
                    Label(t("photoError"),systemImage:"exclamationmark.circle").foregroundStyle(StudioPalette.amber)
                }else {ProgressView().controlSize(.regular)}
            }.frame(width:size.width,height:size.height).clipped()
                .contentShape(Rectangle()).gesture(rotate(size))
        }.clipShape(RoundedRectangle(cornerRadius:17))
         .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(.white.opacity(0.11)))
    }
private var orientation:some View {
        HStack(spacing:6) {
            angle("exteriorFront",-0.82,0.245)
            angle("exteriorSide",-Float.pi/2,0.117)
            angle("exteriorRear",2.317,0.243)
            angle("exteriorOver",0,1.563)
            Spacer(minLength:1)
            BadgeButton(symbol:"hand.draw",title:t("exteriorPan"),active:pan,tint:hue){pan.toggle()}
            BadgeButton(symbol:"circle.lefthalf.filled",title:t("exteriorFloor"),active:lightGround,tint:hue){lightGround.toggle()}
            BadgeButton(symbol:"arrow.counterclockwise",title:t("reset")){reset(object)}
        }
    }
    private func thumbnail(_ candidate:Exhibition)->some View {
        let active=candidate==object
        return Button{show(candidate)}label:{
            VStack(spacing:1){
                Group {
                    switch candidate{
                    case let .building(v):ModelArt(v.id)
                    case let .vehicle(v,p):
                        ModelArt(v,ArtCache.url(StudioLight.portraitKey(v,p))==nil ? v.portraitPaint:p)
                    }
                }.frame(width:98,height:59).scaleEffect(1.05)
                Text(t(candidate.caption)).instrument(10.5).lineLimit(1).minimumScaleFactor(0.65)
                if case let .building(asset)=candidate,let english=s.englishSubtitle(asset) {
                    Text(english).instrument(9.5).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(dim)
                }
            }.frame(width:127,height:88)
                .recess(10,selected:active,color:hue).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var row:some View {
        let group=object.family
        return ScrollViewReader{proxy in
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:7){
                    ForEach(group.indices,id:\.self){i in thumbnail(group[i]).id(i)}
                }
            }.onChange(of:object,initial:true){_,new in
                if let i=object.family.firstIndex(of:new){proxy.scrollTo(i,anchor:.center)}
            }
        }.frame(height:89)
    }
    private func vehicle(_ model:VehicleModel,_ paint:FleetPaint)->some View{
        VStack(alignment:.leading,spacing:11) {
            ChoiceField(s,t("exteriorBase"),hint:t("modelBrowse"),selection:Binding(get:{model},set:{v in show(.vehicle(v,v.portraitPaint))}),
                        choices:VehicleGroup.allCases.flatMap(\.items),card:s.modelCard)
            HStack{
                GaugeLabel(title:t(model.aerial ? "garageSpan":"garageSize"),value:h.value(model.long,2)+" m",icon:"ruler",color:hue)
                Spacer()
                GaugeLabel(title:t("garageSpeed"),value:"\(Int(model.topSpeed)) km/h",icon:"speedometer",color:hue)
            }.padding(12).recess(12)
            if model.paints.count>1 {
                h.caption("exteriorFinish")
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                    ForEach(model.paints,id:\.self){p in
                        Button{pose.subject = .vehicle(model,p)}label:{
                            Text(t(p.title)).instrument(12).frame(maxWidth:.infinity,minHeight:28)
                        }.buttonStyle(TouchPoint(on:paint==p,hue:hue))
                    }
                }
            }
            if paint == .privateUse {
                h.caption("exteriorDye")
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:8),spacing:7){
                    ForEach(VehicleModel.lacquer,id:\.self){tone in
                        Button{pose.tone=tone}label:{
                            Circle().fill(swatch(tone)).frame(width:21,height:21)
                                .overlay(Circle().strokeBorder(.white.opacity(pose.tone==tone ? 1:0.35),lineWidth:pose.tone==tone ? 2.1:0.6))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Text(t("exteriorNoChange")).font(.caption).foregroundStyle(dim)
        }
    }
    private func building(_ asset:BuildingAsset)->some View{
        VStack(alignment:.leading,spacing:10){
            h.title(asset.group.label,asset.group.symbol)
            if asset.use.uniqueInstitution {
                let parcels=s.built.geometry.cache.parcels
                h.row("landmarkQuota",parcels.institutions[asset.use]==nil ? "0 / 1":"1 / 1",hue)
                h.caption(s.city.town.institutionIssue(asset.use,parcels:parcels) ?? "institutionAvailable")
            }
            if asset.use.governmentFacility {h.caption(asset.use.rawValue+"Brief").fixedSize(horizontal:false,vertical:true)}
            if let site=asset.leisureSite {
                if site.unique {h.row("landmarkQuota",s.built.geometry.cache.parcels.landmarks[site]==nil ? "0 / 1":"1 / 1",hue)}
                h.caption(site.story).fixedSize(horizontal:false,vertical:true)
            }else {
                ChoiceField(s,t("deckBase"),hint:t("modelBrowse"),selection:Binding(get:{asset.use},set:{u in show(.building(BuildingAsset(u,asset.edition)))}),
                        choices:Use.allCases){u in s.useCard(u,edition:asset.edition)}
            }
            if let z=asset.specialization {h.row("zoneSecond",t(z.label),hue)}
            let yard=request.building.map{$0.yard} ?? asset.standardYard
            let form=request.building ?? BuildingForm(asset)
            let size=yard?.size ?? form.court?.footprint ?? form.module?.dimensions ?? asset.footprint
            h.row("deckSize","\(Int(size.x)) × \(Int(size.y)) m")
            if form.shell==nil {h.row("deckModelHeight",h.value(form.modelHeight,1)+" m")}
            h.row("deckFloors",String(form.floors))
            let apron=request.apron ?? asset.flightLine
            if apron.helidecks>0 {h.row("deckPads",String(apron.helidecks))}
            if apron.chargers>0 {h.row("garageDroneBay",String(apron.chargers))}
            if asset.housing>0 {h.row("residents",String(asset.housing))}
            if let beds=asset.treatmentPlaces{h.row("deckBeds",String(beds))}
            h.row("deckJobs",String(Int(Float(asset.jobs)*(yard?.scale(asset) ?? 1))))
            h.row("cadBill",h.money(asset.totalPrice+(yard?.extraCost(asset) ?? 0)),hue)
            h.row("deckDaily",h.money(asset.upkeep))
            Button {
                s.exhibit=nil;s.chooseCivic(.site);s.chooseAsset(asset);s.library.list = .family
            }label:{
                Label(t("exteriorSet"),systemImage:"hammer.fill").instrument(13).frame(maxWidth:.infinity,minHeight:33)
            }.buttonStyle(TouchPoint(on:true,hue:hue))
        }
    }
    private var inspector:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                switch object {
                case let .building(asset):building(asset)
                case let .vehicle(v,p):vehicle(v,p)
                }
                Divider()
                h.title("exteriorAdjust","slider.horizontal.3")
                h.slider("exteriorZoom",$pose.zoom,0.5...4,0.05," ×")
                h.slider("exteriorLight",Binding(get:{pose.light*180/Float.pi},set:{pose.light=$0*Float.pi/180}),-180...180,1,"°")
                h.slider("exteriorExposure",$pose.brightness,0.35...2,0.05," ×")
                Text(t("exteriorInspect")).font(.system(size:12)).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }.padding(15)
        }.frame(width:small ? 269:292).recess(16)
    }
    var body:some View {
        ZStack {
            Color.black.opacity(0.64).contentShape(Rectangle()).onTapGesture{s.exhibit=nil}
            VStack(spacing:12){
                title
                HStack(spacing:14){
                    VStack(spacing:11){
                        scene
                        orientation
                        if object.family.count>1 {row}
                    }
                    inspector
                }
            }.padding(17).frame(width:width,height:height).cockpit(23,color:hue)
        }.task(id:request) {await render(request)}
    }
}
