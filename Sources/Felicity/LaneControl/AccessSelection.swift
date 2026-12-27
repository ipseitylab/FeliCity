import simd
import Foundation

struct AccessSection:Sendable {
    let road:Road
    let limits:RoadRange
    let span:ControlSpan
    let axis:Chainage
    let at:Float
    let rules:[SectionOrder]
    let policy:Control?
    let template:Int?
    var section:Section {road.section}
    init(_ road:Road,network:Network,point:V2?,toward:Int?=nil,policy:Control?=nil) {
        let line=Chainage(network.design.alignment(road))
        var m=point.map({line.closest($0)}) ?? line.length*0.5
        if let toward {m+=0.25*Float(toward)}
        m=clamp(m,0,line.length)
        let cuts=network.editStations(road,line)
        let end=cuts.firstIndex(where:{$0>m+0.01}) ?? cuts.count-1
        let part=RoadRange(road.id,cuts[max(0,end-1)],cuts[end])
        self.init(road,range:part,axis:line,at:m,policy:policy,template:network.speedDefaults?[road.section.kind])
    }
    init(_ road:Road,range part:RoadRange,axis line:Chainage,at m:Float,policy:Control?,template:Int?) {
        self.road=road;limits=part;axis=line;at=m;span=ControlSpan(part,length:line.length)
        self.policy=policy;self.template=template
        rules=(road.orders ?? []).filter{$0.inside(part.from,part.to,line.length,ring:road.ring)}
    }
    func direction(_ i:Int)->Int {
        let flow=section.flow(i,rule:policy)
        return flow==0 ? section.sign(i):flow
    }
    func permission(_ i:Int)->LaneRights {section.rights(i,direction:direction(i),orders:rules)}
    func walking(_ sign:Int)->Bool {section.sidewalk(sign)>0.15 && !rules.contains{$0.sign==sign && $0.walk==false}}
    func order(_ i:Int?,sign:Int)->SectionOrder {
        var value=rules.last(where:{$0.lane==i && $0.sign==sign}) ?? SectionOrder(station:span.center,sign:sign,lane:i)
        value.station=span.center;value.span=span
        return value
    }
    func permit(_ lane:Int,_ user:RoadUser,_ enabled:Bool,directionAll:Bool=false)->Road {
        guard (0..<section.count).contains(lane) else{return road}
        var edited=road
        let sign=direction(lane)
        for i in 0..<section.count where (directionAll && direction(i)==sign || lane==i) && section.domain(i).allows(user) {
            var rule=order(i,sign:sign)
            let normal=section.rights(i,direction:sign).allowed
            var chosen=rule.permissions ?? normal
            chosen.permit(user,enabled)
            rule.permissions=chosen==normal ? nil:chosen
            rule.access.permit(user,true)
            edited.setOrder(rule)
        }
        return edited
    }
    func pedestrian(_ sign:Int,_ enabled:Bool)->Road {
        var edited=road
        var rule=order(nil,sign:sign)
        rule.walk=enabled ? nil:false
        edited.setOrder(rule)
        return edited
    }
    func cleared(_ lane:Int?,directionAll:Bool=false)->Road {
        var reset=road
        for source in rules {
            if let lane {
                guard let i=source.lane,i==lane || (directionAll && source.sign==direction(lane)) else{continue}
            }
            var next=source
            next.walk=nil;next.permissions=nil;next.access = .all
            next.span=span;next.station=span.center
            reset.setOrder(next)
        }
        return reset
    }
}
extension Studio {
    var choosingRights:Bool {
        tool == .traffic && fleetPage == .controlRoom && director.page == .vehicleRights && panel
    }
    var choosingSpeeds:Bool {
        tool == .traffic && fleetPage == .controlRoom && director.page == .laneSpeeds && panel
    }
    var choosingParking:Bool {
        tool == .traffic && fleetPage == .controlRoom && director.page == .parkingRules && panel
    }
    var pickingSection:Bool {
        guard panel else{return false}
        if tool == .manage {return page==0}
        return tool == .traffic && fleetPage == .controlRoom &&
            director.page.sectionTool &&
            director.stack==nil && director.turnSlot==nil
    }
    var rightSection:AccessSection? {
        guard let source=director.source,let road=selectedRoad,road.id==source.road,
              (0..<road.section.count).contains(source.lane) else{return nil}
        return AccessSection(road,network:built.net,point:director.center?.plane ?? director.cursor,
             toward:director.center==nil ? nil:source.along,policy:city.town.rules[road.id])
    }
    func showRights() {showSection(.vehicleRights)}
    func showSpeeds() {showSection(.laneSpeeds)}
    /// Enter from the municipal inspector, a junction or the node tool
    /// without performing a second hit test against overlapping decks.
    func showSection(_ page:TrafficPage) {
        if tool == .workshop,let road=selectedRoad {
            director.center=nil
            director.cursor=focusPoint
            director.level=roadLevel
            focusLane(clamp(nodeLane,0,max(0,road.section.count-1)))
            if let source=director.source {
                let approach=AccessSection(road,network:built.net,point:focusPoint,toward:source.along)
                director.cursor=approach.axis.point(approach.at).plane
            }
        }
        if tool != .traffic {changeTool(.traffic)}
        if director.stack != nil {dismissRamp()}
        if director.turnSlot != nil {endOpening()}
        if director.center != nil,let part=rightSection {
            director.cursor=part.axis.point((part.limits.from+part.limits.to)/2).plane
        }
        director.center=nil;director.page=page
        director.scopeAll=false;director.speedScope = .speedLane;director.editTemplate=false;director.extendSection=false
    }
    func clearSectionSelection() {
        roadID=nil;director.source=nil;director.center=nil
        director.cursor=nil;director.scopeAll=false;draft=Draft()
    }
    func accessHit(_ point:V2,screen:V2?)->RoadMark? {
        let view=screen==nil || dimensions.x<=1 ? nil:Projection(camera:city.rig.camera,size:dimensions)
        return built.net.editMark(point,plan:city.plan,land:city.land,level:director.level,magnet:0,view:view,cursor:screen)
    }
    func chooseAccess(_ p:V2,screen:V2?=nil) {
        guard let hit=accessHit(p,screen:screen),let road=city.plan.roads.first(where:{$0.id==hit.road}) else{
            clearSectionSelection();toast("pickRoad");return
        }
        let style=road.section
        let normal=Chainage(built.net.design.alignment(road)).normal(hit.station)
        let view=Projection(camera:city.rig.camera,size:dimensions)
        func score(_ i:Int)->Float {
            let x=style.offset(i)
            if let screen,dimensions.x>1,let q=view.point(hit.point+xyz(normal*x,0)) {return distance_squared(q,screen)}
            return abs(dot(p-hit.point.plane,normal)-x)
        }
        let lane=(0..<style.count).min{score($0)<score($1)} ?? 0
        roadID=hit.road;director.cursor=hit.point.plane;director.center=nil
        focusLane(lane)
    }
    func focusLane(_ i:Int) {
        guard let road=selectedRoad,(0..<road.section.count).contains(i) else{return}
        let d=road.section.flow(i,rule:city.town.rules[road.id])
        director.source=LaneEnd(road:road.id,lane:i,along:d==0 ? -road.section.sign(i):-d)
    }
    func changeAccess(_ road:Road) {
        guard !busy,let k=city.plan.roads.firstIndex(where:{$0.id==road.id}) else{return}
        var plan=city.plan
        plan.roads[k]=road
        commitTraffic(plan,roads:[road.id])
    }
    func toggleAccess(_ lane:Int,_ user:RoadUser) {
        guard let part=rightSection,(0..<part.section.count).contains(lane) else{return}
        let before=part.permission(lane)
        if before.closed {toast("accessClosed");return}
        focusLane(lane)
        let allow = !before.allowed.allows(user)
        editSections(lane,matching:director.scopeAll ? .direction:.lane) {section,i,_ in
            section.permit(i,user,allow,directionAll:director.scopeAll)
        }
    }
    func accessPreview(_ p:V2,screen:V2,guide:inout Draft) {
        guard let mark=accessHit(p,screen:screen),let road=city.plan.roads.first(where:{$0.id==mark.road}) else{return}
        let part=AccessSection(road,network:built.net,point:mark.point.plane)
        guide.workRanges=[part.limits];guide.paths=[part.limits.line(part.axis)]
        guide.dots=[part.axis.point(part.limits.from),part.axis.point(part.limits.to)]
    }
}

