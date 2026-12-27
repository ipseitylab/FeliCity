import SwiftUI
import AppKit
import simd
import FelicityContracts

struct ModelOrigin: Equatable, Sendable {
    let url: URL
    let stamp: FileStamp
    let data: Data
}

extension Studio {
    func installModel(_ origin: ModelOrigin) throws {
        try installModel(name:origin.url.lastPathComponent,data:origin.data,origin:origin)
    }
    func embedModel(name:String,data:Data) throws -> Int {
        if let existing=city.art.firstIndex(of:data) {return existing}
        else {
            var command=Edit(city.decor.sites,city.decor.sites)
            command.models=ModelInsertion(start:city.art.count,entries:[
                EmbeddedModel(name:name,data:data)])
            var candidate=city
            guard command.apply(&candidate,reverse:false) else{throw Violation("capacity")}
            try history.push(command)
            city=candidate
            canUndo=history.canUndo;canRedo=history.canRedo;revision &+= 1
            dirty=true
        }
        return city.art.count-1
    }
    func installModel(name:String,data:Data,origin:ModelOrigin?=nil) throws {
        meshID=try embedModel(name:name,data:data)
        modelOrigin=origin
        detail = .customModel
        chooseDetailTool(.placeModel)
        scale=1
    }
}

private struct ModelPose: Equatable {
    var id: String
    var tint, lod, season: Int
    var yaw, light: Float
}

private actor CommunityPreview {
    let materials: Materials
    var renderer: StudioLight?
    init(_ materials: Materials) {self.materials = materials}

    func preview(_ asset: CommunityModel, pose: ModelPose) throws -> CGImage {
        try Task.checkCancellation()
        guard let device = materials.textures.first?.device else {throw Violation("gpu")}
        let screen = try renderer ?? StudioLight(device,size:640,materials:materials)
        renderer = screen
        let points = CommunityModel.points(asset.levels[pose.lod])
        var mesh = [V4]()
        mesh.reserveCapacity(points.count)
        for i in stride(from:0,to:points.count,by:3) {
            let a=points[i], b=points[i+1], c=points[i+2]
            let normal=normalize(cross(b-a,c-a))
            let snow = pose.season == 3 && normal.y > 0.56
            let color = Float(snow ? 0xe6eff8:pose.tint)
            mesh.append(contentsOf:[V4(a,color),V4(b,color),V4(c,color)])
        }
        try Task.checkCancellation()
        let model = try screen.uploadMesh(mesh)
        let exposure:[Float] = [1,1.2,0.91,0.82]
        let lens = StudioLight.camera(model.bounds,yaw:pose.yaw,pitch:0.43,aspect:4.0/3,
            margin:0.86,light:pose.light,exposure:exposure[pose.season])
        return try screen.expose(model,lens:lens,receiver:true)
    }
}

struct CommunityAssetPanel: View {
    @ObservedObject var s: Studio
    var data: Data
    @State private var asset: CommunityModel?
    @State private var errorKey: String?
    @State private var watchIssue: String?
    @State private var picture: CGImage?
    @State private var pictureID: String?
    @State private var preview: CommunityPreview?
    @State private var light: Float = 0
    @State private var lod = 0
    @State private var season = 0
    @State private var incoming: ModelOrigin?
    @State private var monitor = false

    // Watch only a file selected explicitly in this session. New geometry is
    // previewed in isolation. Existing instances keep their saved mesh IDs.
    private func watch(_ source: ModelOrigin, original: CommunityModel) async {
        var stamp = source.stamp
        while !Task.isCancelled {
            do {try await Task.sleep(for:.seconds(1))} catch {return}
            let next = await Task.detached(priority:.utility) {FileStamp(source.url)}.value
            guard !Task.isCancelled else {return}
            guard next != stamp else {continue}
            incoming = nil
            do {
                let snapshot = try await AssetAdapter.reload(source.url)
                guard !Task.isCancelled else {return}
                stamp = snapshot.stamp
                let bytes = snapshot.asset.levels[0]
                incoming = bytes == source.data ? nil : ModelOrigin(url:source.url,stamp:stamp,data:bytes)
                asset = snapshot.asset
                watchIssue = nil
            } catch {
                guard !Task.isCancelled else {return}
                let issue = s.assetMessage(error)
                if issue != "busy", issue != "fileChanged" {stamp = next}
                asset = original
                watchIssue = issue
            }
        }
    }

