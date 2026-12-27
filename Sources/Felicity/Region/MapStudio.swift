import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FelicityContracts
import simd

extension Studio {
    var mapName:String {
        if let title=city.town.displayName{return title}
        if let k=city.town.nameKey{return text(k)}
        if let spec=city.land.region.datum?.manifest{return spec.name(activeLocale.identifier)}
        return text("valley")
    }
    func browseMaps(_ project:MapProject?=nil){
        guard !busy,!saving,!showMaps else{return}
        if menuPage==nil {cancel()}
        pendingMap=project;showAtlas=false;stopMoving();showMaps=true
    }
    func saveLandscape(){
        guard !busy,!saving else{return}
        let panel=NSSavePanel()
        panel.title=text("mapLandscape");panel.message=text("mapExplain")
        panel.nameFieldStringValue=mapName+".felmap"
        panel.allowedContentTypes=[UTType(filenameExtension:"felmap") ?? .data]
        guard panel.runModal()==(.OK),let url=panel.url else{return}
        let title=AssetTitle.map(url.deletingPathExtension().lastPathComponent,fallback:text("valley"))
        let project=MapProject(mapFrom:city,title:title)
        saving=true
        Task{
            defer{saving=false}
            do{
                try await Task.detached(priority:.utility){try project.write(url)}.value
                toast("landscapeSaved")
            }catch{toast(local(error,fileMessage(error,writing:true)))}
        }
    }
}

