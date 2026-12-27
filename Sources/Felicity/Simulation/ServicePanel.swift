import Foundation
import SwiftUI
import simd

struct DispatcherSelection:Sendable {
    var kind:CallKind = .refuse
    var index=0
    var sector=0
    var arm:Int?
    var showRuns=true
    var expansions=false
}
extension Studio {
    func serviceTarget(_ p:V2) {
        guard let i=city.town.lot(at:p,range:38) else{siteID=nil;return}
        let l=city.town.lots[i]
        siteID=l.id;trip=nil
        if let chosen=l.operatingRoles.first {dispatcher.kind=chosen}
        dispatcher.index=0
    }
    func civicChange(_ cost:Int64=0,_ body:(inout CivicBuilding)->Void) {
        guard let i=siteIndex else{return}
        let before=city.town.lots[i]
        var b=before.civic;body(&b)
        guard b.valid,b != before.civic else{return}
        if b.sockets != before.civic.sockets {
            modifyLot({$0.campus=b},cost:cost)
        }else{
            do {
                var next=city.town
                try next.pay(cost)
                var l=before;l.campus=b
                next.lots[i]=l
                try history.push(Edit(sites:[before],after:[l],balanceChange:next.balance-city.town.balance))
                next.services=nil
                city.town=next;canRedo=false;canUndo=true;dirty=true;version+=1
            }catch{toast(local(error))}
        }
    }
    func manageDispatch(_ body:(inout PublicWorks)->Void) {
        var next=city.town.publicWorks ?? PublicWorks()
        body(&next)
        guard next.valid else{return}
        city.town.publicWorks=next;dirty=true;version+=1
    }
    func traceRun(_ run:ServiceRun) {
        let graph=built.streets
        if let id=run.truck,let agent=city.traffic.running.first(where:{$0.driver?.id==id}) {
            jumpTo(agent.position.plane,range:170)
            trip=Journey(points:agent.route,roads:agent.alignment,seconds:run.seconds*(1-run.progress))
        }else{
            var points=[run.origin]
            if let out=run.route {
                for k in out.corridors where graph.lanes.centroids.indices.contains(Int(k)){points.append(graph.lanes.centroids[Int(k)])}
            }
            points.append(run.goal)
            jumpTo((run.origin+run.goal)/2,range:clamp(distance(run.origin,run.goal)*1.2,150,3800))
            trip=Journey(points:points.map{xyz($0,city.land.h($0)+2)},roads:run.route?.roads(graph) ?? [],seconds:run.seconds)
        }
    }
}
extension HUD {
    @ViewBuilder func facilityBrief(_ site:Lot)->some View {
        if site.kind.governmentFacility {
            GovernanceSiteReport(s:s,site:site)
        }else if site.kind.daySchool {
            let layer=ServiceLayer.forSchool(site.kind)
            let load=site.inService ? site.settlement?.enrolled ?? 0:0
            let capacity=site.teachingSeats
            let ratio=Double(load)/Double(max(1,capacity))
            let hue=ratio>=0.97 ? StudioPalette.amber:StudioPalette.aqua
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Label(t("pupilAdmissions"),systemImage:"graduationcap.fill")
                    Spacer()
                    Text("\(load) / \(capacity)").monospacedDigit().foregroundStyle(hue)
                }.instrument(13,weight:.semibold)
                ProgressView(value:min(1,ratio)).tint(hue).accessibilityLabel(t("studentsOnRoll"))
                Text(t(site.kind.rawValue+"Schedule")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                HStack {
                    chip("coverageMap",s.activeLayer==layer){s.pickInformation(layer)}
                    chip("attainmentMap",s.activeLayer == .attainment){s.pickInformation(.attainment)}
                }
            }.padding(10).recess(11)
        }
    }
    @ViewBuilder func stationOptions(_ site:Lot)->some View {
        if site.kind.category==3 || site.kind == .warehouse || site.kind == .works || site.kind == .hotel {
            let settings=site.civic
            Divider()
            let single=site.kind.daySchool
            if !single {title("annexes","square.grid.3x3.square")}
            check("enabled",settings.enabled){v in s.civicChange{$0.enabled=v}}
            if !site.operatingRoles.isEmpty {
                row("responders",site.availableVehicles.formatted())
                if site.beds>0 {row("intakeCapacity",site.beds.formatted())}
                check("onCall",settings.emergencyOnly){v in s.civicChange{$0.emergencyOnly=v}}
            }
            if !site.kind.governmentFacility && (single || !site.operatingRoles.isEmpty) {
                check("allZones",settings.serves.isEmpty){v in
                    s.civicChange{$0.serves=v ? []:[site.district]}
                }
                if !settings.serves.isEmpty {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:41))],spacing:6){
                        ForEach(town.districts.indices,id:\.self){i in
                            Button{
                                s.civicChange{base in
                                    if base.serves.contains(i){base.serves.remove(i)}else{base.serves.insert(i)}
                                }
                            }label:{Text("#\(i+1)").frame(maxWidth:.infinity,minHeight:26)}.buttonStyle(Press(selected:settings.serves.contains(i)))
                        }
                    }
                }
            }
            if single {
                interiorMenu(site,settings)
            } else {
                chip("editCompound",s.dispatcher.expansions){s.dispatcher.expansions.toggle()}
                if s.dispatcher.expansions {moduleMenu(site,settings)}
            }
        }
    }
    @ViewBuilder func moduleMenu(_ l:Lot,_ building:CivicBuilding)->some View {
        caption("sockets")
        let labels=["sideAWest","sideAEast","sideBWest","sideBEast","onRoof"]
        ForEach(0..<5,id:\.self){i in
            HStack {
                Text(t(labels[i])).foregroundStyle(dim)
                Spacer()
                if let part=building.sockets[i] {
                    Text(t(part.rawValue))
                    icon("removeModule","minus.circle"){s.civicChange{$0.sockets[i]=nil}}
                }else{
                    Button(s.dispatcher.arm==i ? t("selectedSocket"):t("openSocket")){
                        s.dispatcher.arm=i
                    }.buttonStyle(.plain).foregroundStyle(accent)
                }
            }
        }
        ForEach(Attachment.allCases.filter{$0.accepts(l.kind)},id:\.self){m in
            let selected=s.dispatcher.arm
            let socket=selected.flatMap{slot in
                (building.sockets[slot]==nil && (slot==4)==m.roof) ? slot:nil
            } ?? building.available(m)
            if let socket {
                Button {
                    s.civicChange(m.price){$0.sockets[socket]=m}
                    s.dispatcher.arm=nil
                }label:{
                    HStack{Image(systemName:"plus");Text(t(m.rawValue));Spacer();Text(money(m.price)).font(.caption)}.padding(6)
                }.buttonStyle(Press(selected:false))
            }
        }
        interiorMenu(l,building)
    }
    @ViewBuilder func interiorMenu(_ l:Lot,_ building:CivicBuilding)->some View {
        caption("internalSystems")
        ForEach(InternalUpgrade.allCases.filter{$0.accepts(l.kind)},id:\.self){k in
            let current=building.upgrades.contains(k)
            HStack{
                chip(k.rawValue,current){
                    s.civicChange(current ? 0:k.price){base in
                        if current{base.upgrades.remove(k)}else{base.upgrades.insert(k)}
                    }
                }
                if !current {Text(money(k.price)).foregroundStyle(dim).font(.caption)}
            }
        }
    }
    @ViewBuilder func localService(_ l:Lot)->some View {
        let v=l.desk
        title("doorstep","house.lodge")
        row("address",t(l.kind.rawValue)+" #\(l.id)")
        row("refuse",value(Float(v.refuse)*0.001,1)+" kg")
        if l.kind == .garbage {row("storage",value(Float(v.store)*0.001,1)+" kg")}
        row("mailHeld",v.mail.formatted())
        if l.kind == .post || l.kind == .postHub{row("lettersSorted","\(v.sorted) / \(v.outbox)")}
        if v.deaths>0 {row("deathcare",String(v.deaths),.orange)}
        if v.patients>0 {row("paramedic",String(v.patients),.orange)}
        if v.custody>0 || v.released>0 {row("inCustody","\(v.custody) / \(v.released)")}
        if v.sheltered>0 {row("evacuate",String(v.sheltered))}
        row("crimeRisk",percent(v.crime));row("serviceQuality",percent(v.availability))
        if v.fire>0 {row("blaze",percent(v.fire),.orange)}
        HStack {
            chip("clearFilter",false){s.siteID=nil;s.trip=nil}
            chip("inspect",false){s.action = .inspect;s.changeTool(.city);s.siteID=l.id}
        }
        facilityBrief(l)
        stationOptions(l)
    }
    @ViewBuilder func incidents(_ list:[RoadIncident])->some View {
        if !list.isEmpty {
            title("laneClosures","exclamationmark.triangle")
            ForEach(list.prefix(10),id:\.id){a in
                HStack{
                    Text("#\(a.id)").monospacedDigit()
                    Text(t(a.cause.rawValue))
                    Spacer()
                    icon("locate","scope"){s.jumpTo(a.point.plane,range:103)}
                }
                let lanes=s.built.streets.lanes.lanes
                if lanes.indices.contains(a.lane) {row("address","#\(a.road)  ·  "+t("lane")+" \(lanes[a.lane].number+1)")}
                row("brakingRun",value(a.stopping)+" m")
                row("injuries",String(a.injuries))
                if a.regionalAid==true {row("regionalRoadAid",t("roadReopened"),accent)}
                row("wrecker",t(a.towed ? "cleared":"pendingCrew"))
                if a.injuries>0 {row("paramedic",t(a.medical ? "cleared":"pendingCrew"))}
            }
        }
    }
    @ViewBuilder func activeService(_ job:ServiceRun)->some View {
        row("address","#\(job.provider) → "+(job.destination==0 ? t("road")+" #\(job.road)":"#\(job.destination)"))
        row("travelTime",value(job.seconds/60,1)+" min")
        if let id=job.truck {row("assignedTruck","#\(id)")}
        ProgressView(value:Double(job.progress)).tint(accent)
        HStack{chip("inspectRoute",false){s.traceRun(job)};if let key=job.truck{FollowLink(s:s,id:key)}}
    }
    var dispatchPanel:some View{DispatchDesk(s:s)}
}
