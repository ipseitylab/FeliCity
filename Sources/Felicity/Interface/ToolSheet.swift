import SwiftUI

struct ManagementTabs:View {
    @ObservedObject var s:Studio
    static let pages=["municipal","lines","districts","response","networkHealth","demographics","cityTrade","dispatchOperations","cityBulletins","cityEvents"]
    static let symbols=["building.columns.fill","tram.fill","map.fill","exclamationmark.triangle.fill","bolt.fill",
                        "person.2.fill","chart.line.uptrend.xyaxis","cross.case.fill","bell.badge.fill","ticket.fill"]
    var body:some View{
        HStack(spacing:5) {
            ForEach(Self.pages.indices,id:\.self){i in
                let on=i==s.page
                Button{s.changeManagement(i)}label:{
                    Image(systemName:Self.symbols[i]).font(.system(size:14,weight:.semibold))
                        .frame(maxWidth:.infinity,minHeight:31)
                }.buttonStyle(TouchPoint(on:on,hue:s.activity.tint))
                    .help(s.text(Self.pages[i])).accessibilityLabel(s.text(Self.pages[i]))
            }
        }
    }
}
struct ToolSheet:View {
    @ObservedObject var s:Studio
    let width:CGFloat
    private var h:HUD{HUD(s:s)}
    private var title:String {
        switch s.tool {
        case .road:"standard"
        case .city:s.action == .paintDistrict ? "lawHelp":s.action == .zoneUpgrade ? "playzone":s.action.rawValue
        case .manage:s.page==5 && s.engineer.survey != nil ? (s.engineer.business ? "businessClimate":"residentExperience"):ManagementTabs.pages[clamp(s.page,0,ManagementTabs.pages.count-1)]
        case .traffic:s.fleetPage == .controlRoom ? "playSignals":"playMotors"
        case .workshop:"workshop"
        case .terrain:"terrain"
        case .camera:"camera"
        case .survey:"telemetry"
        }
    }
    private var header:some View {
        VStack(spacing:10){
            HStack(spacing:10){
                if s.onBikes {
                    Image(systemName:"bicycle").font(.system(size:23,weight:.semibold)).foregroundStyle(StudioPalette.aqua)
                        .frame(width:40,height:33)
                }else{DockModel(mode:s.activity).frame(width:40,height:33)}
                Text(s.text(title)).font(.system(size:16,weight:.bold,design:.rounded))
                    .lineLimit(2).minimumScaleFactor(0.85).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                if s.tool == .city && s.action != .site {
                    BadgeButton(symbol:"building.2.fill",title:s.text("deckBuilding"),extent:29){s.chooseCivic(.site)}
                }
                if s.tool == .road {
                    BadgeButton(symbol:"scope",title:s.text("inspect"),extent:29){s.chooseCivic(.inspect)}
                }
                BadgeButton(symbol:"xmark",title:s.text("deckClose"),extent:29){s.panel=false;s.builder=false}
            }
            if s.tool == .manage && s.page != 1 {ManagementTabs(s:s)}
            if s.tool == .traffic {DutyStrip(s:s)}
            if s.tool == .camera {CameraTabs(s:s)}
            if s.tool == .city && (s.action == .inspect || s.action == .demolish) {
                HStack(spacing:5){
                    h.chip("inspect",s.action == .inspect){s.chooseCivic(.inspect)}
                    h.chip("playzone",false){s.chooseCivic(.zoneUpgrade)}
                    h.chip("demolish",s.action == .demolish){s.chooseCivic(.demolish)}
                }
            }
        }.padding(.horizontal,15).padding(.top,11).padding(.bottom,10)
    }
    private var scrollID:String {
        switch s.tool {
        case .road:s.mode.rawValue
        case .camera:"camera.\(s.cameraPage)"
        case .traffic:s.fleetPage.rawValue+"."+(s.fleetPage == .vehiclePool ? s.duty.rawValue:String(s.director.page.rawValue))
        case .city where s.atPort:s.action.rawValue+"."+s.marine.page.rawValue
        case .city where s.onCampus:
            "campus.\(s.campus.selected ?? 0).\(s.campus.tool.rawValue).\(s.campus.universityPage.rawValue).\(s.campus.placing)"
        case .city:s.action.rawValue+"."+(s.action == .inspect ? String(s.siteID ?? 0):"")
        case .manage:"municipal.\(s.page)." + (s.page==1 ? s.lineType.rawValue:"")
        default:s.tool.rawValue
        }
    }
    var body:some View {
        VStack(spacing:0){
            header.fixedSize(horizontal:false,vertical:true)
            Divider().padding(.horizontal,15)
            PanelScroll(tint:s.activity.tint) {
                VStack(alignment:.leading,spacing:11){ToolContent(s:s)}
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.horizontal,15).padding(.top,12).padding(.bottom,20)
            }.id(scrollID)
        }.frame(width:width)
            .cockpit(19,color:s.activity.tint)
            .frame(maxHeight:870,alignment:.top)
    }
}

private struct CivicTools:View {
    @ObservedObject var s:Studio
    private var h:HUD{HUD(s:s)}
    @ViewBuilder var body:some View {
        switch s.action {
        case .inspect:
            if let i=s.siteIndex,let w=s.city.town.lots[i].wing,let group=s.city.town.estates.first(where:{$0.id==w.campus}) {
                let id=s.city.town.lots[i].id
                h.chip("manageCampus",true){
                    if group.kind.academic {
                        let page: UniversityPage = switch w.unit {
                        case .residenceHall: .uniHousing
                        case .varsityGround, .schoolGym: .uniSports
                        case .readingRoom, .studyMuseum, .labSchool: .uniResearch
                        case .facultyBlock, .artsStudio, .workshopHall: .uniDegrees
                        default: .uniOverview
                        }
                        s.manageUniversity(group, page: page)
                    } else { s.pickCampus(group) }
                    s.siteID=id
                }
            }
            h.lotDetails
        case .campusPlanner:CampusPanel(s:s)
        case .harborPlanner:HarborPanel(s:s)
        case .bikePlanner:BikePanel(s:s)
        case .paintDistrict:CouncilView(s:s)
        case .zoneUpgrade:PlanningPanel(s:s)
        case .demolish:
            h.clearancePanel
            Label(s.text("removeSiteHint"),systemImage:"trash.fill").foregroundStyle(StudioPalette.coral)
                .font(.system(size:12,weight:.medium)).fixedSize(horizontal:false,vertical:true).padding(12).recess(11)
        case .site:EmptyView()
        }
    }
}
private struct ManagementTools:View {
    @ObservedObject var s:Studio
    private var h:HUD{HUD(s:s)}
    @ViewBuilder var body:some View {
        h.regionPanel
    }
}
private struct JunctionTools:View {
    @ObservedObject var s:Studio
    private var h:HUD{HUD(s:s)}
    @ViewBuilder var body:some View {
        h.roadControls
    }
}
private struct ToolContent:View {
    @ObservedObject var s:Studio
    private var h:HUD{HUD(s:s)}
    @ViewBuilder var body:some View {
        switch s.tool{
        case .road:RoadTools(s:s)
        case .city:CivicTools(s:s)
        case .manage:ManagementTools(s:s)
        case .workshop:h.workshopPanel
        case .camera:h.cameras
        case .terrain:h.terrain
        case .traffic:
            switch s.fleetPage {
            case .controlRoom:JunctionTools(s:s)
            case .vehiclePool:GarageView(s:s)
            case .homeDelivery:DoorPanel(s:s)
            }
        case .survey:h.telemetry
        }
    }
}