    private func export(_ model: CommunityModel) {
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.json]
        picker.nameFieldStringValue = "FeliCity-model.json"
        guard picker.runModal() == .OK, let url=picker.url else {return}
        do {try model.export().write(to:url,options:.atomic);s.toast("modelExported")}
        catch {s.toast("saveError")}
    }

    var body: some View {
        let h = HUD(s:s)
        let source = s.modelOrigin?.data == data ? s.modelOrigin:nil
        VStack(alignment:.leading,spacing:7) {
            if let asset {
                let pose = ModelPose(id:asset.descriptor.id,tint:s.colors[s.designColor],lod:lod,
                    season:season,yaw:s.rotationRadians-0.68,light:light*Float.pi/180)
                Group {
                    if let picture {
                        Image(decorative:picture,scale:2).resizable().scaledToFit()
                    } else if errorKey == nil {ProgressView()}
                }.frame(maxWidth:.infinity,minHeight:118,maxHeight:198)
                 .background(.black.opacity(0.25),in:RoundedRectangle(cornerRadius:9))
                 .task(id:pose) {
                     if pictureID != pose.id {picture=nil}
                     let screen = preview ?? CommunityPreview(s.renderer.materials)
                     preview = screen
                     do {
                         let frame = try await screen.preview(asset,pose:pose)
                         if !Task.isCancelled {picture=frame;pictureID=pose.id;errorKey=nil}
                     } catch {if !Task.isCancelled {errorKey="gpu"}}
                 }
                let span = asset.extent*s.scale
                h.row("modelExtent",[span.x,span.z,span.y].map{h.value($0)}.joined(separator:" × ")+" m")
                h.row("modelStats","\(asset.levels[lod].count/36) / \(asset.meshlets[lod].count)")
                Picker(s.text("modelQuality"),selection:$lod) {
                    ForEach(0..<4,id:\.self) {i in Text("L\(i)").tag(i)}
                }.pickerStyle(.segmented)
                Picker(s.text("modelSeason"),selection:$season) {
                    ForEach(0..<4,id:\.self) {i in
                        Text(s.text(["modelSpring","modelSummer","modelAutumn","modelWinter"][i])).tag(i)
                    }
                }.pickerStyle(.segmented)
                h.slider("exteriorLight",$light,-180...180,1,"°")
                ForEach(asset.warnings,id:\.self) {warning in
                    Text(s.text(warning)).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                }
                if source != nil {h.feature("modelWatch",$monitor)}
                if let incoming {
                    h.chip("modelInstall",true) {
                        do {try s.installModel(incoming)}
                        catch {s.toast(s.assetMessage(error))}
                    }.disabled(s.busy)
                }
                h.chip("modelExport",false) {export(asset)}
            }
            if let errorKey {Text(s.text(errorKey)).foregroundStyle(.orange)}
            if let watchIssue {Text(s.text(watchIssue)).foregroundStyle(.orange)}
        }.task(id:PreviewKey(data:data,monitor:monitor,source:source)) {
            picture=nil;asset=nil;errorKey=nil;incoming=nil;watchIssue=nil
            let bytes=data
            do {
                let loaded = try await Task.detached(priority:.userInitiated) {try CommunityModel(bytes)}.value
                if !Task.isCancelled {asset=loaded}
                if !Task.isCancelled,monitor,let source {await watch(source,original:loaded)}
            } catch {if !Task.isCancelled {errorKey=s.assetMessage(error)}}
        }
    }
}

private struct PreviewKey: Equatable {
    var data: Data
    var monitor: Bool
    var source: ModelOrigin?
}

extension CommunityModel {
    func libraryPortrait(_ materials: Materials) async throws -> CGImage {
        let pose = ModelPose(id: descriptor.id, tint: 0xaabbc4, lod: 0, season: 1, yaw: -0.68, light: 0)
        return try await CommunityPreview(materials).preview(self, pose: pose)
    }
}
