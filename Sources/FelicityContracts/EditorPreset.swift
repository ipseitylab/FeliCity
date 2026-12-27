import Foundation

/// A portable, declarative editor selection. Field names and choices are
/// discoverable from the game's exported PresetCatalog. Files never name
/// code to load, file paths, network endpoints, or saved-city identifiers.
public struct EditorPreset:Sendable,Codable,Equatable {
    public enum Surface:String,Codable,CaseIterable,Sendable {
        case road,interchange,transit,building,district,campus,airport,ordinance,harbor,information,camera,terrain
    }
    public struct Strip:Sendable,Codable,Equatable {
        public let kind:String
        public let direction:Int
        public let widthCM:Int?
        public let paint:Int?
        public let allow:[String]?
        public let speed:Int?
        public init(kind:String,direction:Int=1,widthCM:Int?=nil,paint:Int?=nil,allow:[String]?=nil,speed:Int?=nil) {
            self.kind=kind;self.direction=direction;self.widthCM=widthCM
            self.paint=paint;self.allow=allow;self.speed=speed
        }
    }
    public static let version=1
    public let api:Int
    public let id:String
    public let editor:Surface
    public let names:[String:String]
    public let settings:[String:String]
    public let strips:[Strip]?
    /// References a verified sibling in the same .felpack. Never a URL.
    public let modelKey:String?

    public init(id:String,editor:Surface,names:[String:String],settings:[String:String],
                strips:[Strip]?=nil,modelKey:String?=nil) {
        api=Self.version;self.id=id;self.editor=editor;self.names=names;self.settings=settings
        self.strips=strips;self.modelKey=modelKey
    }
    public func title(locale:String)->String {
        LanguagePack.localizedName(names,locale:locale) ?? id
    }
    public func validate()throws {
        func text(_ string:String,limit:Int)->Bool {
            !string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
            string.utf8.count<=limit && !string.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains)
        }
        guard api==Self.version,qualified(id),!id.hasPrefix("world."),id.utf8.count<=96,
              (1...16).contains(names.count),names["en"] != nil,
              names.allSatisfy({text($0.key,limit:24) && text($0.value,limit:112)}),
              settings.count<=40,settings.allSatisfy({text($0.key,limit:40) && text($0.value,limit:128)})
        else{throw Violation("invalidPreset")}
        if let modelKey {
            guard editor == .building,!modelKey.contains("."),qualified(id+"."+modelKey) else{throw Violation("presetModel")}
        }
        if let strips {
            guard editor == .road,(1...24).contains(strips.count) else{throw Violation("presetSection")}
            for lane in strips {
                guard text(lane.kind,limit:40),lane.direction == -1 || lane.direction==1,
                      (50...900).contains(lane.widthCM ?? 100),(0...0xffffff).contains(lane.paint ?? 0),
                      (0...160).contains(lane.speed ?? 0) else{throw Violation("presetSection")}
                if let access=lane.allow {
                    guard access.count<=16,Set(access).count==access.count,
                          access.allSatisfy({text($0,limit:40)}) else{throw Violation("presetSection")}
                }
            }
        }
    }
    public static func load(_ data:Data)throws->Self {
        guard (1...AssetPack.Kind.preset.byteLimit).contains(data.count) else{throw Violation("capacity")}
        let input:Self
        do{input=try JSONDecoder().decode(Self.self,from:data)}
        catch{throw Violation("invalidPreset")}
        try input.validate()
        return input
    }
    public func encoded()throws->Data {
        try validate()
        let writer=JSONEncoder()
        writer.outputFormatting=[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return try writer.encode(self)
    }
}

/// Versioned, machine-readable choices shared by bundled expansions, community
/// tools and the native importer. An unknown option must never degrade to a
/// different legal road, policy or building.
public struct PresetCatalog:Codable,Sendable {
    public struct Field:Codable,Sendable,Equatable {
        public let choices:[String]?
        public let minimum,maximum:Int?
        public init(choices:[String]) {self.choices=choices;minimum=nil;maximum=nil}
        public init(_ range:ClosedRange<Int>){choices=nil;minimum=range.lowerBound;maximum=range.upperBound}
        public static let flag=Self(choices:["false","true"])
        public func accepts(_ choice:String)->Bool{
            if let choices {return choices.contains(choice)}
            if let minimum,let maximum,let n=Int(choice) {return minimum<=n && n<=maximum}
            return false
        }
    }
    public let api:Int
    public let editors:[String:[String:Field]]
    public let stripMinimumCM:[String:Int]
    public let roadUsers:[String]
    public init(editors:[EditorPreset.Surface:[String:Field]],stripMinimumCM:[String:Int],roadUsers:[String]){
        api=EditorPreset.version
        self.editors=Dictionary(uniqueKeysWithValues:editors.map{($0.key.rawValue,$0.value)})
        self.stripMinimumCM=stripMinimumCM
        self.roadUsers=roadUsers
    }
    public func validate(_ preset:EditorPreset)throws {
        try preset.validate()
        guard api==preset.api,let available=editors[preset.editor.rawValue],
              preset.settings.allSatisfy({available[$0.key]?.accepts($0.value)==true}) else{throw Violation("presetOption")}
        for strip in preset.strips ?? [] {
            guard let minimum=stripMinimumCM[strip.kind],(strip.widthCM ?? minimum)>=minimum,
                  strip.allow?.allSatisfy(roadUsers.contains) != false else{throw Violation("presetSection")}
        }
    }
}

