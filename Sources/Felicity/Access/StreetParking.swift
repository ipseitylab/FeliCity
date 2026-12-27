import Foundation
import simd

/// A painted stall and a bookable stall have the same origin and station.
/// Stations stay fixed when a traffic control or a driveway changes.
struct KerbReference: Sendable {
    let edge: V2
    let station: Float
    let grade: Float
    let lane: Int
    let width: Float
}

struct KerbExclusions {
    var plots: EstateIndex
    private var stops = [Int: [ClosedRange<Float>]]()
    private var nearby = [Int: [V2]]()

    init(_ town: Town, plots: EstateIndex? = nil) {
        self.plots = plots ?? EstateIndex()
        if plots == nil {
            for lot in town.lots where lot.born+3 <= town.hour && !lot.damaged && PropertyDrive.valid(lot) {
                self.plots.connect(lot, lot.drivePlan)
            }
        }
        for line in town.lines where line.enabled && line.mode.usesStopPost && line.intact {
            let reach: Float = line.mode == .brt ? 23.5 : 15.2
            for i in line.through {
                if let calls = line.callsAt, calls.indices.contains(i) {
                    let call = calls[i]
                    stops[call.road, default: []].append((call.station-reach)...(call.station+reach))
                } else {
                    let p = line.stops[i]
                    let key = ParcelIndex.key(p)
                    for x in -1...1 {for y in -1...1 {nearby[key+x+y*4096, default: []].append(p)}}
                }
            }
        }
    }
    func permits(_ bank: ParkingBank) -> Bool {
        guard let ref = bank.kerb else {return true}
        if plots.entrance(ref.edge, road: bank.road, margin: KerbLot.length/2 + 0.35) {return false}
        if stops[bank.road]?.contains(where: {$0.contains(ref.station)}) == true {return false}
        return nearby[ParcelIndex.key(bank.center)]?.contains(where: {distance_squared(bank.center,$0) < 17*17}) != true
    }
}

struct KerbLot {
    static let length: Float = 6.4
    let bank: ParkingBank
    let head, tail: V3
    let width: Float
    let side: V2

    static func visit(_ road: Road, _ network: Network, base: Int = 0, _ body: (Self) -> Void) {
        let section = road.section
        guard section.kind == .street || section.kind == .avenue,
              section.parts?.contains(where: {$0.kind == .parking}) == true else {return}
        let path = network.fitted(road)
        let axis = Chainage(path)
        guard axis.length >= 14 else {return}
        let junctions = (network.byRoad[road.id] ?? []).map {network.junctions[$0]}
        let transitions = SectionBlend(road, junctions, station: axis.stations, physical: path)
        let hidden = junctions.reduce(into: Set<Int>()) {$0.formUnion($1.hiddenSegments(road.id, last: path.count-1))}
        let normals = network.normals(road,path.map(\.plane))
        var metres: [Float] = [0]
        for i in 1..<path.count {metres.append(metres[i-1]+distance(path[i-1],path[i]))}
        let bans = (road.orders ?? []).filter {$0.parking == false}
        let survey = bans.isEmpty ? nil:Chainage(network.design.alignment(road))
        let spaces = section.layout.filter {$0.strip.kind == .parking}
        for (ordinal, strip) in spaces.enumerated() {
            let side: Float = strip.center < 0 ? -1:1
            // Follow the lane on this side of the parking strip. A manually
            // reversed one-way section must reverse its parking direction too.
            let drives=section.traveling.enumerated().filter {$0.element.strip.kind == .drive || $0.element.strip.kind == .bus}
            guard let (laneNumber,lane)=drives.min(by: {abs($0.element.center-strip.center)<abs($1.element.center-strip.center)}),
                  strip.strip.width>=1.88 else {continue}
            // Do not reserve spaces behind a barrier, a second parking row
            // or a cycleway. Each space has a single, legal approach side.
            let between=min(lane.center,strip.center)...max(lane.center,strip.center)
            if section.layout.contains(where: {between.contains($0.center) && $0.center != lane.center &&
                $0.center != strip.center && $0.strip.kind != .shoulder}) {continue}
            let direction = Float(lane.strip.direction)
            var at: Float = 7.6
            while at+6.8 <= axis.length {
                defer {at += length}
                let a = at-length/2, b = at+length/2
                let first = axis.index(a-2)+1, last = axis.index(b+2)+1
                guard !(first...last).contains(where: {hidden.contains($0) || road.span(at:$0-1) != nil}),
                      transitions.sample(a)==nil, transitions.sample(b)==nil else {continue}
                let q = axis.position(at)
                let i = min(path.count-2, Int(q)), t = q-Float(i)
                if let survey {
                    let fraction=survey.station(i,t)/survey.length
                    if bans.contains(where: {$0.sign==Int(side) && $0.span?.contains(fraction)==true}) {continue}
                }
                let normal = unit(lerp(normals[i],normals[i+1],t))
                let p = axis.point(at)
                let center = p+xyz(normal*strip.center,0.114)
                let begin = axis.point(a)+xyz(axis.normal(a)*strip.center,0)
                let end = axis.point(b)+xyz(axis.normal(b)*strip.center,0)
                let tangent = unit((end-begin).plane)
                // A rigid car cannot fit a sharp hairpin, a steep ramp or
                // the shortened inside of a very small-radius bend.
                guard distance(begin.plane,end.plane)>5.84, abs(begin.y-end.y)<0.62,
                      distance((begin.plane+end.plane)*0.5,center.plane)<0.19 else {continue}
                let key = -((road.id<<32)+(ordinal<<24)+Int((at*10).rounded())+1)
                let edge = p.plane+normal*(section.half*side)
                let grade=(end.y-begin.y)/distance(begin.plane,end.plane)*direction
                let ref=KerbReference(edge:edge,station:mixF(metres[i],metres[i+1],t),grade:grade,
                                      lane:laneNumber,width:strip.strip.width)
                let site = ParkingBank(base:key,road:road.id,at:base+i+(t>0.5 ? 1:0),lot:0,p:center,axis:tangent*direction,
                                       count:1,cents:0,restricted:false,garage:false,type:nil,accessible:0,kerb:ref)
                body(Self(bank:site,head:begin,tail:end,width:strip.strip.width,side:normal*side))
            }
        }
    }
}

