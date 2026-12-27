import Foundation
import simd
import FelicityContracts

/// A buildable approach, separate from assigning an existing movement. The
/// knot on the far side of the junction stays fixed. BoundaryMap feathers
/// the new strip to zero at its upstream join; no extra traffic light there.
struct RightBay:Sendable,Equatable {
    let anchor:V3,arm:ArmID,range:RoadRange,style:Section

    init(_ source:Arm,_ joint:Junction,_ net:Network,_ road:Road)throws {
        guard joint.rightOutlet(source),!road.ring,road.connector==nil,
              let outer=source.passengerLanes(incoming:true).last,
              source.available(outer,true),joint.rightLaneIndex(source)==nil else{throw Violation("noRightBay")}
        let s=source.style,sign = -source.along
        guard s.count<Section.maxParts,!s.reversible(outer) else{throw Violation("noRightBay")}
        let axis=Chainage(net.design.alignment(road))
        let at=axis.closest(joint.center.plane)
        let direction=Float(source.along)
        let gaps=net.editStations(road,axis).map{($0-at)*direction}.filter{$0>0.12}
        let open=gaps.min() ?? 0
        let mouth=source.mouth.map{distance($0.center,joint.center.plane)} ?? joint.span
        guard open>mouth+43 else{throw Violation("shortRightBay")}
        let wish=mouth+85
        let length=open<wish+28 ? open:wish
        let end=clamp(at+length*direction,0,axis.length)
        range=RoadRange(road.id,at,end);anchor=joint.center;arm=source.id
        var parts=BoundaryMap.layout(s)
        let lanes=parts.indices.filter{parts[$0].kind.active}
        let index=lanes[outer]+(sign>0 ? 1:0)
        var expanded=s
        var slots=(0..<s.count).map(Optional.some)
        slots.insert(nil,at:outer+(sign>0 ? 1:0))
        expanded.remap(slots)
        parts.insert(Strip(.drive,direction:sign,width:clamp(s.widthOfLane(outer),2.85,3.5),
                           paint:parts[lanes[outer]].paint),at:index)
        expanded.parts=parts;expanded.walk=false;expanded.median=false;expanded.way = .both
        guard expanded.valid else{throw Violation("noRightBay")}
        style=expanded
    }

    func configure(_ plan:inout Plan,_ net:Network)throws {
        guard let j=net.junctions.first(where:{distance_squared($0.center,anchor)<0.04 && $0.arms.contains{$0.id==arm}}) else{
            throw Violation("staleWork")
        }
        var settings=j.settings,approach=j.entry(arm)
        approach.rightLane = .rightDedicated
        settings.modify(arm){$0=approach}
        plan.set(settings,at:j)
    }
}

extension Studio {
    func proposeRightBay(_ node:Junction,_ source:Arm) {
        guard let road=city.plan.roads.first(where:{$0.id==source.road}) else{return}
        do {
            let expansion=try RightBay(source,node,built.net,road)
            let axis=Chainage(built.net.design.alignment(road))
            changeTool(.road);changeMode(.replace)
            rightBay=expansion
            let range=expansion.range
            let start=source.along>0 ? range.to:range.from
            let end=source.along>0 ? range.from:range.to
            rangeStart=RoadMark(road:road.id,station:start,point:axis.point(start),snapped:true)
            var sketch=Draft()
            sketch.workMark=RoadMark(road:road.id,station:end,point:axis.point(end),snapped:true)
            sketch.paths=[range.line(axis)];sketch.workRanges=[range]
            sketch.survey.meters=range.length
            draftID &+= 1
            queuePreview([],sketch)
        }catch{toast(local(error))}
    }
    var rightBayReady:Bool {rightBay != nil && draft.preview != nil && draft.problem==nil && !draft.awaitingPreview && !busy}
}

