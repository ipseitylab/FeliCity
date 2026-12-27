import SwiftUI

struct SectionHeading:View {
    @ObservedObject var s:Studio
    let part:AccessSection
    var body:some View {
        HStack(spacing:6){
            Label(s.text("nodeSection"),systemImage:"point.topleft.down.to.point.bottomright.curvepath").foregroundStyle(StudioPalette.amber)
            Spacer()
            Text("#\(part.road.id)").foregroundStyle(dim)
            Text(String(format:"%.1f m",part.limits.length)).monospacedDigit()
        }.instrument(12,weight:.semibold)
    }
}
struct ReachToggle:View {
    @ObservedObject var s:Studio
    let part:AccessSection
    var body:some View {
        Toggle(s.text(part.road.ring ? "applyRing":"betweenJunctions")+"  ⇧",isOn:$s.director.extendSection)
            .toggleStyle(.checkbox).controlSize(.small).help(s.text("shiftSection"))
    }
}

struct SpeedSign:View {
    let label:String
    let diameter:CGFloat
    let inherited:Bool
    var body:some View {
        Text(label).font(.system(size:diameter*(label.count>2 ? 0.34:0.43),weight:.black,design:.rounded))
            .monospacedDigit().foregroundStyle(.white)
            .frame(width:diameter,height:diameter)
            .background(swatch(inherited ? 0x146758:0xb13429),in:Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.95),lineWidth:1.6))
            .shadow(color:.black.opacity(0.4),radius:1.5,y:1)
    }
}

