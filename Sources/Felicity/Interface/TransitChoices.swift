import SwiftUI
import simd

extension TransitKind {
    var choiceSymbol:String {
        switch self {
        case .bus,.coach,.trolley:"bus.fill"
        case .brt:"bus.doubledecker.fill"
        case .subway,.train,.monorail:"lightrail.fill"
        case .freightRail:"shippingbox.fill"
        case .gondola:"cablecar.fill"
        case .ferry:"ferry.fill"
        case .helicopter,.blimp: "wind"
        case .taxi:"car.fill"
        case .bike:"bicycle"
        case .walking:"figure.walk"
        case .airline:"airplane"
        }
    }
    var choiceGroup:String {
        if rail {return "transitRails"}
        if aerial || self == .ferry {return "transitSeaAir"}
        if self == .bike || self == .walking {return "transitPeople"}
        return "transitStreets"
    }
    var choiceHue:Color {
        switch choiceGroup {
        case "transitStreets":StudioPalette.amber
        case "transitRails":StudioPalette.aqua
        case "transitPeople":StudioPalette.meadow
        default:StudioPalette.sky
        }
    }
}
extension Studio {
    func serviceCard(_ mode:TransitKind)->GameOption{
        let name=mode == .subway ? text("railConsole"):text("lineType"+mode.rawValue)
        let model=mode.choices.first?.rollingStock
        let art=model.map{StudioLight.portraitKey($0,$0 == .rescueRotor ? $0.portraitPaint:.civicTransit)}
        let speeds=mode.choices.map(\.ratedSpeed).max() ?? 0
        let badge=mode == .subway ? "120 – 350 km/h":speeds>0 ? "\(speeds) km/h":""
        return GameOption(name,mode.choiceSymbol,text("purpose"+mode.rawValue),art:art,
                          group:text(mode.choiceGroup),hue:mode.choiceHue,badge:badge,search:mode.rawValue)
    }
    func lineCard(_ id:Int)->GameOption {
        guard let l=city.town.lines.first(where:{$0.id==id}) else{return GameOption("#\(id)","exclamationmark.triangle")}
        let name=l.name ?? text("lineType"+l.mode.rawValue)
        let art=l.body.rollingStock.map{StudioLight.portraitKey($0,.civicTransit)}
        return GameOption("#\(id)   "+name,l.mode.choiceSymbol,
                          text("vehicle_"+l.body.rawValue)+"  × \(l.vehicles)",art:art,
                          group:text("lineType"+l.mode.rawValue),hue:swatch(l.paint),badge:"\(l.stops.count) "+text("lookupStops"))
    }
    func callCard(_ task:CallKind)->GameOption {
        let kind=task.duty
        let model=city.town.models(kind).first
        let art=model.map{StudioLight.portraitKey($0,kind.paint)}
        let category:String
        switch task {
        case .beatCar,.detaineeVan,.reentry,.patrolFlight:category="callSafety"
        case .postalPickup,.mailRoute,.cashTransit,.plazaVan:category="callFreight"
        case .refuse,.binTransfer,.gritter,.pavingCrew:category="callPublic"
        default:category="callEmergency"
        }
        let name=model.map{text($0.label)} ?? text(kind.rawValue)
        return GameOption(text(task.rawValue),kind.symbol,name,art:art,group:text(category),hue:kind.color)
    }
}

extension TransitPanel {
    var modeField:ChoiceField<TransitKind>{
        ChoiceField(s,t("lines"),hint:t("transitBrowse"),selection:Binding(get:{s.lineType.passengerRail ? .subway:s.lineType},set:{mode in
            if mode == .subway {s.chooseRail(.railMetro)}else{s.lineType=mode}
        }),choices:TransitKind.allCases.filter{$0 != .train},card:s.serviceCard)
    }
    var depotField:some View {
        ChoiceField(s,t("trainYard"),selection:$s.transit.depot,
                    choices:[Int?.none]+self.town.rapid.yards.keys.sorted().map{Optional($0)}){id in
            guard let id,let depot=town.rapid.yards[id] else{return GameOption(t("metroNewDepot"),"plus")}
            let name=town.rapid.stations[depot.platform]?.title ?? t("trainYard")
            return GameOption(name+" #\(id)","tram.fill","\(depot.tracks) "+t("yardTracks"),badge:"× \(depot.spaces)")
        }.onChange(of:choice.depot){_,_ in s.transitDesign()}
    }
    func platformCard(_ kind:PlatformType)->GameOption {
        let icon:String
        switch kind {
        case .tripleDeck:icon="square.3.layers.3d"
        case .glassHall:icon="building.columns.fill"
        case .interchange:icon="arrow.triangle.swap"
        case .island:icon="rectangle.center.inset.filled"
        default:icon="rectangle.split.3x1"
        }
        let desc=kind == .tripleDeck ? t("hubDesign"):"\(Int(kind.width)) m  ·  \(kind.doors) "+t("choiceDoors")
        return GameOption(t(kind.rawValue),icon,desc,hue:kind.modern ? StudioPalette.sky:accent,badge:kind == .tripleDeck ? "3 × 2":"")
    }
    @ViewBuilder var buildSteps:some View {
        let track=s.trackEditing && choice.edit
        let points=track ? choice.anchors.count:s.stops.count
        let step=points>=2 ? 2:points==0 ? 0:1
        let keys=track ? ["startPlatform","endPlatform","buildRailRoute"]:["firstStop","nextStop","newLine"]
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:5){
                ForEach(keys.indices,id:\.self){i in
                    if i>0 {Capsule().fill(i<=step ? accent:.white.opacity(0.18)).frame(width:11,height:1.5)}
                    HStack(spacing:4){
                        if i<step {Image(systemName:"checkmark.circle.fill").foregroundStyle(accent)}
                        else{Text("\(i+1)").instrument(10,weight:.bold)
                            .frame(width:17,height:17).background(i==step ? accent:.white.opacity(0.15),in:Circle())
                            .foregroundStyle(i==step ? ink:.white)}
                        Text(t(keys[i])).font(.system(size:11.5,weight:.semibold))
                            .foregroundStyle(i==step ? .white:dim).lineLimit(2).minimumScaleFactor(0.8)
                    }.frame(maxWidth:.infinity)
                }
            }
            Text(t(track ? (s.lineType == .train ? "rapidHint":"trackHint"):s.lineType.rail ? "railHint":s.lineType == .ferry ? "ferryHint":"lineHint"))
                .font(.system(size:11.6,weight:.medium)).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }.padding(10).recess(11)
    }
}
