import SwiftUI

extension RoadUser {
    var permissionIcon:String {
        switch self {
        case .privateCar:"car.fill"
        case .freightTruck:"truck.pickup.side.fill"
        case .publicBus:"bus.fill"
        case .brtBus:"bus.doubledecker.fill"
        case .taxiCab:"car.side.fill"
        case .rideHail:"car.top.radiowaves.rear.right.fill"
        case .rescue:"cross.case.fill"
        case .serviceVan:"box.truck.fill"
        case .motorcycle:"motorcycle.fill"
        case .cyclist:"bicycle"
        case .electricCycle:"bolt.fill"
        case .pedestrian:"figure.walk"
        case .train:"train.side.front.car"
        case .cargoRail:"shippingbox.fill"
        }
    }
    static var passageOrder:[Self] {[.privateCar,.taxiCab,.rideHail,.publicBus,.brtBus,.rescue,.serviceVan,.freightTruck,.motorcycle,.cyclist,.electricCycle,.train,.cargoRail]}
}
struct AccessDot:View {
    let user:RoadUser
    let yes:Bool
    let diameter:CGFloat
    @State private var hover=false
    var body:some View {
        let tint=yes ? swatch(0x146758):swatch(0xaa332c)
        let back=yes ? swatch(0xe0fcf3):swatch(0xffede7)
        ZStack {
            Circle().fill(tint)
            Circle().fill(back).padding(1.8)
            Image(systemName:user.permissionIcon).font(.system(size:diameter*0.45,weight:.semibold))
                .foregroundStyle(yes ? swatch(0x123f36):swatch(0x502722))
            if user == .taxiCab {
                Capsule().fill(yes ? tint:swatch(0x502722)).frame(width:diameter*0.19,height:diameter*0.072)
                    .offset(y:-diameter*0.197)
            }
            if !yes {
                Capsule().fill(swatch(0xd5422d)).frame(width:diameter*0.88,height:max(2,diameter*0.104))
                    .overlay(Capsule().stroke(back,lineWidth:0.7)).rotationEffect(.degrees(-45))
            }
        }.frame(width:diameter,height:diameter).contentShape(Circle())
            .overlay(Circle().stroke(hover ? .white:.white.opacity(0.45),lineWidth:hover ? 1.8:0.7))
            .shadow(color:Color.black.opacity(0.28),radius:1.3,y:1)
            .scaleEffect(hover ? 1.12:1).onHover{hover=$0}
    }
}
struct AccessPalette:View {
    let s:Studio
    let domain,allowed:VehicleSet
    let toggle:(RoadUser)->Void
    var body:some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:119),spacing:5)],spacing:5) {
            ForEach(RoadUser.passageOrder.filter{domain.allows($0)},id:\.self){user in
                let yes=allowed.allows(user)
                Button{toggle(user)}label:{
                    HStack(spacing:7){
                        AccessDot(user:user,yes:yes,diameter:23)
                        Text(s.text(user.rawValue)).instrument(11.5).lineLimit(2).minimumScaleFactor(0.83)
                        Spacer(minLength:0)
                    }.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:33)
                        .background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:9))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(s.text(yes ? "accessYes":"accessNo"))
            }
        }
    }
}
struct SectionLayers:View {
    @ObservedObject var s:Studio
    var body:some View {
        HStack(spacing:4){
            ForEach(PickLevel.allCases,id:\.self){level in
                Button {
                    if s.director.level != level {
                        s.director.level=level;s.clearSectionSelection()
                    }
                }label:{
                    Text(s.text(level.rawValue)).instrument(11).frame(maxWidth:.infinity,minHeight:27)
                }.buttonStyle(TouchPoint(on:s.director.level==level,hue:StudioPalette.sky,radius:7))
            }
        }
    }
}
struct PermissionPanel:View {
    @ObservedObject var s:Studio
    var body:some View {
        SectionLayers(s:s)
        if let part=s.rightSection,let i=s.director.source?.lane {
            let rights=part.permission(i)
            SectionHeading(s:s,part:part)
            ReachToggle(s:s,part:part)
            LaneRibbon(s,part.section,i,rule:part.policy){s.focusLane($0)}
            HStack {
                Toggle(s.text("applyDirection"),isOn:$s.director.scopeAll)
                    .toggleStyle(.checkbox).controlSize(.small)
                Spacer()
                Button(s.text("accessReset")){s.editSections(i,matching:s.director.scopeAll ? .direction:.lane){section,lane,_ in section.cleared(lane,directionAll:s.director.scopeAll)}}
                    .controlSize(.small)
            }
            if let rule=part.policy,!rule.allowCars || !rule.allowTrucks || !rule.blockedTurns.isEmpty {
                DisclosureGroup(s.text("wholeRoad")+" · #\(part.road.id)") {
                    HStack{
                        if !rule.allowCars {Text(s.text("cars"))}
                        if !rule.allowTrucks {Text(s.text("trucks"))}
                        ForEach(rule.blockedTurns.sorted(),id:\.self){id in Text("→ #\(id)")}
                        Spacer()
                        Button(s.text("restoreDefault")){
                            var next=rule
                            next.allowCars=true;next.allowTrucks=true;next.blockedTurns=[]
                            s.applyRule(next)
                        }.controlSize(.small)
                    }
                }.foregroundStyle(StudioPalette.amber)
            }
            if rights.closed {Text(s.text("accessClosed")).foregroundStyle(StudioPalette.amber)}
            AccessPalette(s:s,domain:part.section.domain(i),allowed:rights.allowed){user in
                s.toggleAccess(i,user)
            }.disabled(rights.closed || s.busy)
            if part.section.pedestrian {
                HStack(spacing:5){
                    ForEach([-1,1],id:\.self){sign in
                        if part.section.sidewalk(sign)>0.15 {
                            let enabled=part.walking(sign)
                            Button{s.editSections(i,matching:.any){section,_,orientation in section.pedestrian(sign*orientation,!enabled)}}label:{
                                HStack{
                                    AccessDot(user:.pedestrian,yes:enabled,diameter:23)
                                    Text(s.text(sign<0 ? "walkLeft":"walkRight")).instrument(11.5)
                                    Spacer(minLength:0)
                                }.padding(.horizontal,7).frame(minHeight:33).recess(9)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            HStack {
                Button(s.text("accessClear")){s.editSections(i,matching:.any){section,_,_ in section.cleared(nil)}}.controlSize(.small)
                Spacer()
                Button(s.text("laneSpeeds")){s.showSpeeds()}.controlSize(.small)
            }
            Text(s.text("accessClick")).instrument(11.5).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }else{
            Label(s.text("accessPick"),systemImage:"cursorarrow.click")
                .instrument(12).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }
}

