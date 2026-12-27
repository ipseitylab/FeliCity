import SwiftUI
import simd
import FelicityContracts

extension Studio {
    func rotateAirport(_ angle:Int){
        guard !busy else{return}
        campus.bearing=(campus.bearing+angle+360)%360
        if let point=campus.pin {surveyAirport(at:point)}
        else {refreshNeeded=true}
    }
    func frameAirport(_ plan:AirportPlan){
        let half=plan.size.extent
        let focus=plan.center-plan.axis*(half.x*0.515)
        let view=max(half.x*3.1,half.y*3.47)
        jumpTo(focus,range:view)
        viewRig.camera.yaw=Float(plan.angle)*Float.pi/180
        viewRig.camera.pitch=1.46
    }
    func surveyAirport(at point:V2?=nil){
        guard !busy,campus.planningAirport else{return}
        campus.offer=nil;campus.pin=point;message="";busy=true
        let state=city,epoch=modelEpoch,angle=campus.bearing,size=campus.airportScale
        let focus=viewRig.camera.focus.plane
        Task {
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){()throws->AirportEarthwork in
                    if let point {
                        return try AirportEarthwork.survey(AirportPlan(size:size,center:point,angle:angle),state)
                    }
                    return try AirportEarthwork.scout(size:size,angle:angle,near:focus,in:state)
                }.value
                guard epoch==modelEpoch,onCampus,campus.planningAirport,campus.airportScale==size,
                      campus.bearing==angle,campus.pin==point else{return}
                if point==nil {frameAirport(result.layout)}
                campus.pin=result.layout.center;campus.offer=result
                refreshNeeded=true
            }catch{toast(local(error))}
        }
    }
    func buildAirport(){
        guard !busy,campus.planningAirport,let bid=campus.offer,bid.layout==campus.requestedPlan(nil) else{return}
        let state=city,graph=built.streets,ward=district,epoch=modelEpoch,token=revision
        let uploader=CityUploader(renderer)
        busy=true;message=""
        Task {
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){()throws->Assembly in
                    let works=try AirportWorks(bid,in:state,district:ward,previous:graph)
                    return try works.stage(uploader)
                }.value
                guard modelEpoch==epoch,revision==token,let group=result.change.development?.new else{throw Violation("staleWork")}
                try accept(result)
                pickCampus(group,tab:.airsidePlan)
                frameAirport(bid.layout)
                toast("airportStubs")
            }catch{toast(local(error))}
        }
    }
}

extension CampusPanel {
    var masterPlan:some View {
        let layout=AirportPlan(size:choice.airportScale,center:choice.pin ?? .zero,angle:choice.bearing)
        let size=layout.size.extent*0.002
        return VStack(alignment:.leading,spacing:8){
            Picker(t("airportSize"),selection:Binding(get:{choice.airportScale},set:{scale in
                s.campus.airportScale=scale
                if let p=s.campus.pin {s.surveyAirport(at:p)}
            })) {
                ForEach(AirportScale.allCases,id:\.self){size in Text(t(size.rawValue)).tag(size)}
            }.labelsHidden().pickerStyle(.segmented)
            HStack(spacing:8){
                ModelArt(CampusUnit.hubTerminal.artwork)
                    .equatable().scaleEffect(1.27).frame(width:113,height:76).clipped()
                VStack(alignment:.leading,spacing:5){
                    Label("\(h.value(size.x,2)) × \(h.value(size.y,2)) km",systemImage:"viewfinder")
                    Label(layout.size == .metroField ? "4 · 3,660 – 4,040 m":"\(layout.size.count) × \(Int(layout.size.length)) m",systemImage:"airplane.departure")
                    Label("\(layout.segments.filter{$0.kind.stand}.count) "+t("connectedStands"),systemImage:"parkingsign")
                }.instrument(11.6).lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength:0)
            }.padding(6).recess(12)
            HStack(spacing:9){
                Text(t("airportBearing")).foregroundStyle(dim);Spacer()
                Button{ s.rotateAirport(-5) }label:{Image(systemName:"rotate.left")}
                Text("\(choice.bearing)°").frame(width:44).monospacedDigit()
                Button{ s.rotateAirport(5) }label:{Image(systemName:"rotate.right")}
            }.instrument(12.5).buttonStyle(.borderless)
            HStack(spacing:6){
                h.chip("findAirportSite",choice.offer==nil){s.surveyAirport()}
                if choice.pin != nil {
                    h.chip("reviewAirportSite",false){s.campus.clearAirport();s.message=""}
                }
            }
            if let offer=choice.offer {
                let funds=town.unlimited || town.balance>=offer.total
                VStack(alignment:.leading,spacing:6){
                    h.row("airportVolume",h.value(Float(offer.excavation/1e6),2)+" / "+h.value(Float(offer.embankment/1e6),2)+" Mm³")
                    h.row("airportGrade",h.money(offer.grading))
                    h.row("airportQuote",h.money(offer.total),funds ? accent:.orange)
                    if !funds {note("funds",StudioPalette.amber)}
                }.padding(10).recess(12)
                note("airportStubs")
                HStack(spacing:6){
                    h.chip("airportFit",false){s.frameAirport(offer.layout)}
                    h.chip("airportConfirm",true){s.buildAirport()}.disabled(!funds)
                }
            }else{
                note("chooseAirportSite")
                if choice.pin != nil && !s.message.isEmpty {note(s.message,StudioPalette.amber)}
                else{note("airportBldgNote",tone)}
            }
        }.disabled(s.busy)
    }
}


