import Foundation
import simd
import CivicCore
import FelicityContracts

/// Immutable datum for a single map generation. Consumers share this value by
/// reference. An async job keeps its original datum while another map opens.
final class SurveySheet:Sendable {
    let manifest:MapManifest
    let raw:[UInt16]
    let heights:SurveyHeights
    let submerged:[Bool]
    let hydrograph:ChannelIndex
    init(_ spec:MapManifest,raw:[UInt16]=[])throws {
        try spec.validate()
        guard raw.count==spec.heights*spec.heights else{throw Violation("invalidSurvey")}
        self.manifest=spec;self.raw=raw;hydrograph=ChannelIndex(spec)
        let width=RegionalGrid.width
        let relief:SurveyHeights
        if spec.form == .valley && spec.seaLevel==0 && spec.relief==1 {
            relief=RegionalGrid.survey
        }else{
            let kind=Int32(Landform.allCases.firstIndex(of:spec.form)!)
            relief=try SurveyHeights {values in
                raw.withUnsafeBufferPointer{inData in
                    nonisolated(unsafe) let output=values
                    nonisolated(unsafe) let samples=inData.baseAddress
                    DispatchQueue.concurrentPerform(iterations:64){j in
                        fel_map_rows(output,Int32(width),Int32(j*width/64),Int32((j+1)*width/64),kind,
                                     spec.seed,spec.relief,spec.seaLevel,samples,Int32(spec.heights),
                                     spec.minimum,spec.maximum)
                    }
                }
            }
        }
        heights=relief
        var wet=[Bool](repeating:false,count:RegionalGrid.mapPages*RegionalGrid.mapPages)
        relief.withValues{contents in
            nonisolated(unsafe) let samples=contents
            wet.withUnsafeMutableBufferPointer{b in
                nonisolated(unsafe) let mask=b.baseAddress!
                DispatchQueue.concurrentPerform(iterations:128){r in
                    for c in 0..<128 {
                        let key=r*128+c,first=c*32+r*32*width
                        outer:for i in 0...32 {
                            let off=first+i*width
                            for j in 0...32 where samples[off+j]<0.1 {mask[key]=true;break outer}
                        }
                    }
                }
            }
        }
        submerged=wet
    }
    static let legacy=try! SurveySheet(MapManifest("org.felicity.valley",names:["en":"Valley","zh-Hans":"河谷"],
        form:.valley,seed:0,latitude:-31,architecture:.american,climate:.Cw))
    var isOriginal:Bool {manifest.form == .valley && manifest.relief==1 && manifest.seaLevel==0}
    func ground()->Land {
        var land:Land
        if manifest.form == .valley {
            land=Land.valley()
            if !isOriginal {
                for i in land.bed.indices {
                    land.bed[i]=clamp(land.bed[i]*manifest.relief-manifest.seaLevel,-60,220)
                    land.water[i].x=max(0,-land.bed[i])
                }
            }
        }else {
            var core=Array(repeating:Float.zero,count:Land.count)
            for i in core.indices {
                core[i]=RegionalGrid.height(heights,RegionalGrid.width,(Land.point(i)+WorldScale.half)/8)
            }
            land=Land(bed:core,water:core.map{V4(max(0,-$0),0,0,0)})
        }
        land.region.datum=self
        return land
    }
}
struct MapProject:Sendable {
    // A map may contain a whole edited city. Keeping it inline makes even
    // a terrain-only MapProject (and every PackAsset) as large as City.
    // Share the immutable source and copy the value only when building or
    // exporting. This also bounds stack use during nested backup checks.
    final class Landscape:Sendable {
        let city:City
        init(_ city:City){self.city=city}
    }
    var manifest:MapManifest
    var samples=[UInt16]()
    private(set) var backdrop:Landscape?
    init(_ spec:MapManifest,raw:[UInt16]=[]){manifest=spec;samples=raw}
    init(_ source:SurveySheet){manifest=source.manifest;samples=source.raw}
    func survey()throws->SurveySheet {
        try Task.checkCancellation()
        if let datum=backdrop?.city.land.region.datum,datum.manifest==manifest{return datum}
        return try SurveySheet(manifest,raw:samples)
    }
    init(mapFrom c:City,title:String) {
        var spec=c.land.region.sheet.manifest
        spec.id="local."+UUID().uuidString.lowercased()
        spec.names=["en":title,"zh-Hans":title]
        spec.layout.blocks=0
        spec.start=simd_clamp(c.rig.camera.focus.plane,V2(repeating:-16377),V2(repeating:16377))
        spec.layout.center=spec.start
        spec.latitude=clamp(c.town.environment.latitude,-75,75)
        spec.rainfall=clamp(c.town.environment.rainfall ?? 1,0.05,2.5)
        spec.climate=c.town.environment.regionClimate
        manifest=spec;samples=c.land.region.sheet.raw
        var background=City(land:c.land,plan:c.plan)
        background.decor=c.decor;background.art=c.art
        background.town.gateways=c.town.gateways?.filter{$0.railGate == nil}.map{link in
            var gate=link;gate.lastIn=0;gate.lastOut=0;gate.terminal=nil;return gate
        }
        background.rig=c.rig
        background.land.waterMeter=WaterVariation()
        backdrop=Landscape(background)
    }
    /// Map packages contain a small JSON manifest and contiguous little-endian
    /// elevation rows. No dependency on the source file after import.
    func write(_ url:URL)throws{
        if var map=backdrop?.city {
            map.land.region.datum=try survey()
            try WorldFile.write(map,to:url,preservingMapBackups:true)
            return
        }
        let spec=try manifest.json()
        guard samples.count==manifest.heights*manifest.heights else{throw Violation("invalidSurvey")}
        let count=WorldFile.parts(samples.count*2)
        try Archive.write(to:url,header:.init(tick:0,seed:UInt64(manifest.seed),count:count+1),validateStaged:{ file in
            let check=try Self.read(file)
            guard check.manifest==manifest,check.samples==samples else{throw Violation("invalidSurvey")}
        },backupIsUsable:Self.usableBackup){i in
            if i==0{return .init("MAPD",payload:spec)}
            return .init("DEMR",index:i-1,payload:WorldFile.slice(samples,i-1))
        }
    }
    // A .felmap can be a terrain recipe or a full authored landscape.
    // An export of either kind may replace the other in the same slot.
    static func usableBackup(_ url:URL,_ digest:Data)throws->Bool{
        do {_=try read(url);return true}
        catch is DecodingError {return false}
    }
    static func recover(_ url:URL)throws->(Self,Bool) {
        guard url.pathExtension.lowercased()=="felmap" else{return (try read(url),false)}
        return try WorldFile.recoverGeneration(url){file,recovered in (try read(file),recovered)}
    }
    static func read(_ url:URL)throws->Self{
        if url.pathExtension.lowercased()=="json" {
            let spec=try MapManifest.decode(FileSnapshot.read(url,limit:1<<20))
            guard spec.heights==0 else{throw Violation("invalidSurvey")}
            return Self(spec)
        }
        return try readArchive { try Archive.scan(url,visit:$0) }
    }

