import Foundation
import simd
import FelicityContracts
extension Railway {
    func journey(_ route:MetroRoute,line:Line,reverse:Bool)->Journey? {
        guard validates(route),let clock=line.timetable(self,0,available:line.vehicles) ?? line.dispatches else{return nil}
        let edges=reverse ? route.links.reversed().map{-$0}:route.links
        var path=[V3]()
        var stops=Set<Int>()
        for (index,key) in edges.enumerated(){
            guard let segment=tracks[abs(key)],segment.available else{return nil}
            let points=key>0 ? segment.path:Array(segment.path.reversed())
            path.append(contentsOf:points.dropFirst(index==0 ? 0:1))
            let stop=reverse ? route.links.count-1-index:index+1
            if clock.stopIDs.contains(stop){stops.insert(path.count-1)}
        }
        return Journey(points:path,roads:[],seconds:clock.journey,stops:stops)
    }
}
extension Town {
    var rapid:Railway{metro ?? Railway()}
    // Old scenarios can have a next-ID cursor that points at a live line.
    // Advance it only on a successful edit and keep room for its successor.
    var availableLineID:Int? {
        guard (1..<999_999_999).contains(lineID) else{return nil}
        var candidate=lineID
        let used=Set(lines.map(\.id))
        while used.contains(candidate){candidate+=1}
        return candidate<999_999_999 ? candidate:nil
    }
    @discardableResult
    mutating func openRail(_ plan:TrackPlan,title:String?=nil,color:Int,fleet:Int=7,charge:Bool=true)throws->Int {
        guard lines.count<128,let id=availableLineID,(1...30).contains(fleet) else{throw Violation("badMetro")}
        var system=rapid
        try system.construct(plan)
        guard system.validates(plan.route) else{throw Violation("badMetro")}
        let centers=plan.route.stops.compactMap{system.stations[$0]?.center.plane}
        let n=min(fleet,system.yards[plan.route.yard]?.spaces ?? 0)
        guard n>0 else{throw Violation("yardFull")}
        let high=plan.express != nil
        let fare=plan.express?.railFamily == .railConventional ? 350:high ? 680:180
        var line=Line(id:id,mode:high ? .train:.subway,stops:centers,vehicles:n,fare:fare,paint:color)
        line.name=title;line.route=plan.route
        var settings=LineFleet()
        settings.vehicle=plan.express ?? .metroSix;settings.depot=plan.route.yard;settings.dwell=high ? 50:24
        line.fleet=settings
        guard line.valid else{throw Violation("badMetro")}
        let outside=try system.outsideLinks(gateways ?? [])
        if charge {try pay(plan.cost)}
        if !outside.isEmpty {gateways=outside}
        for station in plan.stations{system.stations[station.id]?.opening=hour}
        metro=system;lines.append(line);lineID=id+1
        return id
    }
    mutating func prepareTransit(graph:StreetGraph?=nil) {
        let rail=rapid
        var slots=rail.yards.mapValues(\.spaces)
        for i in lines.indices {
            var line=lines[i]
            var active=line.vehicles
            if line.mode.duty != nil && assignedStock(&line,seed:line.id,graph:graph)==nil {active=0}
            line.refreshDoorAccess(graph)
            if let route=line.route {
                let available=slots[route.yard] ?? 0
                active=min(active,available)
                if rail.yards[route.yard]?.service ?? 100<70{active=active*4/5}
            }else if let site=line.fleet?.depot {
                if let depot=lots.first(where:{$0.id==site}),depot.inService && depot.reliability>=0.3 {
                    active=min(active,4+depot.level*6)
                }else{active=0}
            }
            if line.configuration.maintenance<85 && active>=3 {
                active-=max(1,(100-line.configuration.maintenance)*active/160)
            }
            var timetable=line.timetable(rail,hour,available:active)
            if (line.mode == .ferry || line.mode == .airline),development.contains("airAndSea"),
               let original=timetable?.expense {timetable?.expense=original*85/100}
            if let old=line.dispatches,let new=timetable {
                let sameStops=old.stopIDs==new.stopIDs && old.bookedCapacity==new.bookedCapacity
                let sameHeadway=old.interval==new.interval && old.active==new.active && old.phaseSecond==new.phaseSecond
                // A clock-driven service change keeps the paid manifest of a
                // train in motion. Explicit retimings and capacity edits reset it.
                if sameStops && (sameHeadway || old.hour != hour) {
                    timetable?.loadPerHour=old.loadPerHour
                    timetable?.revenuePerHour=old.revenuePerHour
                    if old.hour==hour && sameHeadway {timetable?.restoreCounts(old)}
                }else{calls?.removeAll{$0.line==line.id};line.readings=nil}
            }else if let old=line.dispatches {
                if line.enabled && line.intact && !line.operating(hour) && active>0 &&
                   old.stopIDs==line.calls(rail) && old.bookedCapacity==line.seatCount &&
                   calls?.contains(where:{$0.line==line.id && $0.start<Int64(hour)*3600 &&
                       $0.start+Int64(ceil(old.journey))>=Int64(hour)*3600})==true {
                    var last=old
                    last.hour=hour;last.finishing=true;last.expense=0
                    last.restoreCounts(nil)
                    timetable=last
                }else{calls?.removeAll{$0.line==line.id};line.readings=nil}
            }
            if let route=line.route {slots[route.yard,default:0]-=timetable?.active ?? 0}
            line.dispatches=timetable
            lines[i]=line
        }
    }
    mutating func railService() {
        guard var railway=metro,!railway.tracks.isEmpty else{return}
        var frequency=[Int:Float](),budget=[Int:Float]()
        for line in lines where line.enabled {
            guard let train=line.route,let schedule=line.dispatches else{continue}
            let index=Float(line.configuration.maintenance)*0.01
            for key in train.links {
                let id=abs(key)
                frequency[id,default:0]+=7200/Float(schedule.interval)
                budget[id]=max(budget[id] ?? 0,index)
            }
        }
        for id in railway.tracks.keys.sorted() {
            guard var segment=railway.tracks[id] else{continue}
            let service=budget[id] ?? 1
            let count=frequency[id] ?? 0
            segment.wear=clamp(segment.wear+0.000041*count-0.0012*service,0,1)
            if segment.minutesOut>0 {
                segment.minutesOut=max(0,segment.minutesOut-60)
                if segment.minutesOut==0 {segment.wear=0.15}
            }else if segment.wear>0.95 {segment.minutesOut=60+Int(180/max(0.5,service))}
            railway.tracks[id]=segment
        }
        metro=railway
    }
    mutating func validateTransit()throws{
        guard Set(lines.map(\.id)).count==lines.count else{throw Violation("badMetro")}
        try validateBoardings();try verifyRailLinks()
        if let rail=metro {
            try rail.validate()
            for l in lines where l.route != nil {
                guard let r=l.route,rail.validates(r),l.mode==(rail.stations[r.stops[0]]?.design == .highSpeedHall ? .train:.subway),r.stops.map({rail.stations[$0]!.center.plane})==l.stops else{throw Violation("badMetro")}
            }
        }else if lines.contains(where:{$0.route != nil}){throw Violation("badMetro")}
    }
}
struct TransitSnapshot:Sendable {
    let metro:Railway?
    let lines:[Line]
    let next:Int
    let gates:[OutsideLink]
    init(_ t:Town){
        metro=t.metro;next=t.lineID;gates=(t.gateways ?? []).filter{$0.railGate != nil}
        lines=t.lines.map { value in var line=value;line.clearSchedule();return line }
    }
    var memory:Int {(metro?.memory ?? 0)+lines.count*(16 << 10)}
    func apply(_ c:inout City){
        // Rewind construction only. Keep the operation of every surviving
        // service, station and yard, including changes made since the build.
        let live=c.town.rapid
        var network=metro
        if network != nil {
            for (key,var station) in live.stations {
                guard let node=network?.stations[key] else{continue}
                station.tangent=node.tangent
                network?.stations[key]=station
            }
            for (key,track) in live.tracks where network?.tracks[key] != nil {network?.tracks[key]=track}
            for (key,yard) in live.yards where network?.yards[key] != nil {network?.yards[key]=yard}
        }
        let current=Dictionary(uniqueKeysWithValues:c.town.lines.map{($0.id,$0)})
        let removed=Set(current.keys).subtracting(lines.map(\.id))
        c.town.metro=network
        c.town.lines=lines.map{current[$0.id] ?? $0}
        c.town.lineID=max(c.town.lineID,next)
        let liveGates=c.town.gateways ?? []
        var other=liveGates.filter{$0.railGate==nil}
        for saved in gates {
            // A surviving border station keeps its operating limits and this hour's counts.
            var gate=liveGates.first{$0.railGate==saved.railGate} ?? saved
            if other.contains(where:{$0.id==gate.id}) {gate.id=(other.map(\.id).max() ?? 0)+1}
            other.append(gate)
        }
        c.town.gateways=other.isEmpty ? nil:other
        c.town.calls?.removeAll{removed.contains(Int($0.line))}
        c.traffic.withdrawService(removed)
        c.town.prepareTransit()
    }
}
extension Town {
    mutating func addMetro(_ points:[V2],tier:RailLevel,land:Land,net:Network,
                           colour:Int,count:Int)throws{
        let marks=points.map{RailAnchor(point:$0,tier:tier)}
        let proposal=try TrackEngineer(land:land,lines:rapid,network:net).design(marks)
        try openRail(proposal,color:colour,fleet:count,charge:false)
    }
    mutating func planMetro(_ survey:Subdivision,_ land:Land,_ network:Network){
        guard survey.plan.transit,survey.blocks>=9 else{return}
        let interval=max(2,survey.blocks/10),c=survey.main
        let values=Array(stride(from:-c/interval,through:c/interval,by:1)).map{$0*interval+c}
            .filter{$0>0 && $0<survey.blocks}
        for axis in 0...1 {
            let path=values.compactMap{j->V2? in
                if axis==1 && survey.quays && j>survey.near && j<survey.far{return nil}
                let p=axis==0 ? survey.point(Float(j),Float(c)):survey.point(Float(c),Float(j))
                return land.h(p)>0.2 ? p:nil
            }
            if path.count<2{continue}
            do{
                try addMetro(path,tier:axis==0 ? .subsurface:.deepBore,land:land,net:network,
                          colour:axis==0 ? 0x0ba697:0xf3993d,count:survey.blocks>=25 ? 10:5)
            }catch {
                // A dry pair of consecutive stations can still operate where an
                // intervening inlet prevents the full planned axis from opening.
                for (a,b) in zip(path,path.dropFirst()) {
                    if (try? addMetro([a,b],tier:axis==0 ? .subsurface:.deepBore,land:land,net:network,
                                    colour:axis==0 ? 0x0ba697:0xf3993d,count:3)) != nil {break}
                }
            }
        }
        prepareTransit()
    }
}
extension City {
    static func introduction()throws->Self {try introductionLayout().city}
    static func introductionLayout()throws->CityGenerator.Prepared {
        var layout=try alderLayout()
        try layout.city.addIntroductionLines(layout.network)
        return layout
    }
    private mutating func addIntroductionLines(_ net:Network)throws {
        try town.addMetro([[-500,-182],[-350,-182],[-175,-182]],tier:.subsurface,
                            land:land,net:net,colour:0x0da88e,count:3)
        try town.addMetro([[-350,-396],[-350,-182],[-350,25],[-350,223]],tier:.deepBore,
                            land:land,net:net,colour:0xe9883b,count:4)
        town.prepareTransit()
    }
}
