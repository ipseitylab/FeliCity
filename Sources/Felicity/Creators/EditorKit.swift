import Foundation
import FelicityContracts

/// A verified selection, never an action to execute on install. All fields
/// below feed the same planners (and budgets) as the built-in controls.
struct EditorKit:Sendable {
    let preset:EditorPreset
    let model:CommunityModel?
    let section:Section?
    typealias Field=PresetCatalog.Field

    static func values<T:RawRepresentable & CaseIterable>(_ type:T.Type)->Field where T.RawValue==String {
        Field(choices:type.allCases.map(\.rawValue))
    }
    static let catalog:PresetCatalog = {
        var district:[String:Field]=[
            "use":Field(choices:Use.allCases.filter{$0.category != 3}.map(\.rawValue)),
            "method":values(ZoneTool.self),"edition":values(BuildingEdition.self),
            "pattern":values(ResidentialPattern.self),"focus":Field(choices:SupplyFocus.districtChoices.map(\.rawValue)),
            "stage":values(Product.self),"purchasing":values(PurchaseTerms.self),"line":values(ProductionLine.self)
        ]
        for unit in TreatmentUnit.allCases {district[unit.rawValue] = .flag}
        let profiles:[EditorPreset.Surface:[String:Field]]=[
            .road:["class":values(RoadClass.self),"profile":values(Profile.self),"elevation":Field(-36...60),
                   "right":values(RightLaneMode.self),"lighting":.flag,"trees":.flag,"barrier":.flag,
                   "mode":Field(choices:[DrawMode.straight,.arc,.spline,.grid,.engineered,.replace].map(\.rawValue))],
            .interchange:["design":values(CrossDesign.self),"radius":Field(120...900),"rise":Field(7...24)],
            .transit:["mode":values(TransitKind.self),"vehicle":values(TransitBody.self),
                      "dedicated":.flag,"extent":values(RegionalEnd.self),"level":values(RailLevel.self),
                      "paint":Field(0...0xffffff)],
            .building:["use":values(Use.self),"edition":values(BuildingEdition.self),"level":Field(1...5),
                       "homes":Field(0...2000),"jobs":Field(0...3000),"lock":.flag,"protect":.flag,
                       "finish":values(CommunityFinish.self)],
            .district:district,
            .campus:["type":values(CampusKind.self),"shape":values(EstateShape.self),"diameter":Field(100...1400)],
            .airport:["scale":values(AirportScale.self),"bearing":Field(-180...360)],
            .harbor:["module":values(WharfKind.self),"bearing":Field(-180...360)],
            .ordinance:["allowOutside":.flag,"stationSecurity":.flag,"green":.flag,"freeTransit":.flag,
                        "flagFall":Field(0...2400),"perKm":Field(0...1500)],
            .camera:["mode":Field(choices:["orbit","walk","free"]),"pitch":Field(-85...89),"yaw":Field(-360...360),
                     "range":Field(8...24000),"fov":Field(24...90)],
            .information:["layer":Field(choices:ServiceLayer.allCases.map{String(describing:$0)})],
            .terrain:["brush":values(Brush.self),"radius":Field(5...160),"strength":Field(1...20)]
        ]
        let sizes=Dictionary(uniqueKeysWithValues:StripKind.allCases.map{($0.rawValue,Int(($0.minWidth*100).rounded()))})
        return PresetCatalog(editors:profiles,stripMinimumCM:sizes,roadUsers:RoadUser.allCases.map(\.rawValue))
    }()