/// The map and inspector edit the same value. Units are only a presentation
/// choice; switching them never rewrites the stored integer in km/h.
struct SpeedControl:View {
    @ObservedObject var s:Studio
    let part:AccessSection
    let lane:Int
    var diameter:CGFloat=44
    var unit:SpeedUnit {s.director.speedUnit}
    var value:Int {s.director.editTemplate ? part.classSpeed:part.speed(lane)}
    var maximum:Int {
        if !s.director.editTemplate && s.director.speedScope == .speedLane && part.section.role(lane) == .nonMotor {return 25}
        return part.section.kind == .rail ? 350:300
    }
    var name:String {s.director.editTemplate ? s.text(part.section.kind.rawValue):s.text("laneLimit")+" \(lane+1)"}
    var inherited:Bool {
        if s.director.editTemplate {return true}
        return !part.rules.contains{$0.speed>0 && $0.sign==part.direction(lane) && ($0.lane==lane || $0.lane==nil)}
    }
    var values:[Int] {
        let choices=unit == .metric ? [5,10,20,25,30,40,50,60,70,80,90,100,110,120,130,140,160,180,200,250,300,350]
                                    : [5,10,15,20,25,30,35,40,45,50,55,60,65,70,75,80,90,100,110,120,150,180,200,215]
        return choices.map(unit.kmh).filter{$0<=maximum}
    }
    func step(_ delta:Int)->some View {
        Button{s.setSpeed(lane,unit.step(value,delta,maximum:maximum))}label:{
            Image(systemName:delta>0 ? "plus":"minus")
                .font(.system(size:diameter*0.42,weight:.bold))
                .frame(width:diameter,height:diameter).contentShape(Circle())
        }.buttonStyle(.plain).disabled(delta>0 ? value>=maximum:value<=5)
            .accessibilityLabel(name+" \(delta*5) "+unit.symbol)
    }
    var sign:some View {
        let label=unit.label(value)
        return Menu {
            Button(s.text("resetLimit")){s.setSpeed(lane,0)}
            if maximum>25 {Button(s.text("noLimit")){s.setSpeed(lane,PostedLimit.unlimited)}}
            Divider()
            ForEach(values,id:\.self){speed in
                Button(unit.label(speed)+" "+unit.symbol){s.setSpeed(lane,speed)}
            }
        }label:{
            Text(label)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(width:diameter,height:diameter)
            // AppKit renders the menu title as text. Keep the colored face
            // outside that title and pass the click through to the menu.
            .overlay{SpeedSign(label:label,diameter:diameter,inherited:inherited).allowsHitTesting(false)}
            .help(name+" · "+label+" "+unit.symbol).accessibilityLabel(name).accessibilityValue(label+" "+unit.symbol)
    }
    var body:some View {
        HStack(spacing:5){
            step(-1);sign;step(1)
            Spacer(minLength:0)
            if maximum>25 {
                Button{s.setSpeed(lane,PostedLimit.unlimited)}label:{
                    Image(systemName:"infinity").frame(width:34,height:28)
                }.buttonStyle(TouchPoint(on:value==PostedLimit.unlimited)).help(s.text("noLimit"))
            }
            Button(s.text("resetLimit")){s.setSpeed(lane,0)}.controlSize(.small)
        }.disabled(s.busy)
    }
}
struct SpeedPanel:View {
    @ObservedObject var s:Studio
    var body:some View {
        SectionLayers(s:s)
        HStack(spacing:6) {
            Picker("",selection:$s.director.editTemplate){
                Text(s.text("speedOverride")).tag(false)
                Text(s.text("classLimit")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            Button{s.director.speedUnit=s.director.speedUnit == .metric ? .imperial:.metric}label:{
                Text(s.director.speedUnit.symbol).instrument(12).frame(width:54,height:26)
            }.buttonStyle(TouchPoint()).help(s.text("switchSpeedUnit"))
        }
        if let part=s.rightSection,let lane=s.director.source?.lane {
            SectionHeading(s:s,part:part)
            if s.director.editTemplate {
                let count=s.city.plan.roads.lazy.filter{$0.section.kind==part.section.kind}.count
                Label(s.text(part.section.kind.rawValue)+"  ·  "+s.text("classRoadCount")+" \(count)",systemImage:"globe")
                    .foregroundStyle(StudioPalette.aqua)
                Text(s.text("classLimitHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }else{
                LaneRibbon(s,part.section,lane,rule:part.policy){s.focusLane($0)}
                Picker("",selection:$s.director.speedScope){
                    ForEach(SpeedScope.allCases,id:\.self){item in Text(s.text(item.rawValue)).tag(item)}
                }.labelsHidden().pickerStyle(.segmented)
                ReachToggle(s:s,part:part)
            }
            SpeedControl(s:s,part:part,lane:lane)
            if !s.director.editTemplate {
                let unit=s.director.speedUnit
                HStack {
                    Text(s.text("classLimit")+" · "+s.text(part.section.kind.rawValue))
                    Spacer()
                    Text(unit.label(part.classSpeed)+" "+unit.symbol).monospacedDigit()
                }.instrument(11.5).foregroundStyle(StudioPalette.aqua)
                Text(s.text("speedClick")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
        }else{
            Label(s.text("speedPick"),systemImage:"cursorarrow.click")
                .font(.callout).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
}
struct ParkingRulesPanel:View {
    @ObservedObject var s:Studio
    var body:some View {
        SectionLayers(s:s)
        if let part=s.rightSection {
            SectionHeading(s:s,part:part)
            ReachToggle(s:s,part:part)
            ForEach([-1,1],id:\.self){side in
                let allowed=part.parking(side)
                let exists=part.kerb(side) != nil
                Button{s.toggleParking(side)}label:{
                    HStack {
                        Image(systemName:allowed ? "parkingsign.circle.fill":"nosign")
                            .foregroundStyle(allowed ? StudioPalette.aqua:StudioPalette.coral)
                        Text(s.text(side<0 ? "parkLeft":"parkRight"))
                        Spacer()
                        Text(s.text(allowed ? "parkPermitted":"parkBanned"))
                    }.instrument(12).padding(.horizontal,9).frame(minHeight:36).recess(9)
                }.buttonStyle(.plain).disabled(s.busy || (!exists && allowed))
            }
        }
        Text(s.text("parkingHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
    }
}
