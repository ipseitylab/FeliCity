import simd
import Foundation
import FelicityContracts

/// Offsets are relative to the painted stop bar, not the centre of a junction.
/// The road's horizontal chainage remains the canonical save representation.
struct OpeningReference:Sendable {
    let stop:Float
    let sign:Int
    func station(before d:Float)->Float {stop-d*Float(sign)}
    func distance(to m:Float)->Float {(stop-m)*Float(sign)}
    init?(_ node:Junction,_ arm:ArmID,axis:Chainage) {
        guard let mouth=node.arms.first(where:{$0.id==arm})?.mouth else{return nil}
        sign = -arm.along
        stop=axis.closest(mouth.stop)-Float(sign)*(0.36+(node.entry(arm).stopOffset ?? 0))
    }
}

struct BorrowSite:Sendable {
    let junction:Int,road:Int,cut:Int,sign:Int,lane:Int,opposing:Int
    let origin:V3,forward:V2,shift:V2,mast:V3
    let length:Float,transition:Float
    /// Only needed when the approach has no ordinary inner left turn.
    /// The civil lane arrows and their explicit destinations remain untouched.
    let dedicatedExits:[LaneEnd]
    var required:Bool {!dedicatedExits.isEmpty}
    // Keep the driver's stop position upstream of the pre-signal even when
    // the opening is considerably wider than the lane-change envelope.
    var stopLead:Float {max(transition*0.5,dot((origin-mast).plane,forward)+2.2)}
    var arm:ArmID {ArmID(road:road,along:-sign)}
    var capacity:Int {clamp(Int((length-transition*0.5-4)/7),1,6)}
    func contains(_ position:V3,margin:Float)->Bool {
        let offset=(position-origin).plane-shift
        let along=dot(offset,forward)
        return abs(position.y-origin.y)<6 && along >= -transition*0.5-margin && along<=length+margin &&
               abs(dot(offset,perp(forward)))<1.83
    }
    func available(_ node:Junction,rules:[Int:Control])->Bool {
        guard let section=node.arms.first(where:{$0.id==arm})?.style else{return false}
        let rule=rules[road]
        guard section.flow(lane,rule:rule)==sign,section.flow(opposing,rule:rule) == -sign else{return false}
        // Leave a normal opposing lane available while the inner lane is lent.
        guard section.laneControl?.values.contains(where:{$0.tidal != nil})==true else{return true}
        var inbound=0,outbound=0
        for i in 0..<section.count where section.role(i) == .drive {
            let flow=section.flow(i,rule:rule)
            if flow==sign {inbound+=1}
            if flow == -sign {outbound+=1}
        }
        return inbound>=2 && outbound>=2
    }
    func protected(_ stage:SignalPhase)->Bool {
        stage.heads.contains{$0.arm==arm && $0.green.permits(.leftTurn)} &&
        !stage.heads.contains{$0.walk || $0.green.permits(.through)}
    }
    func supported(_ node:Junction,by program:SignalProgram?)->Bool {
        guard let program,program.protectsJunction(node) else{return false}
        return program.phases.contains(where:protected)
    }
    func admission(_ node:Junction,rules:[Int:Control],time:Double,clock:DetectorClock?)->SignalAspect {
        guard available(node,rules:rules),let p=node.program(rules),p.protectsJunction(node) else{return .red}
        let phase=p.position(at:time,clock:clock)
        guard phase.color == .green else{return .red}
        let current=p.phases[phase.phase],next=p.phases[(phase.phase+1)%p.phases.count]
        let travel=length/6+2+(required ? (stopLead-transition*0.5)/5.4:0)
        if protected(current),phase.remaining-Float(current.amber+current.clearance)>travel {return .green}
        if protected(next),phase.remaining<=min(18,travel+6),phase.remaining>2 {return .green}
        return .red
    }
}

extension Road {
    func borrowSite(_ gate:MedianOpening,net:Network,axis:Chainage)->BorrowSite? {
        guard let sign=gate.borrow,sign==1 || sign == -1,gate.width>=MedianOpening.minimumBorrowWidth,
              section.twoWayRoad,section.kind != .freeway,section.kind != .slip,
              section.medianLanes(sign).count>=2,section.medianLanes(-sign).count>=2,
              let lane=section.medianLanes(sign).first,let other=section.medianLanes(-sign).first,
              section.widthOfLane(other)>=2.7,gate.sign==sign else{return nil}
        let arm=ArmID(road:id,along:-sign)
        var nearest:(Int,Float)?
        for index in net.byRoad[id] ?? [] {
            let node=net.junctions[index]
            let delta=(axis.closest(node.center.plane)-gate.station)*Float(sign)
            if delta>0,delta<(nearest?.1 ?? .infinity) {nearest=(index,delta)}
        }
        guard let index=nearest?.0 else{return nil}
        let node=net.junctions[index]
        guard node.paved,!node.isCircle,!node.ramp,
              let ref=OpeningReference(node,arm,axis:axis),
              let source=node.arms.first(where:{$0.id==arm}) else{return nil}
        let ordinary=node.links.contains { link in
            link.from==arm.end(lane) && node.turn(link) == .leftTurn &&
            node.arms.contains{$0.id==link.to.arm && !$0.style.role(link.to.lane).cycleFacility}
        }
        var exits=[LaneEnd]()
        if !ordinary {
            for dst in node.arms where Maneuver(source:source,destination:dst) == .leftTurn {
                if let inner=dst.style.medianLanes(dst.along).first {exits.append(dst.id.end(inner))}
            }
            guard !exits.isEmpty else{return nil}
        }
        let length=ref.distance(to:gate.station)
        let tangent=axis.tangent(gate.station)*Float(sign)
        let delta=section.offset(other)-section.offset(lane)
        let transition=min(gate.width-2,max(16,abs(delta)*3.4))
        guard transition>=abs(delta)*2.1,length>=transition*0.5+11,length<=125,
              !(openings ?? []).contains(where:{$0.id != gate.id && ref.distance(to:$0.station)>0 && ref.distance(to:$0.station)<length}) else{return nil}
        let p=axis.point(gate.station)
        for k in 1...8 {
            let t=gate.station+Float(k)*length*Float(sign)/8
            guard dot(axis.tangent(t)*Float(sign),tangent)>0.985,abs(axis.point(t).y-p.y)<5 else{return nil}
        }
        let n=axis.normal(gate.station)
        // Put the post on the divider, outside the full physical opening.
        // On streets without a raised median use the near-side kerb.
        let root=gate.station-Float(sign)*(gate.width*0.5+3.5)
        let edges=section.middleEdges ?? .zero
        let lateral=edges.y-edges.x>0.72 ? (edges.x+edges.y)/2:Float(sign)*(section.half+0.26)
        let mast=axis.point(root)+xyz(axis.normal(root)*lateral,0.105)
        return BorrowSite(junction:index,road:id,cut:gate.id,sign:sign,lane:lane,opposing:other,
                          origin:p+xyz(n*section.offset(lane),0.115),forward:tangent,shift:n*delta,mast:mast,
                          length:length,transition:transition,dedicatedExits:exits)
    }
    func validateBorrowing(_ additions:[MedianOpening],net:Network)throws {
        guard additions.contains(where:{$0.borrow != nil}) else{return}
        let axis=Chainage(net.fitted(self))
        var copy=self;copy.openings=additions
        for gate in additions where gate.borrow != nil {
            guard copy.borrowSite(gate,net:net,axis:axis) != nil else{throw Violation("borrowInvalid")}
        }
    }
}