extension Geometry {
    mutating func markKerb(_ road: Road, _ net: Network, _ exclude: KerbExclusions) {
        KerbLot.visit(road,net) { space in
            guard exclude.permits(space.bank) else {return}
            let tone=0xd6d4c9
            let offset=xyz(space.side*(space.width/2-0.13),0)
            let contact=xyz(space.side*min(0.44,space.width*0.31),0)
            let y=V3(0,0.062,0)
            for (u,v) in [(space.head,space.tail),(space.tail,space.head)] {
                let corner=u+y-offset+(v-u)*0.018
                stripe(corner,corner+contact,0.10,tone)
                stripe(corner,corner+(v-u)*0.114,0.10,tone)
                let end=u+y+offset+(v-u)*0.018
                stripe(end-contact,end,0.10,tone)
            }
        }
    }
}


extension ParkingIndex {
    func containsMarkedBay(_ key: Int, position: V3, direction: V2) -> Bool {
        guard allKeys.contains(key), let list=grid[Self.bin(position.plane)] else {return false}
        return list.contains { i in
            let site=sites[i]
            return site.base == key && site.kerb != nil && distance_squared(site.p,position)<0.0064 &&
                   dot(site.axis,direction)>0.99
        }
    }
}

extension Traffic {
    /// The destination may have been taken out by a building that came
    /// into service, without any change to the lane topology. Return the
    /// trip to the resident scheduler, including future departures.
    mutating func recheckKerbs(_ index: ParkingIndex) {
        func rejected(_ car: Move) -> Bool {
            guard let t=car.driver?.parking, t.key<0, t.unmarked != true else {return false}
            return !index.containsMarkedBay(t.key,position:t.position,direction:t.facing)
        }
        let denied=running.filter(rejected)+(departures?.filter(rejected) ?? [])
        if !denied.isEmpty {
            for m in denied {resolve(m,interrupted:true)}
            running.removeAll(where:rejected)
            departures?.removeAll(where:rejected)
            var stats=meter
            stats.abandonedTrips+=denied.count
            counters=stats
        }
        let removed=parked.compactMap { key, vehicle -> Int? in
            if key>=0 || vehicle.unmarked == true {return nil}
            return index.containsMarkedBay(key,position:vehicle.pose.xyz3,direction:V2(vehicle.pose.w,vehicle.attitude.x)) ? nil:key
        }
        for key in removed {vacate(key)}
    }
    mutating func updateKerbs(_ town: Town, _ graph: StreetGraph) {
        guard parked.contains(where: {$0.key<0 && $0.value.unmarked != true}) ||
              running.contains(where: {($0.driver?.parking?.key ?? 0)<0}) ||
              departures?.contains(where: {($0.driver?.parking?.key ?? 0)<0}) == true else {return}
        let exclusions=KerbExclusions(town)
        var available=ParkingIndex()
        for site in graph.curbs.sites where exclusions.permits(site) {available.append(site)}
        recheckKerbs(available)
    }
}

