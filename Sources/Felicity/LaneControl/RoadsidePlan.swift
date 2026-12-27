import simd
import Foundation

/// Civil meshes own pavement and kerbs. Removable equipment owns its own
/// mounting points. Controls may change at any simulation tick.
struct RoadsidePlan:Sendable {
    var junctions=[Junction]()
    var gantries=[LaneGantry]()
    var limits=[SpeedMount]()
    var turnSigns=[TurnPost]()
    var guides=[AdvanceGuide]()
    var borrowPosts=[BorrowSite]()
    var borrowControls=[BorrowKey:BorrowLane]()
    mutating func bindBorrowing(_ graph:borrowing LaneTopology) {
        borrowControls.removeAll(keepingCapacity:true)
        for (key,id) in graph.borrowByKey {borrowControls[key]=graph.borrowLanes[id]}
    }
    var stops=[StopPost]()
}
struct TurnPost:Sendable {
    let position:V3,facing:V2
    let road,sign:Int
    let entry,exit:Int?
    func visible(_ rule:Control?)->Bool {
        if let entry,let flow=rule?.directed?[entry],flow != sign {return false}
        if let exit,let flow=rule?.directed?[exit],flow != -sign {return false}
        return true
    }
}

struct SpeedMount:Sendable {
    struct Lane:Sendable {
        let index:Int
        let offset:Float
        let posted:Int
        let reversible:Bool
        let base:Int
        let closed:Bool
    }
    let road:Int
    let origin:V3
    let heading:V2
    let sign:Int
    let extent:Float
    let category:RoadClass
    let lanes:[Lane]
    let explicit:Bool
    var template:Int?
    var outward:V2 {perp(heading)}
    var pole:V3 {origin+xyz(outward*extent,0)}
    var supportLength:Float {max(0.84,extent-(lanes.map(\.offset).min() ?? 0)+0.39)}
    /// The result is the actual per-lane number in km/h. Zero is a red X,
    /// used when the lane is closing or assigned to the opposite direction.
    func resolve(_ rule:Control?)->[(offset:Float,limit:Int)] {
        lanes.compactMap{lane in
            let flow=lane.reversible ? (rule?.directed?[lane.index] ?? lane.base):lane.base
            if flow != sign && flow != 0 {return nil}
            if flow==0 || lane.closed {return (lane.offset,0)}
            let k=PostedLimit.value(lane.posted,category:category,control:rule,template:template)
            return (lane.offset,k)
        }
    }
}
enum PostedLimit {
    // 0 inherits. This distinct value means no posted cap. Keep the graph
    // finite for travel-time arithmetic and always retain vehicle limits.
    static let unlimited=999
    static func validDefault(_ v:Int)->Bool {(5...350).contains(v) || v==unlimited}
    static func value(_ lane:Int,category:RoadClass?,control:Control?,template:Int?=nil)->Int {
        if lane>0 {return lane}
        return control?.postedSpeed ?? template ?? (category == .rail ? 350:category == .freeway ? 100:50)
    }
    static func configured(_ s:Section,_ orders:[SectionOrder],lane:Int,sign:Int)->Int {
        // A lane override can raise as well as lower a direction or asset limit.
        let local=orders.last{$0.sign==sign && $0.lane==lane && $0.speed>0}
        let shared=orders.last{$0.sign==sign && $0.lane==nil && $0.speed>0}
        let v=local?.speed ?? shared?.speed ?? s.laneControl?[lane]?.limit ?? 0
        if s.role(lane) == .nonMotor {return v>0 ? min(25,v):25}
        return v
    }
}

