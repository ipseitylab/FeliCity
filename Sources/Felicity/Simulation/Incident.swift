import Foundation
import simd
import CivicCore

/// Resolve the frontage every time the road graph is rebuilt. A demolished
/// lot releases its restriction, and an upgraded road may have new lane IDs.
/// A single-lane approach keeps a slow escorted passage. Where a parallel
/// driving lane is available, keep the kerb lane clear of new civilian trips.
struct FrontageHazards:Sendable {
    var slow=Set<Int>()
    var blocked=Set<Int>()
    init() {}
    init(_ t:Town,_ graph:StreetGraph) {
        guard let sites=t.frontageIncidents,!sites.isEmpty else{return}
        let lanes=graph.lanes
        var edges=Set<Int>()
        for lot in t.lots where sites[lot.id] != nil {
            guard let node=graph.address(lot),!graph.structures.contains(node) else{continue}
            let id=graph.corridor(lot)
            guard lanes.runs.indices.contains(id),lanes.runs[id].road==lot.road else{continue}
            let street=graph.nodes[node]
            let side=dot(lot.center-street.xyz.plane,street.normal)>=0 ? 1 : -1
            let section=lanes.runs[id]
            let motors=section.lanes.filter { i in
                let lane=lanes.lanes[i]
                return (lane.role == .drive || lane.role.busway) && lane.loanInlet<0
            }
            // On a one-way street the pavement on either side can be hit.
            guard let edge=motors.max(by:{
                lanes.lanes[$0].offset*Float(side)<lanes.lanes[$1].offset*Float(side)
            }) else{continue}
            let outside=lanes.lanes[edge]
            if outside.sign != side && motors.contains(where:{lanes.lanes[$0].sign==side}) {continue}
            let direction=motors.filter{lanes.lanes[$0].sign==outside.sign}
            slow.formUnion(direction)
            if outside.role == .drive,!outside.sealed,!outside.allowed.isEmpty,
               graph.styles[outside.road]?.reversible(outside.number) != true {edges.insert(edge)}
        }
        // Both kerbs of a one-way street can be damaged in one incident.
        // Never use another candidate closure or an exclusive lane as the
        // only bypass for a class which is legal on the affected lane.
        for edge in edges {
            let outside=lanes.lanes[edge]
            var bypass=VehicleSet()
            for k in lanes.runs[outside.corridor].lanes where !edges.contains(k) {
                let other=lanes.lanes[k]
                if other.sign==outside.sign,other.role == .drive,!other.sealed,other.loanInlet<0,
                   graph.styles[other.road]?.reversible(other.number) != true {
                    bypass.formUnion(other.allowed)
                }
            }
            if outside.allowed.subtracting(.group(.rescue)).isSubset(of:bypass),!bypass.isEmpty {
                blocked.insert(edge)
            }
        }
    }
    func apply(_ topology:LaneTopology,to flows:inout [FelStream]) {
        for lane in blocked {
            let k=topology.lanes[lane].corridor
            flows[k].blocked |= UInt64(1) << (lane&63)
        }
        // Friction applies to an entire corridor. Do not penalise the far
        // side of a two-way street for damage confined to one frontage.
        for lane in slow {
            let k=topology.lanes[lane].corridor
            if topology.runs[k].lanes.allSatisfy({slow.contains($0)}) {
                flows[k].friction=max(flows[k].friction,0.75)
            }
        }
    }
}

