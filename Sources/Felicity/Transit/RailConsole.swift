import SwiftUI
import Foundation

enum PassengerRail:String,CaseIterable,Sendable {
    case railMetro,railConventional,railHigh
    var badge:VehicleModel {
        switch self {
        case .railMetro:.urbanEMU
        case .railConventional:.localEMU
        case .railHigh:.rapid350
        }
    }
    var stock:TransitBody {
        switch self {
        case .railMetro:.metroSix
        case .railConventional:.standard120
        case .railHigh:.fast300
        }
    }
    var services:[TransitBody] {
        switch self {
        case .railMetro:TransitKind.subway.choices
        case .railConventional:[.standard120,.commuter]
        case .railHigh:[.fast250,.fast300,.fast350]
        }
    }
}
extension TransitBody {
    var railFamily:PassengerRail? {
        switch self {
        case .metroSix,.metroExpress,.lightMetro:.railMetro
        case .fast250,.fast300,.fast350:.railHigh
        case .standard120,.commuter:.railConventional
        default:nil
        }
    }
    var ratedSpeed:Int {Int((speed*3.6).rounded())}
}
extension TransitKind {
    var passengerRail:Bool {self == .train || self == .subway}
}
extension Studio {
    var railFamily:PassengerRail {
        if lineType == .subway {return .railMetro}
        if let family=transit.draftBody?.railFamily,family != .railMetro {return family}
        return transit.dedicated && transit.expressSpeed>=250 ? .railHigh:.railConventional
    }
    func chooseRail(_ family:PassengerRail,stock:TransitBody?=nil,select line:Line?=nil) {
        let selected=stock ?? line?.body ?? family.stock
        let linked=family == .railMetro || family == .railHigh || selected == .commuter
        let desired=line.map{$0.route != nil} ?? linked
        let mode:TransitKind=family == .railMetro ? .subway:.train
        if lineType != mode {lineType=mode}
        else if family != railFamily || line != nil {resetLineDraft()}
        if line==nil {transit.extent=family == .railHigh ? .exitBoth:.localRail}
        transit.dedicated=desired
        transit.draftBody=selected
        transit.expressSpeed=family == .railMetro ? 300:selected.ratedSpeed
        transit.level=family == .railMetro ? .subsurface:.viaduct
        transit.edit=line==nil && desired
        transit.station=0
        if let line {transit.selected=line.id;transit.fleetTab=0}
        else{transit.selected=nil}
        if transit.anchors.count>1 {transitDesign()}
    }
    func classSpeed(_ value:TransitBody) {
        if value == .commuter && !transit.dedicated && stops.isEmpty {
            transit.dedicated=true;transit.edit=true;transit.extent = .exitEnd
        }
        transit.draftBody=value
        transit.expressSpeed=value.ratedSpeed
        if transit.anchors.count>1 {transitDesign()}
    }
}
struct RailConsole:View {
    @ObservedObject var s:Studio
    private var choice:TransitControl {s.transit}
    private func t(_ key:String)->String{s.text(key)}
    private var rail:[Line] {s.city.town.lines.filter{$0.mode.passengerRail}}
    private var category:PassengerRail {s.railFamily}
    private var draft:TransitBody {
        if let type=choice.draftBody,type.railFamily==category {return type}
        return category.stock
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:5) {
                ForEach(PassengerRail.allCases,id:\.self){family in
                    let selected=family==category
                    Button{s.chooseRail(family)}label:{
                        VStack(spacing:2) {
                            ZStack {
                                LightTable(tint:StudioPalette.sky,selected:selected)
                                ModelArt(family.badge,.civicTransit,small:true).equatable().scaleEffect(1.15)
                            }.frame(height:57).clipped().clipShape(RoundedRectangle(cornerRadius:7))
                            Text(t(family.rawValue)).instrument(12,weight:.semibold)
                                .foregroundStyle(selected ? StudioPalette.aqua:.white)
                        }.padding(4).recess(9,selected:selected,color:StudioPalette.aqua)
                    }.buttonStyle(.plain)
                }
            }
            if category != .railMetro {
                HStack(spacing:4) {
                    ForEach(category.services,id:\.self){stock in
                        Button{s.classSpeed(stock)}label:{
                            Text(stock == .commuter ? t("commuterSpeed"):"\(stock.ratedSpeed) km/h").instrument(11.5,weight:.semibold)
                                .frame(maxWidth:.infinity,minHeight:28)
                        }.buttonStyle(TouchPoint(on:stock==draft,hue:StudioPalette.aqua))
                    }
                }
                Picker(t("railRoadType"),selection:Binding(get:{choice.dedicated},set:{v in s.setRailEditor(v)})){
                    Text(t("railLegacy")).tag(false)
                    Text(t(category == .railHigh ? "dedicatedWay":"newTrunk")).tag(true)
                }.pickerStyle(.segmented)
            }
            if !rail.isEmpty {
                HStack {
                    Text(t("railOperating")).instrument(12).foregroundStyle(dim)
                    Spacer()
                    Text("\(rail.count)").instrument(12)
                }
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:6){
                        ForEach(rail,id:\.id){line in
                            Button {
                                s.chooseRail(line.mode == .subway ? .railMetro:line.body.railFamily == .railHigh ? .railHigh:.railConventional,select:line)
                            }label:{
                                HStack(spacing:5) {
                                    Circle().fill(swatch(line.paint)).frame(width:8,height:8)
                                    Text(line.name ?? "#\(line.id)")
                                    Text("\(line.body.ratedSpeed)").foregroundStyle(dim)
                                }.instrument(11.5).padding(.horizontal,8).frame(height:27)
                            }.buttonStyle(TouchPoint(on:line.id==choice.selected,hue:StudioPalette.aqua))
                        }
                    }
                }
            }
        }
    }
}
