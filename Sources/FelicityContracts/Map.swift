import Foundation
import simd

/// Coordinates are metres in the surveyed X/Z plane. The centre of the playable
/// square is zero. Sea datum is zero after applying the vertical transform.
public enum Landform:String,Codable,Sendable,CaseIterable {
    // Ordinals are the terrain recipe IDs passed to fel_map_rows.
    case valley,estuary,fjord,isles,mesa,strait,heightfield
    case lagoon,caldera
}
public enum Architecture:String,Codable,Sendable,CaseIterable {
    case american,european,asian,glass,heritage,coastal
    public var ordinal:Int {Self.allCases.firstIndex(of:self)!}
}
public enum StreetPattern:String,Codable,Sendable,CaseIterable {
    case terrace,canal,orthogonal,fan
}
public enum GatewayKind:String,Codable,Sendable,CaseIterable {
    case highwayGate,passengerRail,freightTerminal,seaLane,airCorridor,powerTie,pipeTie
}
public struct BorderRoute:Codable,Sendable,Equatable {
    public var mode:GatewayKind
    public var points:[SIMD2<Float>]
    public var capacity:Int
    public var entering:Bool
    public var exiting:Bool
    public init(_ mode:GatewayKind,_ path:[SIMD2<Float>],capacity:Int=100,entering:Bool=true,exiting:Bool=true) {
        self.mode=mode;points=path;self.capacity=capacity;self.entering=entering;self.exiting=exiting
    }
    public var valid:Bool {
        guard (2...64).contains(points.count),(1...300).contains(capacity),entering || exiting,
              points.allSatisfy({simd_reduce_max(abs($0))<=16384 && $0.x.isFinite && $0.y.isFinite})
        else{return false}
        var length:Float=0
        for (a,b) in zip(points,points.dropFirst()){
            if distance_squared(a,b)<16{return false}
            length+=distance(a,b)
        }
        return length<80_000
    }
}
public struct SettlementPlan:Codable,Sendable,Equatable {
    public var pattern:StreetPattern
    public var center:SIMD2<Float>
    public var degrees:Float
    public var spacing:Float
    public var boroughs:[Architecture]
    public var transit:Bool
    public var blocks:Int
    public init(_ pattern:StreetPattern,center:SIMD2<Float>,degrees:Float=0,spacing:Float=120,
                boroughs:[Architecture]=[],transit:Bool=true,blocks:Int=0) {
        self.pattern=pattern;self.center=center;self.degrees=degrees;self.spacing=spacing
        self.boroughs=boroughs;self.transit=transit;self.blocks=blocks
    }
    public var valid:Bool {
        let clearance=Float(blocks)*spacing*0.735+(blocks>0 ? 1150:0)
        return center.x.isFinite && center.y.isFinite && simd_reduce_max(abs(center))+clearance<16378
            && (-360...360).contains(degrees) && (111...158).contains(spacing)
            && (blocks==0 || (4...43).contains(blocks)) && boroughs.count<=128
    }
}
/// Authored in downstream order. A reference is never treated as an actual
/// discharge or a source of mass by the finite-volume fluid solver.
public struct ChannelSurvey:Codable,Sendable,Equatable {
    public var path:[SIMD2<Float>]
    public var width:Float
    public init(_ path:[SIMD2<Float>],width:Float) {self.path=path;self.width=width}
    public var valid:Bool {
        (2...1024).contains(path.count) && (4...3000).contains(width)
            && path.allSatisfy{simd_reduce_max(abs($0))<=16384 && $0.x.isFinite && $0.y.isFinite}
            && zip(path,path.dropFirst()).allSatisfy{distance_squared($0,$1)>0.01}
    }
}
public struct MapManifest:Codable,Sendable,Equatable {
    public var version:Int=1
    public var id:String
    public var names:[String:String]
    public var form:Landform
    public var seed:UInt32
    public var latitude:Float
    public var rainfall:Float
    public var climate:ClimateZone?
    public var relief:Float
    public var seaLevel:Float
    public var canopy:Float
    public var architecture:Architecture
    public var start:SIMD2<Float>
    public var layout:SettlementPlan
    public var routes:[BorderRoute]
    public var channels:[ChannelSurvey]?
    public var heights:Int
    public var minimum:Float
    public var maximum:Float
    public init(_ id:String,names:[String:String],form:Landform,seed:UInt32=1,
                latitude:Float=38,rainfall:Float=1,relief:Float=1,seaLevel:Float=0,canopy:Float=1,
                architecture:Architecture = .american,start:SIMD2<Float> = .zero,
                layout:SettlementPlan = SettlementPlan(.terrace,center:.zero),routes:[BorderRoute]=[],
                heights:Int=0,minimum:Float = -10,maximum:Float=200,channels:[ChannelSurvey]?=nil,climate:ClimateZone?=nil) {
        self.id=id;self.names=names;self.form=form;self.seed=seed;self.latitude=latitude
        self.rainfall=rainfall;self.climate=climate;self.relief=relief;self.seaLevel=seaLevel;self.canopy=canopy
        self.architecture=architecture;self.start=start;self.layout=layout;self.routes=routes
        self.heights=heights;self.minimum=minimum;self.maximum=maximum;self.channels=channels
    }
    public func validate()throws{
        guard (channels?.count ?? 0)<=128,channels?.allSatisfy(\.valid) != false,
            (channels?.reduce(0){$0+$1.path.count} ?? 0)<=16384,
            version==1,!id.isEmpty,id.count<=120,id.utf8.allSatisfy({(48...57).contains($0) ||
            (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0)}),!id.contains(".."),
            (1...24).contains(names.count),names.values.allSatisfy({$0.utf8.count<=320 &&
                !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
                !$0.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains)}),
            names.keys.allSatisfy({!$0.isEmpty && $0.utf8.count<=40}),(-75...75).contains(latitude),
            (0.05...2.5).contains(rainfall),(0.15...1.8).contains(relief),(-28...34).contains(seaLevel),
            (0...1.6).contains(canopy),start.x.isFinite,start.y.isFinite,simd_reduce_max(abs(start))<16380,
            layout.valid,routes.count<=48,routes.allSatisfy(\.valid),minimum<maximum,
            minimum>=(-60),maximum<=220,form == .heightfield ? (16...4097).contains(heights):heights==0
        else{throw Violation("invalidSurvey")}
    }
    public func name(_ language:String)->String {
        LanguagePack.localizedName(names,locale:language) ?? names.sorted(by:{$0.key<$1.key}).first?.value ?? id
    }
    public static func decode(_ data:Data)throws->Self{
        guard data.count<=Archive.maximumPart else{throw Violation("invalidSurvey")}
        let result=try JSONDecoder().decode(Self.self,from:data)
        try result.validate();return result
    }
    public func json()throws->Data {
        try validate()
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        let formatted=try encoder.encode(self)
        if formatted.count<=Archive.maximumPart{return formatted}
        // MAPD occupies one page. Dense surveys can exceed that limit
        // through indentation alone, even when all points are valid.
        encoder.outputFormatting.remove(.prettyPrinted)
        let compact=try encoder.encode(self)
        guard compact.count<=Archive.maximumPart else{throw Violation("invalidSurvey")}
        return compact
    }
}
