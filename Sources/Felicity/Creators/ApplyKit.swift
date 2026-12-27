import SwiftUI
import FelicityContracts

extension Studio {
    /// Selecting a kit opens a native draft. No simulated time passes, no
    /// ordinance is ratified and no infrastructure is purchased here.
    func useKit(_ kit:EditorKit)throws {
        let p=kit.preset
        var shell:CommunityShell?
        if let mesh=kit.model?.levels.first {
            let key=try embedModel(name:p.id,data:mesh)
            shell=CommunityShell(index:key,mesh:mesh,finish:p.get("finish",.stone))
        }
        leaveMenu()
        dismissInformation()
        showDistrict=false
        switch p.editor {
        case .road:
            guard let road=kit.section else{throw Violation("presetSection")}
            changeTool(.road);changeMode(p.get("mode",.straight))
            section=road;builder=road.custom;followProfile=false
            if usingProfile {gradeInput = .suggested(road)}
        case .interchange:
            changeTool(.road);changeMode(.adaptiveHub);nextHubPreset=p
        case .transit:
            changeManagement(1);transit=TransitControl()
            lineType=p.get("mode",.bus);resetLineDraft()
            let vehicle=p.get("vehicle",lineType.choices[0])
            if lineType.passengerRail,let family=vehicle.railFamily {
                chooseRail(family,stock:vehicle)
                if lineType == .train {
                    if let on=p.toggle("dedicated"){transit.dedicated=on}
                    else if p.settings["extent"] != nil || p.settings["level"] != nil {transit.dedicated=true}
                    transit.edit=transit.dedicated
                    transit.extent=p.get("extent",transit.extent)
                }
                transit.level=p.get("level",transit.level)
            }else{transit.draftBody=vehicle;transit.selected=nil}
            if let paint=p.number("paint") {transit.palette=paint}
        case .building:
            chooseCivic(.site);planning=PlanningSelection()
            let asset=BuildingAsset(p.get("use",.apartment),p.get("edition",.district))
            chooseAsset(asset)
            var placement=ManualPlacement(asset)
            placement.level=p.number("level") ?? 1
            placement.lock=p.toggle("lock") ?? false;placement.protect=p.toggle("protect") ?? false
            if let homes=p.number("homes"){placement.homes=homes;placement.overrideResidents=true}
            if let jobs=p.number("jobs"){placement.workplaces=jobs;placement.overrideJobs=true}
            placement.shell=shell
            detailing.permit=placement
        case .district:
            chooseCivic(.zoneUpgrade);planning=PlanningSelection()
            changeBase(p.get("use",.apartment))
            planning.method=p.get("method",.streetBlock)
            planning.pattern=p.get("pattern",.openStreet)
            planning.scale=p.choice("edition")
            planning.production=kit.production
            planning.programTab = !kit.production.empty
        case .campus,.airport:
            chooseCivic(.campusPlanner);campus=CampusControl();siteID=nil
            if p.editor == .airport {
                campus.kind = .airPortCity;campus.masterPlan=true
                campus.airportScale=p.get("scale",.twinField)
                campus.bearing=p.number("bearing") ?? 0
            }else{
                campus.kind=p.get("type",.medicalPark)
                campus.shape=p.get("shape",.campusRectangle)
                campus.diameter=Float(p.number("diameter") ?? 330)
            }
        case .harbor:
            openHarbor();marine.module=p.get("module",.boxBerth)
            marine.bearing=p.number("bearing") ?? 0
            harborMode(.portYard,placing:portDistrict != nil)
        case .information:
            changeTool(.city);action = .inspect;panel=false
            let key=p.settings["layer"] ?? "parcelPrice"
            if let lens=ServiceLayer.allCases.first(where:{String(describing:$0)==key}) {pickInformation(lens)}
        case .terrain:
            changeTool(.terrain);brush=p.get("brush",.soften)
            radius=Float(p.number("radius") ?? 30);strength=Float(p.number("strength") ?? 2)
        case .camera:
            changeTool(.camera)
            let mode:CameraMode=p.get("mode",.orbit)
            if cameraMode != mode {camera(mode)}
            var cam=viewRig.camera
            if let value=p.number("yaw") {cam.yaw=Float(value)*Float.pi/180}
            if let value=p.number("pitch") {cam.pitch=Float(value)*Float.pi/180}
            if let value=p.number("range") {cam.range=Float(value)}
            if let value=p.number("fov") {cam.fov=Float(value);fov=cam.fov}
            viewRig.camera=cam;projection.move()
        case .ordinance:
            chooseCivic(.paintDistrict);cityWide=true;lawTab=p.settings["allowOutside"] != nil ? 5:6
            proposedRules=p
        }
        version &+= 1;refreshNeeded=true
    }
}

struct RuleReview {
    struct Row:Identifiable {
        let id:String
        let from,to:String
        var changed:Bool {from != to}
    }
    var rows=[Row]()
    var changes=[OrdinanceEdit]()
    init(_ preset:EditorPreset,_ old:CouncilPolicy) {
        var fare=old.fare
        func flag(_ key:String,_ prior:Bool,_ apply:(Bool)->Void) {
            if let value=preset.toggle(key) {
                rows.append(Row(id:key,from:String(prior),to:String(value)))
                if value != prior {apply(value)}
            }
        }
        flag("allowOutside",fare.network.allowOutside){fare.network.allowOutside=$0}
        flag("stationSecurity",old.checkBags){changes.append(.security(old.checkBags,$0))}
        flag("green",old.green){changes.append(.service(nil,.green,old.green,$0))}
        flag("freeTransit",old.freeTransit){changes.append(.service(nil,.freeTransit,old.freeTransit,$0))}
        if let value=preset.number("flagFall") {
            rows.append(Row(id:"flagFall",from:String(fare.flagFall),to:String(value)))
            fare.flagFall=value
        }
        if let value=preset.number("perKm") {
            rows.append(Row(id:"perKm",from:String(fare.perKm),to:String(value)))
            fare.perKm=value
        }
        if old.fare != fare {changes.append(.hire(old.fare,fare))}
    }
}

struct ProposedRules:View {
    @ObservedObject var s:Studio
    let proposal:EditorPreset
    private func label(_ value:String)->String {
        if let on=Bool(value) {return s.text(on ? "kitOn":"kitOff")}
        return String(format:"%.2f",(Double(value) ?? 0)/100)
    }
    var body:some View {
        let h=HUD(s:s)
        let outcome=RuleReview(proposal,s.city.town.cityPolicy)
        VStack(alignment:.leading,spacing:9) {
            Label(proposal.title(locale:s.activeLocale.identifier),systemImage:"doc.text.magnifyingglass")
                .instrument(14,weight:.semibold).lineLimit(2)
            h.caption("kitReview")
            ForEach(outcome.rows){entry in
                h.row("kit"+entry.id,label(entry.from)+"  →  "+label(entry.to),entry.changed ? StudioPalette.aqua:.secondary)
            }
            HStack {
                h.chip("cancel",false){s.proposedRules=nil}
                h.chip("kitAdopt",true){
                    guard !s.busy else{return}
                    s.adopt(.bundle(outcome.changes))
                    s.proposedRules=nil
                }.disabled(s.busy || outcome.changes.isEmpty)
            }
        }.padding(12).recess(14,selected:true)
    }
}