    init(_ data:EditorPreset,model:CommunityModel?=nil)throws {
        try Self.catalog.validate(data)
        guard (data.modelKey != nil)==(model != nil) else{throw Violation("presetModel")}
        if let model,!CommunityShell.accepts(model.extent) {throw Violation("presetModel")}
        let settings=data.settings
        preset=data;self.model=model
        section=data.editor == .road ? try Self.road(data):nil
        switch data.editor {
        case .district:
            let use:Use=data.get("use",.apartment)
            if settings["pattern"] != nil && use.category != 0 {throw Violation("presetOption")}
            let plan=production
            if !plan.empty && plan.applicable(to:use,branch:nil) != plan {throw Violation("presetOption")}
            if let item=plan.stage, use != .works || plan.family?.industrialStages.contains(item) != true {throw Violation("presetOption")}
        case .building:
            let use:Use=data.get("use",.apartment)
            if use.category==3 && (model != nil || !Set(settings.keys).isSubset(of:["use","edition"])) {
                throw Violation("presetOption")
            }
            if model==nil && settings["finish"] != nil {throw Violation("presetModel")}
        case .transit:
            let mode:TransitKind=data.get("mode",.bus)
            let body=data.get("vehicle",mode.choices[0])
            guard mode.choices.contains(body),mode != .train || body.railFamily != .railMetro,
                  (mode == .train || settings["extent"]==nil && settings["dedicated"]==nil),
                  mode.passengerRail || settings["level"]==nil else{throw Violation("presetOption")}
            if mode == .train && data.toggle("dedicated")==false &&
                (settings["extent"] != nil || settings["level"] != nil || body.railFamily == .railHigh) {
                throw Violation("presetOption")
            }
        case .camera:
            let mode:CameraMode=data.get("mode",.orbit)
            if mode == .orbit ? (data.number("pitch") ?? 45)<2:settings["range"] != nil {throw Violation("presetOption")}
        case .ordinance:if settings.isEmpty {throw Violation("presetOption")}
        default:break
        }
    }

    var production:ProductionDistrict {
        let d=preset
        let units=Set(TreatmentUnit.allCases.filter{d.toggle($0.rawValue)==true})
        var works:WorksProcess?
        if d.settings["line"] != nil || !units.isEmpty {
            works=WorksProcess(line:d.get("line",.traditionalLine),units:units)
        }
        return ProductionDistrict(family:d.choice("focus"),stage:d.choice("stage"),terms:d.choice("purchasing"),equipment:works)
    }

    private static func road(_ p:EditorPreset)throws->Section {
        var road=Section.preset(p.get("class",.avenue))
        road.rightLane=p.choice("right")
        road.profile=p.get("profile",.automatic);road.elevation=Float(p.number("elevation") ?? 0)
        if let on=p.toggle("lighting") {road.lamps=on}
        if let on=p.toggle("trees") {road.trees=on}
        if let on=p.toggle("barrier") {road.barrier=on}
        guard let inputs=p.strips else{return road}
        road.walk=false;road.median=false;road.way = .both
        road.parts=try inputs.map{strip in
            guard let kind=StripKind(rawValue:strip.kind),
                  kind.active || (strip.speed==nil && strip.allow==nil),
                  !kind.active || (road.kind == .rail)==(kind == .railTrack)
            else{throw Violation("presetSection")}
            return Strip(kind,direction:strip.direction,width:strip.widthCM.map{Float($0)/100},paint:strip.paint)
        }
        road.lanes=road.count
        var lane=0
        for strip in inputs where StripKind(rawValue:strip.kind)?.active==true {
            var rule=LaneControl(limit:strip.speed ?? 0)
            if let list=strip.allow {
                let users=list.compactMap(RoadUser.init(rawValue:))
                let permissions=VehicleSet(rawValue:users.reduce(UInt16(0)){$0 | $1.bit})
                guard permissions.isSubset(of:road.domain(lane)) else{throw Violation("presetSection")}
                rule.permissions=permissions
            }
            road.configure(lane,rule)
            lane+=1
        }
        guard road.valid else{throw Violation("presetSection")}
        return road
    }
}

extension EditorPreset {
    func number(_ key:String)->Int? {settings[key].flatMap(Int.init)}
    func toggle(_ key:String)->Bool? {settings[key].flatMap(Bool.init)}
    func choice<T:RawRepresentable>(_ key:String)->T? where T.RawValue==String {
        settings[key].flatMap(T.init(rawValue:))
    }
    func get<T:RawRepresentable>(_ key:String,_ base:T)->T where T.RawValue==String {
        choice(key) ?? base
    }
}