    static func unpack(_ bytes:Data)throws->Self {
        guard bytes.count<=AssetPack.Kind.map.byteLimit else{throw Violation("capacity")}
        return try readArchive { try Archive.scan(bytes,visit:$0) }
    }

    /// Terrain and authored landscapes share an envelope. Dispatch on the
    /// first part without closing and reopening a possibly changing file.
    private static func readArchive(_ scan:((Archive.Part)throws->Void)throws->Archive.Header)throws->Self {
        var spec:MapManifest?,raw=[UInt16]()
        var landscape:WorldFile.Reader?
        let header=try scan {part in
            if part.tag=="MANF",spec==nil,landscape==nil {landscape=WorldFile.Reader()}
            if let landscape {try landscape.accept(part);return}
            guard part.version==1 else{throw Violation("invalidSurvey")}
            switch part.tag {
            case "MAPD":
                guard spec==nil,part.index==0 else{throw Violation("invalidSurvey")}
                spec=try MapManifest.decode(part.payload)
            case "DEMR":try Self.append(part,to:&raw,spec:spec)
            default:throw Violation("invalidSurvey")
            }
        }
        if let landscape {
            let base=try landscape.assembled(tick:header.tick)
            guard base.people.isEmpty,base.town.lots.isEmpty,let sheet=base.land.region.datum else{throw Violation("invalidSurvey")}
            var project=Self(sheet);project.backdrop=Landscape(base)
            return project
        }
        guard let spec,raw.count==spec.heights*spec.heights else{throw Violation("invalidSurvey")}
        return Self(spec,raw:raw)
    }
    static func append(_ part:Archive.Part,to raw:inout [UInt16],spec:MapManifest?)throws{
        guard let spec,!part.payload.isEmpty,
              part.index*(Archive.maximumPart/2)==raw.count,part.payload.count%2==0,
              raw.count+part.payload.count/2<=spec.heights*spec.heights else{throw Violation("invalidSurvey")}
        let count=part.payload.count/2
        part.payload.withUnsafeBytes{b in
            let values=[UInt16](unsafeUninitializedCapacity:count){out,n in
                UnsafeMutableRawBufferPointer(out).copyMemory(from:b);n=count
            }
            raw+=values
        }
    }
}
enum MapCatalogue {
    // Foundation resolves both a flat SwiftPM bundle and a macOS bundle
    // with Contents/Resources. Appending to resourceURL can duplicate the
    // Resources component on the flat layout.
    static var builtIn:URL?{Bundle.module.url(forResource:"Maps",withExtension:nil,subdirectory:"Resources")}
    static var library:URL{SavedCity.folder.appendingPathComponent("Maps",isDirectory:true)}
    static func collection(_ folder:URL)throws->[MapManifest] {
        let files=try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isRegularFileKey],options:.skipsHiddenFiles)
        let maps=try files.filter{$0.pathExtension=="json"}.sorted(by:{$0.lastPathComponent<$1.lastPathComponent}).prefix(96).map{try MapProject.read($0).manifest}
        guard !maps.isEmpty,Set(maps.map(\.id)).count==maps.count else{throw Violation("invalidSurvey")}
        return maps
    }
    static func bundled()throws->[MapManifest]{
        guard let folder=builtIn else{throw Violation("invalidSurvey")}
        let maps=try collection(folder)
        guard maps.count==7 else{throw Violation("invalidSurvey")}
        return maps
    }
    static func standard(_ blocks:Int)throws->MapManifest{
        // Example-city generators keep their established sites and street
        // geometry independently of the seven selectable terrain presets.
        let metro=blocks>=18
        let center:V2=metro ? [-4600,-3920]:[-3660,-3400]
        let plan=SettlementPlan(metro ? .canal:.terrace,center:center,degrees:metro ? -6:0,
            spacing:metro ? 121:114,boroughs:[metro ? .glass:.coastal,.american,.heritage,.coastal],blocks:blocks)
        var routes=[BorderRoute(.powerTie,[[-16380,center.y],center],capacity:120),
                    BorderRoute(.pipeTie,[[center.x,-16380],center])]
        if metro {routes.append(BorderRoute(.airCorridor,[[16375,-9200],[9000,-6000],[-2100,-6100]]))}
        let map=MapManifest(metro ? "org.felicity.northbank":"org.felicity.westport",
            names:metro ? ["en":"Northbank","zh-Hans":"北岸都会"]:["en":"Westport","zh-Hans":"海福市"],
            form:metro ? .estuary:.valley,seed:metro ? 971:0,latitude:-31,rainfall:metro ? 1.06:1,
            relief:metro ? 0.83:1,canopy:metro ? 0.88:1,architecture:metro ? .glass:.coastal,
            start:center,layout:plan,routes:routes,climate:metro ? .BS:.Cs)
        try map.validate()
        return map
    }
}

extension MapManifest {
    /// Climate choices remain available regardless of which terrains are
    /// shipped. Retain the selected map's hemisphere and original defaults.
    func profile(for zone:ClimateZone?)->(latitude:Float,rain:Float) {
        guard let zone,zone != effectiveClimate else{return (latitude,rainfall)}
        let profile:(Float,Float)=switch zone {
        case .Af:(7,1.95)
        case .Am:(22,1.56)
        case .Aw:(16,1.07)
        case .As:(15,1.16)
        case .BW:(35,0.36)
        case .BS:(31,0.59)
        case .Cf:(36,0.88)
        case .Cs:(31,0.94)
        case .Cw:(31,1)
        case .Df:(60,1.23)
        case .Ds:(48,0.95)
        case .Dw:(51,1.18)
        case .ET:(69,0.84)
        case .EF:(74,0.52)
        }
        return (copysign(profile.0,latitude),profile.1)
    }
}