struct MapStudio:View {
    @ObservedObject var s:Studio
    @State private var project=MapProject(SurveySheet.legacy)
    @State private var options=[MapManifest]()
    @State private var entrance:MapProject?
    @State private var usingImport=false
    @State private var picture:CGImage?
    @State private var field:Land?
    @State private var thumbnails=[String:CGImage]()
    @State private var routes:SurveyRoutes?
    @State private var detail:CGImage?
    @State private var closeUp=false
    @State private var dragFrame:SurveyFrame?
    @State private var routingIssue=false
    @State private var issue:String?
    @State private var previewIssue:String?
    @State private var status:String?
    @State private var sandbox=false
    @State private var mode=0
    @State private var loadID=0
    @State private var externalName=""
    private var hud:HUD{HUD(s:s)}
    private var spec:MapManifest {project.manifest}
    private var original:MapManifest {
        (usingImport ? entrance?.manifest:options.first{$0.id==spec.id}) ?? spec
    }
    private var climate:Binding<ClimateZone?> {
        Binding(get:{spec.climate},set:{zone in
            let weather=original.profile(for:zone)
            project.manifest.climate=zone
            project.manifest.latitude=weather.latitude
            project.manifest.rainfall=weather.rain
        })
    }
    private var custom:Bool {project.backdrop != nil}
    private var settled:Bool{spec.layout.blocks>0 && !custom}
    private var point:V2{settled ? spec.layout.center:spec.start}
    private var wetStart:Bool{(field?.depth(point) ?? 0)>0.2}
    private var recommended:V2 {settled && original.layout.blocks>0 ? original.layout.center:original.start}
    private var chosenName:String{AssetTitle.map(externalName)}
    private var lock:Bool{s.saving || s.busy}
    private func t(_ key:String)->String{s.text(key)}
    private func name(_ value:MapManifest)->String{value.name(s.activeLocale.identifier)}
    private func choose(_ p:MapProject,imported:Bool=false){
        externalName="";usingImport=imported
        routes=nil;detail=nil;closeUp=false;dragFrame=nil;routingIssue=false
        project=p;issue=nil;previewIssue=nil;status=nil;picture=nil;field=nil;loadID+=1
    }
    private func open(height:Bool){
        let file=NSOpenPanel()
        file.allowedContentTypes=height ? [.png,.tiff]:[.json,UTType(filenameExtension:"felmap") ?? .data]
        file.allowsMultipleSelection=false
        file.message=t(height ? "heightImageRule":"mapImport")
        guard file.runModal()==(.OK),let url=file.url else{return}
        s.loadContent("assetLoading"){
            try height ? (MapProject.fromElevation(url),false):MapProject.recover(url)
        }apply:{loaded in
            let (p,recovered)=loaded
            entrance=p;choose(p,imported:true)
            if recovered {status="mapRecovered"}
        }failed:{error in issue=s.local(error,"invalidSurvey")}
    }
    private func save(){
        let p=NSSavePanel()
        p.nameFieldStringValue=(chosenName.isEmpty ? name(spec):chosenName)+".felmap"
        p.allowedContentTypes=[UTType(filenameExtension:"felmap") ?? .data]
        guard p.runModal()==(.OK),let url=p.url else{return}
        var source=project
        if !chosenName.isEmpty {
            source.manifest.id="local."+UUID().uuidString.lowercased()
            source.manifest.names=["en":chosenName,"zh-Hans":chosenName]
        }
        let output=source
        s.saving=true
        Task{
            defer{s.saving=false}
            do{
                try await Task.detached(priority:.utility){try output.write(url)}.value
                status="landscapeSaved";issue=nil
            }catch{issue=s.local(error,s.fileMessage(error,writing:true))}
        }
    }
    private func build(){
        guard !lock,s.confirmReplace(resume:{build()}) else{return}
        if !spec.layout.valid {issue="mapOutOfBounds";return}
        var source=project
        if !chosenName.isEmpty{source.manifest.names=["en":chosenName,"zh-Hans":chosenName]}
        let input=source,unlimited=sandbox
        s.loadContent("mapBuild"){
            try MetropolitanSession(project:input,sandbox:unlimited)
        }apply:{session in s.install(session)}
        failed:{error in issue=s.local(error,"invalidSurvey")}
    }
    private var artID:String{
        "\(loadID).\(spec.seed).\(spec.relief).\(spec.seaLevel).\(spec.minimum).\(spec.maximum).\(spec.effectiveClimate.group.rawValue)"
    }
    private func loadPreview()async{
        guard loadID>0 else{return}
        let input=project
        previewIssue=nil;field=nil
        do{
            try await Task.sleep(for:.milliseconds(85))
            let result=try await SurveyPreview.shared.render(input)
            try Task.checkCancellation()
            field=result.0;picture=result.1
        }catch{if !Task.isCancelled{previewIssue=s.local(error,"invalidSurvey")}}
    }
    private func updateRoutes()async{
        guard dragFrame==nil else{return}
        routes=nil;detail=nil;routingIssue=false
        guard let field,spec.layout.valid else{return}
        let input=project
        do {
            try await Task.sleep(for:.milliseconds(130))
            let (paths,land)=try await SurveyPreview.shared.routes(input,on:field)
            try Task.checkCancellation()
            routes=paths
            let image=await SurveyPreview.shared.detail(paths.frame,on:land,zone:input.manifest.effectiveClimate)
            try Task.checkCancellation()
            detail=image
        }catch{if !Task.isCancelled{routingIssue=true}}
    }
    private func place(_ p:V2) {
        project.manifest.start=p
        if settled{project.manifest.layout.center=p}
        issue=nil
    }
    private var visibleFrame:SurveyFrame {
        if let dragFrame{return dragFrame}
        guard closeUp else{return .region}
        return routes?.frame ?? .neighbourhood(point,hub:nil,district:Subdivision(spec).span)
    }
    private func map(_ side:CGFloat)->some View{
        ZStack{
            if let picture {
                SurveyMap(s:s,terrain:picture,detail:detail,frame:visibleFrame,roads:routes,spec:spec,
                          point:point,warning:wetStart || !spec.layout.valid,side:side,bundled:!usingImport)
            }else if previewIssue==nil {
                if !usingImport,let thumb=thumbnails[spec.id] {
                    Image(decorative:thumb,scale:1).resizable().opacity(0.68)
                }
                ProgressView()
            }
        }
        .frame(width:side,height:side).background(.black.opacity(0.24))
        .clipShape(.rect(cornerRadius:16))
        .overlay{RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.15),lineWidth:1)}
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged{e in
            guard picture != nil else{return}
            if dragFrame==nil{dragFrame=visibleFrame}
            place(visibleFrame.position(e.location,side:side))
        }.onEnded{_ in dragFrame=nil})
        .accessibilityElement(children:.combine)
        .accessibilityLabel(t(settled ? "mapPin":"mapStart"))
    }
    private func preview(_ side:CGFloat)->some View {
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:10) {
                Text(name(spec)).font(.system(size:20,weight:.semibold)).lineLimit(1)
                Spacer(minLength:0)
                Picker("",selection:$closeUp) {
                    Text(t("mapRegion")).tag(false)
                    Text(t("mapNear")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }.frame(height:30)
            map(side)
            HStack(spacing:8){
                if routes==nil && spec.layout.valid && !routingIssue && previewIssue==nil && dragFrame==nil {
                    ProgressView().controlSize(.small)
                    Text(t("mapDrawingRoads")).font(.callout).foregroundStyle(dim)
                }else{SurveyMap.legend(s,roads:routes,spec:spec)}
                Spacer(minLength:0)
                Button{place(recommended)}label:{Label(t("mapResetPin"),systemImage:"arrow.counterclockwise")}
                    .buttonStyle(.plain).foregroundStyle(accent).disabled(point==recommended)
                    .font(.system(size:12,weight:.medium)).lineLimit(1)
            }.frame(height:21)
        }.frame(width:side)
    }
    private func item(_ m:MapManifest,imported:Bool=false,size:CGFloat)->some View{
        let current=spec.id==m.id && usingImport==imported
        let zone=current ? spec.effectiveClimate:m.effectiveClimate
        return Button{
            if imported,let entrance{choose(entrance,imported:true)}else{choose(MapProject(m))}
        }label:{
            HStack(spacing:11) {
                Group {
                    if let thumb=imported ? (current ? picture:nil):thumbnails[m.id] {
                        Image(decorative:thumb,scale:1).resizable()
                    }else{
                        Image(systemName:imported ? "square.and.arrow.down":"map").foregroundStyle(dim)
                    }
                }.frame(width:size,height:size).background(.black.opacity(0.25)).clipShape(.rect(cornerRadius:8))
                VStack(alignment:.leading,spacing:5) {
                    Text(name(m)).font(.system(size:14,weight:.semibold)).lineLimit(2)
                        .foregroundStyle(current ? accent:.white)
                    Label(t(zone.climateKey),systemImage:zone.symbol)
                        .font(.system(size:11.5,weight:.medium)).foregroundStyle(dim).lineLimit(2)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.padding(7).contentShape(Rectangle()).recess(12,selected:current)
        }.buttonStyle(.plain).accessibilityAddTraits(current ? .isSelected:[])
    }
    private func library(_ height:CGFloat,width:CGFloat)->some View{
        let size=clamp(floor((height-128)/7)-14,40,69)
        return VStack(alignment:.leading,spacing:12){
            HStack {
                hud.title("mapLibrary","square.grid.2x2.fill")
                Text(String(options.count+(entrance==nil ? 0:1))).instrument(12).foregroundStyle(dim)
            }.frame(height:30)
            ScrollView{
                VStack(spacing:7){
                    if let m=entrance?.manifest {item(m,imported:true,size:size)}
                    ForEach(options,id:\.id){item($0,size:size)}
                }
            }.scrollBounceBehavior(.basedOnSize)
            HStack{hud.chip("mapImport",false){open(height:false)};hud.chip("mapDem",false){open(height:true)}}
        }.frame(width:width)
    }
    private var natural:some View {
        VStack(alignment:.leading,spacing:12) {
            hud.row("mapForm",t("form_"+spec.form.rawValue))
            if !custom && spec.form == .heightfield {
                hud.slider("mapLow",$project.manifest.minimum,-60...0,1)
                hud.slider("mapHigh",$project.manifest.maximum,1...220,1)
            }
            ClimateCard(s:s,code:climate,latitude:spec.latitude,rain:spec.rainfall)
            hud.row("latitude",hud.value(abs(spec.latitude))+"° "+(spec.latitude<0 ? "S":"N"))
            let generated = !custom && !spec.routes.contains{$0.mode == .highwayGate}
            let count=project.backdrop?.city.town.gateways?.count ?? (spec.routes.count+(generated ? 2:0))
            hud.row("mapExits",String(count))
            if generated {
                Label(t("mapInterchange"),systemImage:"arrow.triangle.branch")
                    .font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    private func option(_ label:String,_ value:Binding<Bool>)->some View {
        HStack(spacing:8) {
            Text(t(label)).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            Toggle(t(label),isOn:value).labelsHidden()
        }
    }
    private var settlement:some View{
        VStack(alignment:.leading,spacing:12) {
            if !custom {
                option("mapSettled",Binding(get:{settled},set:{on in
                    project.manifest.layout.blocks=on ? (original.layout.blocks>0 ? original.layout.blocks:12):0
                    if on {project.manifest.layout.center=spec.start}
                }))
                if settled {
                    Picker(t("mapTemplate"),selection:$project.manifest.layout.pattern) {
                        ForEach(StreetPattern.allCases,id:\.self){m in Text(t("pattern_"+m.rawValue)).tag(m)}
                    }
                    Stepper(value:$project.manifest.layout.blocks,in:4...43){
                        hud.row("mapSize",String(spec.layout.blocks))
                    }
                    hud.slider("mapSpacing",$project.manifest.layout.spacing,111...158,1)
                    hud.slider("mapRotation",$project.manifest.layout.degrees,-180...180,1,"°")
                    option("mapTransport",$project.manifest.layout.transit)
                }
            }
            Divider()
            option("mapSandbox",$sandbox)
            Label(t("allOpen"),systemImage:"map.fill").font(.callout).foregroundStyle(dim)
                .fixedSize(horizontal:false,vertical:true)
        }.toggleStyle(.switch).controlSize(.small)
    }
    private func inset(_ width:CGFloat)->some View {
        let side=width-2,height=round(side*0.70)
        return Button{closeUp=true}label:{
            ZStack(alignment:.topTrailing) {
                if let picture,let routes {
                    let frame=routes.frame
                    let mid=lerp(point,routes.hub ?? point,0.57)
                    let shift=(side-height)*0.5
                    let y=clamp(side/2-frame.project(mid,side:side).y,-shift,shift)
                    SurveyMap(s:s,terrain:picture,detail:detail,frame:frame,roads:routes,spec:spec,
                              point:point,warning:wetStart,side:side,miniature:true)
                        .offset(y:y).frame(width:side,height:height).clipped()
                }else{
                    Rectangle().fill(.black.opacity(0.11)).frame(width:side,height:height)
                        .overlay{
                            if routingIssue || !spec.layout.valid || previewIssue != nil {
                                Image(systemName:"mappin.slash").font(.title).foregroundStyle(dim)
                            }else{ProgressView().controlSize(.small)}
                        }
                }
                Image(systemName:"arrow.up.left.and.arrow.down.right").font(.system(size:11,weight:.bold))
                    .foregroundStyle(.white).frame(width:25,height:25).background(ink.opacity(0.78),in:Circle()).padding(8)
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(t("mapNear")).accessibilityLabel(t("mapNear"))
    }
    private func site(_ width:CGFloat,expanded:Bool)->some View {
        VStack(alignment:.leading,spacing:0) {
            if expanded {inset(width)}
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Label(t(settled ? "mapCentre":"mapOrigin"),systemImage:"mappin.and.ellipse")
                        .foregroundStyle(accent).font(.system(size:13,weight:.semibold))
                    Spacer()
                    if let field {
                        Text(t("mapElevation")+"  "+hud.value(field.h(point))+" m")
                            .monospacedDigit().font(.system(size:12,weight:.medium))
                    }
                }
                Text(t(settled ? "mapPin":"mapStart")).font(.callout).foregroundStyle(dim)
                    .fixedSize(horizontal:false,vertical:true)
            }.padding(12)
        }.frame(maxWidth:.infinity,alignment:.leading).clipShape(.rect(cornerRadius:12)).recess(12)
    }
    private func settings(_ width:CGFloat,height:CGFloat)->some View {
        VStack(alignment:.leading,spacing:15){
            HStack {
                Text(t("menuNew")).font(.system(size:17,weight:.semibold))
                Spacer()
                hud.icon("closeMap","xmark"){s.showMaps=false}
            }.frame(height:30)
            HStack(spacing:9) {
                Text(t("mapCityName")).font(.callout).foregroundStyle(dim)
                Divider().frame(height:16)
                TextField(name(spec),text:$externalName).textFieldStyle(.plain)
                    .font(.system(size:14,weight:.medium)).accessibilityLabel(t("mapCityName"))
                    .onChange(of:externalName){_,new in
                        if new.count>64 {externalName=String(new.prefix(64))}
                    }
                Image(systemName:"pencil").foregroundStyle(dim)
            }.padding(.horizontal,12).frame(height:38).recess()
            if !usingImport,!options.isEmpty,let key=spec.id.split(separator:".").last {
                VStack(alignment:.leading,spacing:7){
                    Label(t(spec.effectiveClimate.climateKey),systemImage:spec.effectiveClimate.symbol)
                        .font(.system(size:13,weight:.semibold)).foregroundStyle(StudioPalette.amber)
                    Text(t("terrainHint"+key)).font(.system(size:13)).lineSpacing(3).foregroundStyle(dim)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            site(width,expanded:!closeUp && height>=705)
            Picker("",selection:$mode) {
                Text(t("mapProperties")).tag(0)
                Text(t("mapNatural")).tag(1)
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:.infinity)
            ScrollView{if mode==0 {settlement}else{natural}}.scrollBounceBehavior(.basedOnSize)
            if let issue=issue ?? previewIssue {Text(t(issue)).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            else if !spec.layout.valid{Text(t("mapOutOfBounds")).foregroundStyle(.orange)}
            else if let status {Text(t(status)).foregroundStyle(accent)}
            else if wetStart {Text(t("mapWetStart")).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            else if routingIssue {Text(t("mapRouteIssue")).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            HStack(spacing:9){
                Button(action:save) {Image(systemName:"square.and.arrow.up").frame(width:41,height:41)}
                    .buttonStyle(TouchPoint()).help(t("mapPackage")).accessibilityLabel(t("mapPackage"))
                Button(action:build) {
                    Label(t("mapFound"),systemImage:"building.2.fill").font(.system(size:14,weight:.semibold))
                        .frame(maxWidth:.infinity).frame(height:41)
                }.buttonStyle(TouchPoint(on:true)).disabled(!spec.layout.valid)
            }
        }.frame(width:width)
    }
    var body:some View {
        GeometryReader{g in
            let compact=g.size.width<1190
            let left:CGFloat=compact ? 191:226
            let right:CGFloat=compact ? 241:270
            let gap:CGFloat=compact ? 14:21
            let side=max(342,min(900,g.size.width-left-right-2*gap-76,g.size.height-145))
            let height=max(side+71,min(g.size.height-74,665))
            ZStack{
                Color.black.opacity(0.63).onTapGesture{if !lock{s.showMaps=false}}
                HStack(spacing:gap){
                    library(height,width:left)
                    preview(side)
                    settings(right,height:height)
                }.frame(height:height).padding(20).hud(24).tint(accent).disabled(lock)
            }.task{
                do{
                    options=try MapCatalogue.bundled()
                    if let chosen=s.pendingMap {entrance=chosen;choose(chosen,imported:true)}
                    else if let a=options.first{choose(MapProject(a))}
                    for option in options {
                        try Task.checkCancellation()
                        thumbnails[option.id]=await SurveyPreview.shared.thumbnail(option)
                    }
                }
                catch{if !Task.isCancelled{issue="invalidSurvey"}}
            }.task(id:artID){await loadPreview()}
            .task(id:field==nil || dragFrame != nil ? nil:spec){await updateRoutes()}
        }
    }
}
