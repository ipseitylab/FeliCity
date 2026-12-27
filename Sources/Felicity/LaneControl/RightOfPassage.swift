import Foundation
import simd

/// Fractions of the horizontal survey, independent of deck grade and of the
/// number of samples used to draw a curve. A control boundary has no new
/// intersection, land parcel, signal, toll, ramp socket or maintenance cost.
struct ControlSpan:Codable,Equatable,Sendable {
    let start,end:Float
    init(_ a:Float,_ b:Float) {start=a;end=b}
    init(_ cut:RoadRange,length:Float){
        start=clamp(cut.from/max(0.01,length),0,1)
        end=clamp(cut.to/max(0.01,length),0,1)
    }
    var valid:Bool {start>=0 && end<=1 && end>start}
    var center:Float {(start+end)/2}
    func contains(_ point:Float)->Bool {point>=start && point<end || end==1 && point==1}
    func slice(_ cut:RoadRange,length:Float)->Self? {
        let a=max(cut.from,start*length),b=min(cut.to,end*length)
        guard b-a>0.02 else{return nil}
        return Self(clamp((a-cut.from)/cut.length,0,1),clamp((b-cut.from)/cut.length,0,1))
    }
}
extension SectionOrder {
    var redundant:Bool {
        speed==0 && !closed && change && access == .all && permissions==nil && walk==nil && parking==nil
    }
    var closedToTraffic:Bool {closed || access.isEmpty || permissions?.isEmpty==true}
    func inside(_ a:Float,_ b:Float,_ length:Float,ring:Bool=false)->Bool {
        var pos=(span == nil ? station:(a+b)*0.5/length)
        if let span {return span.contains(pos>1 && ring ? pos-1:pos)}
        pos*=length
        if ring && pos<a {pos+=length}
        return pos>=a && (pos<b || (b>=length && pos==length))
    }
}

extension Section {
    /// The lane type supplies a default, not an irrevocable ban. A lane
    /// explicitly opened to rescue services is usable on a dispatch. Explicit
    /// exclusions still hold with a siren and override ordinary exemptions.
    func domain(_ lane:Int)->VehicleSet {
        switch role(lane) {
        case .railTrack:return .group(.train,.cargoRail)
        case .nonMotor:return .group(.cyclist,.electricCycle)
        case .drive,.bus,.brtLane:
            var v=VehicleSet.group(.privateCar,.taxiCab,.rideHail,.publicBus,.brtBus,.freightTruck,.serviceVan,.rescue,.motorcycle)
            if kind != .freeway && kind != .slip {v.formUnion(.group(.cyclist,.electricCycle))}
            return v
        default:return []
        }
    }
    func standardPermissions(_ i:Int,_ direction:Int)->VehicleSet {
        var vehicles:VehicleSet
        switch role(i) {
        case .drive:
            vehicles = .group(.privateCar,.freightTruck,.publicBus,.taxiCab,.rideHail,.rescue,.serviceVan,.motorcycle)
            if kind != .freeway && kind != .slip && !(0..<count).contains(where:{role($0) == .nonMotor && sign($0)==direction}) {
                vehicles.insert(.group(.electricCycle))
            }
        case .railTrack:vehicles = .group(.train,.cargoRail)
        case .brtLane:vehicles = .group(.brtBus)
        case .bus:vehicles = .group(.publicBus,.brtBus,.rescue)
        case .nonMotor:vehicles = .group(.cyclist,.electricCycle)
        default:vehicles=[]
        }
        if laneControl?[i]?.allowCars==false {vehicles.subtract(.group(.privateCar,.taxiCab,.rideHail))}
        if laneControl?[i]?.allowFreight==false {vehicles.remove(.group(.freightTruck))}
        return vehicles
    }
    func rights(_ i:Int,direction:Int,orders:[SectionOrder]=[])->LaneRights {
        let matching=orders.filter{$0.sign==direction && ($0.lane==nil || $0.lane==i)}
        let policy=matching.last{$0.lane==i && $0.permissions != nil}?.permissions ??
                   matching.last{$0.lane==nil && $0.permissions != nil}?.permissions ??
                   laneControl?[i]?.permissions
        var vehicles=policy.map{$0.intersection(domain(i))} ?? standardPermissions(i,direction)
        let capable=vehicles.allows(.rescue)
        var closed=false,change=true
        for order in matching {
            vehicles.formIntersection(order.access)
            closed = closed || order.closed
            change = change && order.change
        }
        return LaneRights(allowed:closed ? []:vehicles,canDispatch:capable && !closed,closed:closed,change:change)
    }
}
struct LaneRights:Sendable {
    let allowed:VehicleSet
    let canDispatch,closed,change:Bool
}

extension Road {
    var policyBounds:[Float] {
        guard let orders else{return []}
        return Array(Set(orders.compactMap(\.span).flatMap{[$0.start,$0.end]}.filter{$0>0 && $0<1})).sorted()
    }
    /// Split intersecting orders instead of silently widening or discarding
    /// the old limits when a junction is inserted or removed later.
    mutating func setOrder(_ new:SectionOrder) {
        guard let cut=new.span else{return}
        var next=[SectionOrder]()
        func append(_ order:SectionOrder,_ start:Float,_ end:Float) {
            guard end-start>0.000001 else{return}
            var item=order
            item.span=ControlSpan(start,end);item.station=(start+end)*0.5
            next.append(item)
        }
        for old in orders ?? [] {
            guard new.lane==old.lane && new.sign==old.sign else{next.append(old);continue}
            guard let span=old.span else{if !cut.contains(old.station) {next.append(old)};continue}
            if span.end<=cut.start || span.start>=cut.end {next.append(old);continue}
            append(old,span.start,cut.start);append(old,cut.end,span.end)
        }
        if !new.redundant {next.append(new)}
        orders=next.isEmpty ? nil:next
    }
}
extension Junction {
    /// Through-only links delimit a rule on a long uninterrupted alignment.
    /// Never create a junction turn, signal reservation or median crossing.
    static func control(_ road:Road,axis:Chainage,at m:Float)->Self {
        let p=axis.point(m),t=axis.tangent(m),n=axis.normal(m),pos=axis.position(m),s=road.section
        var node=Junction(center:p)
        node.controlBoundary=true
        for sign in [-1,1] {
            let v=t*Float(sign)
            node.arms.append(Arm(road:road.id,along:sign,outward:v,pos:pos,style:s))
            for i in 0..<s.count where s.sign(i)==sign || s.reversible(i) {
                let root=p+xyz(n*s.offset(i),0),step=xyz(v,0)
                node.links.append(Connector(from:LaneEnd(road:road.id,lane:i,along:-sign),
                    to:LaneEnd(road:road.id,lane:i,along:sign),points:[root-step,root,root+step]))
            }
        }
        return node
    }
}