extension RoadsidePlan {
    /// Sample between actual junction mouths. A control changes the
    /// displayed number without tessellating pavement or reloading Metal.
    mutating func register(_ r:Road,net:Network) {
        let s=r.section
        guard s.kind != .rail,!r.ring,r.path.count>1 else{return}
        let fit=net.fitted(r)
        let rail=Chainage(fit)
        guard rail.length>26 else{return}
        var markers=[(at:Float,left:Float,right:Float)]()
        for key in net.byRoad[r.id] ?? [] {
            let node=net.junctions[key]
            let arms=node.arms.filter{$0.road==r.id}
            guard let a=arms.first else{continue}
            let i=clamp(Int(a.pos),0,fit.count-2)
            let at=rail.station(i,clamp(a.pos-Float(i),0,1))
            let lo=arms.first(where:{$0.along<0})?.mouth?.reach ?? (node.ramp ? 46:0)
            let hi=arms.first(where:{$0.along>0})?.mouth?.reach ?? (node.ramp ? 46:0)
            markers.append((at,lo,hi))
        }
        for gate in r.openings ?? [] {
            if gate.borrow != nil,let site=net.borrowSite(road:r.id,cut:gate.id) {borrowPosts.append(site)}
            markers.append((gate.station,gate.width/2,gate.width/2))
            for side in [-1,1] where gate.allows(side) {
                let m=gate.station-Float(side)*(gate.width/2+1.82)
                let edges=s.middleEdges ?? .zero
                let z=edges.y-edges.x>0.72 ? (edges.x+edges.y)/2:Float(side)*(s.half+0.26)
                let p=rail.point(m)+xyz(rail.normal(m)*z,0)
                guard let cut=Junction.atDivider(r,axis:rail,opening:gate,terminal:nil),
                      let turn=cut.links.first(where:{cut.turn($0) == .turnAround}) else{continue}
                turnSigns.append(TurnPost(position:p,facing:-rail.tangent(m)*Float(side),road:r.id,sign:side,
                                          entry:s.reversible(turn.from.lane) ? turn.from.lane:nil,
                                          exit:s.reversible(turn.to.lane) ? turn.to.lane:nil))
            }
        }
        for bound in r.policyBounds {
            let d=bound*rail.length
            if !markers.contains(where:{abs($0.at-d)<0.16}) {markers.append((d,0.1,0.1))}
        }
        markers.sort{$0.at<$1.at}
        if markers.first?.at ?? 1>0.05 {markers.insert((0,0,0),at:0)}
        if markers.last?.at ?? 0<rail.length-0.05 {markers.append((rail.length,0,0))}
        for (a,b) in zip(markers,markers.dropFirst()) {
            let lo=a.at+a.right,hi=b.at-b.left
            let room=hi-lo
            if room<13 {continue}
            let orders=(r.orders ?? []).filter{$0.inside(a.at,b.at,rail.length)}
            for sign in [-1,1] {
                var entries=[SpeedMount.Lane]()
                for k in 0..<s.count {
                    guard s.role(k) == .drive || s.role(k).busway,s.sign(k)==sign,!s.reversible(k) else{continue}
                    let closed=s.rights(k,direction:sign,orders:orders).allowed.isEmpty
                    let v=PostedLimit.configured(s,orders,lane:k,sign:sign)
                    entries.append(.init(index:k,offset:s.offset(k)*Float(sign),posted:v,reversible:s.reversible(k),base:s.sign(k),closed:closed))
                }
                guard !entries.isEmpty else{continue}
                let custom=entries.contains{$0.posted>0 || $0.closed}
                if !custom && room<35 {continue}
                let spacing:Float=s.kind == .freeway ? 515:314
                let limit=Int(ceil(room/spacing))
                let reach=s.kind == .slip ? min(65,room*0.45):min(room*0.32,s.kind == .freeway ? 44:19)
                let sidewalk=s.sidewalk(sign)
                let edge=s.half-max(0,sidewalk)+min(0.51,max(0.24,sidewalk*0.33))
                for i in 0..<limit {
                    let run=reach+(room/Float(limit))*Float(i)
                    let d=sign>0 ? lo+run:hi-run
                    guard d>lo+2,d<hi-2 else{continue}
                    let pos=rail.point(d)
                    let facing=rail.tangent(d)*Float(sign)
                    limits.append(SpeedMount(road:r.id,origin:pos,heading:facing,sign:sign,extent:edge,
                                             category:s.kind,lanes:entries,explicit:custom,template:net.speedDefaults?[s.kind]))
                }
            }
        }
        advanceSigns(r,rail,net)
    }
}

extension Section {
    /// Anchor permanent lights to the built cross-section. A lane changing
    /// direction never moves a kerb or creates a new central reservation.
    var lampFooting:(offset:Float,double:Bool) {
        if custom {
            if let edges=middleEdges,let median=layout.first(where:{
                $0.strip.kind == .green && $0.left>=edges.x-0.01 && $0.right<=edges.y+0.01 && $0.strip.width>=0.72
            }) {return (median.center,true)}
            if let last=parts?.last,last.kind.active {return (half+0.26,false)}
        }else if divide>0 {return (0,true)}
        return (half-0.28,false)
    }
}
