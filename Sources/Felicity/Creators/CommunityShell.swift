import Foundation
import simd
import FelicityContracts

enum CommunityFinish:String,Codable,CaseIterable,Sendable {
    case stone,clinker,metal,glass,tiles,wood
    var surface:Int {
        switch self {
        case .stone:Finish.limestone
        case .clinker:Finish.clinker
        case .metal:Finish.alloy
        case .glass:Finish.curtain
        case .tiles:Finish.ceramic
        case .wood:Finish.cedar
        }
    }
}

/// The city owns the original vertex stream. A slot may be reused after
/// undo, so render caches and pending permits also include its content ID.
final class CommunityShell:Codable,Hashable,Sendable {
    let index:Int
    let content:String
    let finish:CommunityFinish
    init(index:Int,mesh:Data,finish:CommunityFinish) {
        self.index=index;self.content=AssetPack.digest(mesh);self.finish=finish
    }
    static func ==(lhs:CommunityShell,rhs:CommunityShell)->Bool {
        lhs.index==rhs.index && lhs.content==rhs.content && lhs.finish==rhs.finish
    }
    func hash(into hasher:inout Hasher) {
        hasher.combine(index);hasher.combine(content);hasher.combine(finish)
    }
    func installed(in art:[Data])->Bool {
        art.indices.contains(index) && AssetPack.digest(art[index])==content
    }
    static func accepts(_ extent:V3)->Bool {
        simd_reduce_min(extent)>=0.2 && extent.y>0.02*max(extent.x,extent.z)
    }
}

extension City {
    func validateShells()throws {
        var inspected=[Int:String]()
        for lot in town.lots {
            guard let shell=lot.customization?.shell else{continue}
            guard lot.appearance != nil,lot.kind.category != 3,lot.wing==nil,lot.compound==nil,
                  art.indices.contains(shell.index),shell.content.utf8.count==64 else{throw Violation("presetModel")}
            if let id=inspected[shell.index] {
                guard id==shell.content else{throw Violation("presetModel")}
            }else{
                guard shell.installed(in:art),
                      CommunityShell.accepts(try CommunityModel(art[shell.index]).extent) else{throw Violation("presetModel")}
                inspected[shell.index]=shell.content
            }
        }
    }
}

extension Exterior {
    /// Fit the footprint without stretching the source, sharing the same
    /// positive Z frontage as catalogue buildings. Leave a real forecourt.
    mutating func importedBuilding(_ shell:CommunityShell,_ data:Data) {
        let vertices=CommunityModel.points(data)
        guard let first=vertices.first,vertices.count.isMultiple(of:3) else{return}
        let lo=vertices.reduce(first,simd_min),hi=vertices.reduce(first,simd_max)
        let span=hi-lo
        guard CommunityShell.accepts(span) else{return}
        let depth=max(2,d*2-6.5)
        let scale=min((w*2-3)/span.x,depth/span.z,360/span.y)
        let size=span*scale
        let base=V3((hi.x+lo.x)/2,lo.y,(hi.z+lo.z)/2)
        let offset=V3(0,0.48,-1.65)
        block(0,offset.z,0.477,size.x+0.9,size.z+0.9,0.48,Finish.concrete,top:Finish.pale)
        for i in stride(from:0,to:vertices.count,by:3) {
            let a=(vertices[i]-base)*scale+offset
            let b=(vertices[i+1]-base)*scale+offset
            let c=(vertices[i+2]-base)*scale+offset
            let n=cross(b-a,c-a)
            if length_squared(n)<0.0000000001 {continue}
            let roof=abs(n.y)>0.78*length(n)
            tri(a,b,c,roof ? Finish.roof:shell.finish.surface)
        }
        let z=offset.z+size.z*0.5
        let path=min(4.4,max(1.9,size.x*0.35))
        tier=1
        slab(0,(z+d)*0.5,0.026,path,d-z,Finish.tile)
        block(0,z+0.9,0.24,path+0.4,1.42,0.25,Finish.concrete,top:Finish.pale)
        block(0,z+0.45,0.49,path+0.4,1.25,0.25,Finish.concrete,top:Finish.pale)
        if size.y>3.8 && size.x>5 {
            block(0,z+0.11,3.41,path,0.44,2.92,Finish.glass)
            block(0,z+0.9,3.65,path+0.8,2.35,0.18,Finish.alloy,soffit:true)
            tier=2
            for x in [-path*0.5,0,path*0.5] {block(x,z+0.36,3.44,0.077,0.16,2.95,Finish.charcoal)}
            for side:Float in [-1,1] {block(side*(path*0.5+0.22),z+1.8,3.48,0.115,0.115,3.48,Finish.steel)}
            lamps.append([0,3.43,z+1.65])
        }
    }
}

