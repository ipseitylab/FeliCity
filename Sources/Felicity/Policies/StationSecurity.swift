import Foundation
import simd
import CivicCore

struct ScreeningTeam:Equatable,Sendable {
    let key:Int,point:V2,posts:Int
    var id:Int {1_350_000_000+key}
    func door(_ graph:StreetGraph)->Int? {
        guard let node=graph.closest(point,limit:180),
              graph.styles[graph.nodes[node].road]?.kind != .rail else{return nil}
        return node
    }
    func workplace(_ graph:StreetGraph,town:Town)->FelPlace {
        var p=FelPlace()
        p.id=Int32(id)
        p.jobs=Int32(posts)
        p.category=3;p.service=1;p.skill=1;p.wage=11100
        p.zone=Int32(RegionalGrid.page(point));p.x=point.x;p.z=point.y
        p.quality=0.85;p.transit=1;p.streetIndex = -1
        p.healthClass=InsuranceClass.civilService.rawValue
        if let node=door(graph) {
            let road=graph.nodes[node].road
            p.component=Int32(graph.component[road] ?? 0)
            p.road=Int32(road);p.streetIndex=Int32(node)
            p.staff=Int32(posts)
        }
        p.district=Int32(town.jurisdiction(point,fallback:0))
        return p
    }
    func access(_ graph:StreetGraph)->FelDoor {
        let at=door(graph)
        let run=at.flatMap{graph.routing.address($0)} ?? -1
        let side=at.map{i in dot(point-graph.nodes[i].xyz.plane,graph.nodes[i].normal)<0 ? -1:1} ?? 1
        return FelDoor(id:Int32(id),run:Int32(run),side:Int32(side),spaces:0,restricted:1,price:0,
                       discounted:0,role:3,x:point.x,z:point.y,access:1)
    }
}
struct SecurityRoll:Codable,Equatable,Sendable {
    var filled=0
    var payroll:Int64=0
    var valid:Bool {(0...131072).contains(filled) && (0...1_000_000_000_000).contains(payroll)}
}
struct MetroWatch {
    let teams:[ScreeningTeam]
    var posts:Int {teams.reduce(0){$0+$1.posts}}
    var policeCars:Int {(teams.count+2)/3}
    var equipment:Int64 {Int64(teams.count*8500+posts*1700)}
    var staffedHalls:Set<Int> {Set(teams.map(\.key))}
}
extension Town {
    /// Busiest shared hall determines the number of checks. Repeated services,
    /// stacked platforms and shared entrances must not create duplicate jobs.
    func metroWatch(enabled:Bool?=nil)->MetroWatch {
        guard enabled ?? cityPolicy.checkBags,let system=metro else{return MetroWatch(teams:[])}
        var halls=[Int:ScreeningTeam]()
        for line in lines where line.mode == .subway && line.enabled {
            guard let route=line.route,system.validates(route),system.yards[route.yard]?.active==true,
                  route.links.allSatisfy({system.tracks[abs($0)]?.available==true}) else{continue}
            for k in line.calls(system) {
                guard let station=system.stations[route.stops[k]],let entry=station.access.first else{continue}
                let doors=station.access.count
                let posts=min(28,max(3,doors*2)+(station.design == .tripleDeck ? 6:station.design == .interchange ? 3:0))
                if (halls[station.concourse]?.posts ?? 0)<posts {
                    halls[station.concourse]=ScreeningTeam(key:station.concourse,point:entry,posts:posts)
                }
            }
        }
        // The resident register uses a signed 17-bit site index. Never displace an
        // existing property to add a workplace, even at the simulation's site limit.
        let sorted=halls.values.sorted{$0.key<$1.key}
        return MetroWatch(teams:Array(sorted.prefix(max(0,Town.lotLimit-lots.count))))
    }
    mutating func recordScreeners(_ places:ArraySlice<FelPlace>,advance:Bool) {
        if places.isEmpty {screeners=nil;return}
        let sum=places.reduce(Int64.zero){$0+$1.payroll}
        screeners=SecurityRoll(filled:places.reduce(0){$0+Int($1.filled)},payroll:advance ? sum:screeners?.payroll ?? 0)
    }
}

