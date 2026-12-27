import CryptoKit
import Foundation
import FelicityContracts
import simd

/// A portable blueprint stores only the canonical position stream. No paths,
/// imported programs, meshlet offsets, or externally supplied LODs are used.
struct EmbeddedModel:Sendable {
    let name:String
    let data:Data
    static let byteLimit=18_000*36

    func validate()throws {
        guard !name.isEmpty,name.utf8.count<=255,name != ".",name != "..",
              !name.contains("/"),!name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains)
        else{throw Violation("badFile")}
        try Task.checkCancellation()
        _=try CommunityModel(data)
    }
}

/// Model slots are append-only. An undo releases exactly the tail added by
/// this command. Every real import enters the same journal, so a subsequent
/// import after undo invalidates the old redo branch like any other edit.
struct ModelInsertion:Sendable {
    var start:Int
    var entries:[EmbeddedModel]
    var bytes:Int {entries.reduce(64){$0+128+$1.name.utf8.count+$1.data.count}}
    func apply(to city:inout City,reverse:Bool)->Bool {
        guard city.art.count==city.decor.names.count,start>=0,start<=Scenery.modelLimit,
              !entries.isEmpty,entries.count<=Scenery.modelLimit-start else{return false}
        if reverse {
            guard start+entries.count==city.art.count,
                  !city.town.lots.contains(where:{($0.customization?.shell?.index ?? -1)>=start}) else{return false}
            for (i,asset) in entries.enumerated() {
                guard city.art[start+i]==asset.data,city.decor.names[start+i]==asset.name else{return false}
            }
            city.art.removeLast(entries.count);city.decor.names.removeLast(entries.count)
        }else{
            guard city.art.count==start else{return false}
            for asset in entries {city.art.append(asset.data);city.decor.names.append(asset.name)}
        }
        return true
    }
}

extension Drawing {
    private static let magic=Data("FELBP004".utf8)
    static let smallLimit=(64<<10)-1
    static let fileLimit=16<<20
    private struct Manifest:Codable {
        struct Entry:Codable {var name:String,length:Int}
        var drawing:Drawing
        var entries:[Entry]
    }
    static func read(_ url:URL)throws->Drawing {
        let limit=url.pathExtension.lowercased()=="felbp" ? fileLimit:smallLimit
        return try load(AssetAdapter.read(url,limit:limit))
    }
    func encoded()throws->Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        guard version==4 else{
            let json=try encoder.encode(self)
            guard json.count<=Self.smallLimit else{throw Violation("capacity")}
            return json
        }
        let entries=models.map{Manifest.Entry(name:$0.name,length:$0.data.count)}
        let manifest=try encoder.encode(Manifest(drawing:self,entries:entries))
        guard manifest.count<=Self.smallLimit else{throw Violation("capacity")}
        var result=Self.magic
        withUnsafeBytes(of:UInt32(manifest.count).littleEndian){result.append(contentsOf:$0)}
        result.append(manifest)
        for model in models {result.append(model.data)}
        result.append(contentsOf:SHA256.hash(data:result))
        guard result.count<=Self.fileLimit else{throw Violation("capacity")}
        return result
    }
    static func load(_ bytes:Data)throws->Drawing {
        guard bytes.starts(with:magic) else{return try legacy(bytes)}
        guard bytes.count<=fileLimit else{throw Violation("capacity")}
        let prefix=magic.count+4
        guard bytes.count>prefix+32 else{throw Violation("badFile")}
        let size=bytes.withUnsafeBytes{Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:magic.count,as:UInt32.self)))}
        let body=bytes.dropLast(32)
        guard size>0,size<=smallLimit,prefix+size<=body.count,
              bytes.suffix(32).elementsEqual(SHA256.hash(data:body)) else{throw Violation("badFile")}
        let directory=try JSONDecoder().decode(Manifest.self,from:body.dropFirst(prefix).prefix(size))
        var drawing=directory.drawing
        guard drawing.version==4,(1...Scenery.modelLimit).contains(directory.entries.count) else{throw Violation("badFile")}
        var offset=body.startIndex+prefix+size
        for entry in directory.entries {
            guard (36...EmbeddedModel.byteLimit).contains(entry.length),entry.length.isMultiple(of:36),
                  entry.length<=body.endIndex-offset else{throw Violation("badFile")}
            let data=body.subdata(in:offset..<(offset+entry.length))
            drawing.models.append(EmbeddedModel(name:entry.name,data:data))
            offset+=entry.length
        }
        guard offset==body.endIndex else{throw Violation("badFile")}
        try drawing.validateStatic()
        return drawing
    }

    func validateStatic()throws {
        guard [1,2,4].contains(version),!id.isEmpty,id.utf8.count<=75,localizedNames==nil,
              (1...128).contains(operations.count),models.count<=Scenery.modelLimit,
              models.isEmpty == (version != 4) else{throw Violation("badFile")}
        var referenced=Set<Int>()
        for op in operations {
            if op.kind == .customModel {
                guard version==4,let index=op.model,models.indices.contains(index) else{throw Violation("badFile")}
                referenced.insert(index)
            }else if op.model != nil || op.flipped != nil {throw Violation("badFile")}
            if version==1 {
                guard abs(op.x)<=100,abs(op.z)<=100,(0.1...30).contains(op.size),
                      op.height==nil,op.yaw==nil,op.color==nil,op.planting==nil else{throw Violation("badFile")}
            }else{
                guard abs(op.x)<=512,abs(op.z)<=512,(0.05...60).contains(op.size),
                      abs(op.height ?? 0)<=120,abs(op.yaw ?? 0)<=2*Float.pi,
                      (0...0xffffff).contains(op.color ?? 0),op.planting?.valid != false,
                      op.planting==nil || (op.kind == .tree && op.planting?.day==0) else{throw Violation("badFile")}
            }
        }
        guard referenced.count==models.count,Set(models.map(\.data)).count==models.count else{throw Violation("badFile")}
        for model in models {try model.validate()}
    }

    /// Preview has only package-local indices. Resolve them at click time,
    /// since loading another city can change every slot while retaining the brush.
    func installation(in city:City,at p:V2,angle:Float,day:Int,mirror:Bool)throws->Edit {
        guard operations.count<=Scenery.siteLimit-city.decor.sites.count else{throw Violation("capacity")}
        var mapping=[Int](),appended=[EmbeddedModel]()
        for model in models {
            if let existing=city.art.firstIndex(of:model.data) {mapping.append(existing)}
            else{
                let slot=city.art.count+appended.count
                guard slot<Scenery.modelLimit else{throw Violation("capacity")}
                mapping.append(slot);appended.append(model)
            }
        }
        var items=run(at:p,angle:angle,day:day,mirror:mirror)
        for i in items.indices where items[i].kind == .customModel {
            guard mapping.indices.contains(items[i].mesh) else{throw Violation("badFile")}
            items[i].mesh=mapping[items[i].mesh]
        }
        var edit=Edit(city.decor.sites,city.decor.sites+items)
        if !appended.isEmpty {edit.models=ModelInsertion(start:city.art.count,entries:appended)}
        return edit
    }
}