struct AirportConnections {
    let revision:UInt64
    let field:Int
    var roads=[V2]()
    var accessible=false
}
extension Studio {
    func airportNetwork(_ group:Campus)->AirportConnections {
        if let c=airportConnections,c.revision==revision && c.field==group.id {return c}
        let graph=built.streets
        let roads=Set(city.town.members(group.id).map(\.road))
        let linked=Set(roads.compactMap{graph.component[$0]})
        var result=AirportConnections(revision:revision,field:group.id)
        for road in city.plan.roads {
            guard let component=graph.component[road.id],linked.contains(component) else{continue}
            if !roads.contains(road.id) && (road.border != nil || !group.area.contains(road.path[0].plane) ||
                !group.area.contains(road.path.last!.plane)) {
                result.accessible=true
            }
            guard roads.contains(road.id),!road.ring,road.connector==nil,
                  let start=graph.first[road.id],let count=graph.size[road.id],count>1 else{continue}
            for node in [start,start+count-1] where !graph.junctions.contains(node) {
                let p=graph.nodes[node].xyz.plane
                if group.area.contains(p) {result.roads.append(p)}
            }
        }
        result.roads.sort{a,b in a.x==b.x ? a.y<b.y:a.x<b.x}
        airportConnections=result
        return result
    }
    func extendAirport(_ point:V2) {
        guard !busy else{return}
        changeTool(.road);changeMode(.straight)
        section = .preset(.avenue)
        jumpTo(point,range:918)
        anchors=[point];draft=Draft(cursor:point);draftID+=1;refreshNeeded=true
    }
}
extension CampusPanel {
    @ViewBuilder func airportApproach(_ c:Campus)->some View{
        let connections=s.airportNetwork(c)
        if !connections.accessible && !connections.roads.isEmpty {
            VStack(alignment:.leading,spacing:5){
                Label(t("airportAccess"),systemImage:"road.lanes")
                    .instrument(12,weight:.bold).foregroundStyle(StudioPalette.amber)
                note("airportRoadGuide")
                HStack(spacing:6) {
                    ForEach(Array(connections.roads.prefix(4).indices),id:\.self){i in
                        let p=connections.roads[i]
                        Button{s.extendAirport(p)}label:{
                            Label("\(i+1)",systemImage:"point.topleft.down.curvedto.point.bottomright.up")
                                .instrument(12).frame(maxWidth:.infinity).padding(.vertical,6).recess(7)
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(8).recess(12)
        }
    }
}