enum CrashCause:String,CaseIterable,Codable,Sendable {case rearEnd,sliding,laneDeparture,tireFailure}
struct RoadIncident:Codable,Equatable,Sendable {
    var id:Int,road:Int,corridor:Int,lane:Int
    var point:V3,tangent:V2
    var hour:Int,cause:CrashCause
    var severity:Float
    var stopping:Float
    var actor:Int?
    var other:Int?
    var patient:Int?
    var medical=false,towed=false
    // A regional patrol can move a crash off the carriageway while a
    // dispatched ambulance is still treating or transporting the patient.
    var regionalAid:Bool?
    static let aidFee:Int64=95_000
    var injuries:Int{severity>0.62 ? 2:severity>0.32 ? 1:0}
    var completed:Bool {towed && (medical || injuries==0)}
    // A tow has cleared the carriageway even when medical care is pending.
    // Otherwise the ambulance can queue behind the very car it must reach.
    var cleared:Bool {towed || regionalAid==true}
    func matches(_ graph:StreetGraph)->Bool {
        guard graph.lanes.lanes.indices.contains(lane) else{return false}
        let segment=graph.lanes.lanes[lane]
        return segment.road==road && segment.corridor==corridor
    }
    var valid:Bool {
        (1..<1_000_000_000).contains(id) && (1..<1_000_000_000).contains(road) && (0..<400000).contains(corridor)
            && (0..<1500000).contains(lane) && (0...1).contains(severity)
            && (1..<Traffic.maxArchiveVehicleID).contains(actor ?? 1)
            && (1..<Traffic.maxArchiveVehicleID).contains(other ?? 1)
            && (0...Int(Int32.max)).contains(patient ?? 0)
            && abs(point.x)<WorldScale.half && abs(point.z)<WorldScale.half && abs(point.y)<1000
            && abs(length(tangent)-1)<0.02 && (0...1e6).contains(stopping) && (0...51_000_000).contains(hour)
    }
    func obstructs(_ m:Move)->Float?{
        if cleared || m.roadUser == .rescue{return nil}
        if let id=m.driver?.id,id==actor || id==other{return 0}
        guard m.currentLane==lane else{return nil}
        let r=(point-m.position).plane
        let along=dot(r,tangent)
        return along>=0 && along<65 && abs(cross2(r,tangent))<4.8 ? max(0,along-3-m.dimensions.x*0.5):nil
    }
}
struct Pavement {
    var wet:Float
    var ice:Float
    var wear:Float
    var dark:Bool
    var friction:Float{clamp(0.86-0.25*wet-0.23*wear-0.51*ice,0.09,0.91)}
    func stoppingDistance(speed v:Float)->Float {v*(dark ? 1.34:0.89)+v*v/(2*9.81*friction)}
    func risk(speed v:Float,curvature k:Float,headway:Float,closing dv:Float)->Float {
        let slip=max(0,v*v*abs(k)/(9.81*friction)-0.66)
        let conflict=max(0,stoppingDistance(speed:max(0,dv))-headway)/max(1,headway+1)
        let wetRisk=1+ice*5.6+wet*1.15+wear*2.35+(dark ? 0.58:0)
        return clamp(wetRisk*(0.5+v*v/420)+min(28,slip*8+conflict*3.5),0,90)
    }
}
extension Town {
    var incidentCount:Int {incidents.count+(frontageIncidents?.count ?? 0)}
    mutating func protectFrontage(_ lot:Lot,until:Int) {
        guard lot.road>0,lot.id>0,until>hour else{return}
        if frontageIncidents==nil {frontageIncidents=[:]}
        let end=max(until,frontageIncidents?[lot.id] ?? 0)
        frontageIncidents?[lot.id]=end
    }
    mutating func expireIncidents(at h:Int) {
        if !incidents.isEmpty {incidents=incidents.filter{$0.value>h}}
        if let sites=frontageIncidents {
            let keep=sites.filter{$0.value>h}
            frontageIncidents=keep.isEmpty ? nil:keep
        }
    }
    var blockedLanes:Set<Int>{Set((accidents ?? []).filter{!$0.cleared}.map(\.lane))}
    func roadIce(_ id:Int)->Float {
        guard environment.snow>0 else{return 0}
        return max(0,environment.snow-(publicWorks?.deicer[id] ?? 0))
    }
    func pavement(_ id:Int,lit:Bool)->Pavement {
        Pavement(wet:environment.wet,ice:roadIce(id),wear:wear[id] ?? 0,dark:!lit && environment.sun(hour).w<0.19)
    }
    mutating func register(_ collision:RoadIncident) {
        if accidents==nil {accidents=[]}
        guard (accidents?.count ?? 0)<256,accidents?.contains(where:{$0.corridor==collision.corridor}) != true else{return}
        accidents?.append(collision)
        wear[collision.road]=min(1,(wear[collision.road] ?? 0)+0.011*collision.severity)
    }
}
extension PublicWorks {
    /// Give local crews the first dispatch cycle. On region-maintained
    /// approaches, the motorway patrol then covers any unstaffed duty.
    /// An assigned vehicle keeps its trip and settles its own work once.
    func regionalResponse(_ town:inout Town,graph:StreetGraph,people:inout Population,book:inout WorksAudit) {
        guard let incidents=town.accidents,!incidents.isEmpty else{return}
        var towing=Set<Int>(),medical=Set<Int>()
        for run in operations where run.caseID>0 {
            if run.kind == .wrecker {towing.insert(run.caseID)}
            if run.kind.handler == .paramedic {medical.insert(run.caseID)}
        }
        for (i,var crash) in incidents.enumerated() where !crash.completed {
            guard town.hour-crash.hour>=2,graph.regionalRoads.contains(crash.road),crash.matches(graph) else{continue}
            let needsTow = !crash.towed && !towing.contains(crash.id)
            let needsCare = crash.injuries>0 && !crash.medical && !medical.contains(crash.id)
            guard needsTow || needsCare else{continue}
            if crash.regionalAid != true {
                crash.regionalAid=true
                town.roadIncome-=RoadIncident.aidFee
                book.regionalResponses=(book.regionalResponses ?? 0)+1
            }
            if needsTow {crash.towed=true}
            if needsCare {
                crash.medical=true
                book.saved+=crash.injuries
                if let patient=crash.patient {people.treat(patient,change:18,on:town.day)}
            }
            town.accidents?[i]=crash
        }
    }
}
extension Traffic {
    /// Estimate stopping distance and side acceleration from the current trajectory.
    /// A roll only creates an incident on a lane an actual traveller is using.
    mutating func evaluateRoads(_ town:inout Town,graph:StreetGraph,seed:Bool) {
        let h=town.hour
        town.expireIncidents(at:h)
        for id in graph.styles.keys.sorted() {
            let load=Float(counts[id,default:0])+Float(roadVolumes?[id] ?? 0)/10
            let freeze=town.environment.temperature<1 ? 1+town.environment.wet:1
            let rate:Float=town.development.contains("roadTech") ? 0.000035:0.000055
            town.wear[id]=clamp(town.wear[id,default:0]+min(0.018,load*rate*freeze),0,1)
        }
        guard !seed else{return}
        if town.accidents != nil {
            // Mutual aid eventually reopens an isolated road and bills the city.
            // Never force any waiting driver across an occupied junction.
            let incidents=town.accidents ?? []
            let keep=incidents.filter{
                !$0.completed && $0.matches(graph) && h-$0.hour<72
            }
            let tow=incidents.reduce(0){$0+(!$1.cleared && h-$1.hour>=72 ? 1:0)}
            if tow>0 {town.roadIncome-=Int64(tow)*RoadIncident.aidFee}
            town.accidents=keep.isEmpty ? nil:keep
        }
        guard (town.accidents?.count ?? 0)<256,!running.isEmpty else{return}
        var reserved=Set((town.accidents ?? []).map(\.corridor))
        var snapshot:StreetOccupancy?
        for i in running.indices {
            let m=running[i]
            guard m.rate>3,m.kind<=2,m.roadUser != .rescue,let key=m.currentLane,
                  graph.lanes.lanes.indices.contains(key),let driver=m.driver else{continue}
            let lane=graph.lanes.lanes[key]
            if reserved.contains(lane.corridor) || driver.granted || (m.approach().map{$0.line-m.distance<10} ?? false){continue}
            let ticket=hashF(driver.id &* 89771 &+ h &* 24499)
            let exposure=min(12,1+(roadVolumes?[lane.road] ?? 0)/max(12,counts[lane.road] ?? 1))
            if ticket>0.0000028*Float(90*exposure) {continue}
            let surface=town.pavement(lane.road,lit:graph.styles[lane.road]?.lamps ?? false)
            let a=m.baseDirection
            let next=m.route[min(m.route.count-1,m.cursor+1)]-m.route[m.cursor]
            let bend=abs(cross2(a,unit(next.plane)))/max(1,length(next.plane))
            if snapshot==nil {snapshot=StreetOccupancy(running)}
            let front=snapshot!.leader(i)
            let delta=max(0,m.rate-front.speed)
            let rate=surface.risk(speed:m.rate,curvature:bend,headway:front.gap,closing:delta)
            guard ticket<rate*0.0000028*Float(exposure) else{continue}
            let braking=surface.stoppingDistance(speed:m.rate)
            let rear=front.gap<surface.stoppingDistance(speed:delta)
            let type:CrashCause=rear ? .rearEnd:surface.ice>0.1 || surface.wet>0.6 ? .sliding:surface.wear>0.71 ? .tireFailure:.laneDeparture
            let severity=clamp((rear ? delta:m.rate)*0.029+(1-surface.friction)*0.38+0.11*hashF(h+driver.id),0,1)
            let incident=RoadIncident(id:crashes+1,road:lane.road,corridor:lane.corridor,lane:key,
                point:m.position,tangent:m.dir,hour:h,cause:type,severity:severity,stopping:braking,
                actor:driver.id,other:rear ? front.id:nil,patient:driver.passengerID)
            guard incident.valid else{continue}
            town.register(incident);crashes+=1;reserved.insert(lane.corridor)
            if reserved.count>=256 {break}
        }
    }
}
