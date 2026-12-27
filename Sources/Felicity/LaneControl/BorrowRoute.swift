import Foundation
import simd

extension BorrowSite {
    func vehicleLength(_ profile:borrowing TravelProfile)->Float {
        profile.stock?.long ?? (profile.user.isBus ? 11.7:profile.user == .freightTruck ? 7.3:4.64)
    }
    func canReach(from lane:DrivingLane,via feeder:DrivingLane,meters:Float,profile:borrowing TravelProfile)->Bool {
        let approach=meters-stopLead
        guard approach>vehicleLength(profile)*0.5+1 else{return false}
        return lane.number==feeder.number || approach>=6+abs(lane.offset-feeder.offset)*4.4
    }
}

extension LaneTopology {
    func allowsBorrowing(_ inlet:Int,_ profile:borrowing TravelProfile,_ rules:borrowing [Int:Control])->Bool {
        guard let loan=borrowLanes[inlet],!profile.avoidLanes.contains(loan.opposite),
              !profile.avoidLanes.contains(loan.feeder),
              lanes[loan.opposite].allowed.allows(profile.user) else{return false}
        let site=loan.site,node=junctions[site.junction].node
        return site.length>site.transition*0.5+site.vehicleLength(profile)+6 &&
               site.available(node,rules:rules) && site.supported(node,by:node.program(rules))
    }

    /// Bind a single-entry, left-exit-only strand to two existing crossings.
    /// The ordinary road graph, pavement markings and lane editor never see
    /// these extra movements. BorrowRun supplies the lateral displacement on
    /// the feeder trace, just as for an optional excursion.
    mutating func addBorrowRoute(_ site:BorrowSite,inlet:Int,inbound:[Exit:Int],outbound:[Exit:Int])->Int? {
        let j=site.junction,source=site.arm.end(site.lane)
        let lent=site.arm.end(site.opposing)
        let node=junctions[j].node
        guard let a=inbound[Exit(j,source)],let b=outbound[Exit(j,lent)],
              let before=inbound[Exit(inlet,source)],!lanes[a].sealed,!lanes[b].sealed,
              lanes[a].corridor==lanes[b].corridor,runs[lanes[a].corridor].endNode(-site.sign)==inlet,
              let arm=node.arms.first(where:{$0.id==site.arm}),
              var entry=junctions[inlet].node.links.first(where:{$0.from==source && $0.to.along==site.sign}) else{return nil}
        let exits=site.dedicatedExits.compactMap { end -> (LaneEnd,Arm,Int)? in
            guard let dest=outbound[Exit(j,end)],let dst=node.arms.first(where:{$0.id==end.arm}) else{return nil}
            return (end,dst,dest)
        }
        guard !exits.isEmpty else{return nil}
        var lane=lanes[a]
        lane.loanInlet=inlet
        lane.change=false
        lane.allowed.formIntersection(lanes[b].allowed)
        lane.allowed.formIntersection(.group(.privateCar,.publicBus,.freightTruck,.rescue,.taxiCab,.rideHail,.serviceVan,.motorcycle))
        guard !lane.allowed.isEmpty else{return nil}
        let id=lanes.count
        lanes.append(lane)
        turnsFrom.append([])
        entry.to.lane=site.opposing
        appendBorrowTurn(entry,at:inlet,from:before,to:id,kind:.through)
        for (end,dst,target) in exits {
            let points=JunctionBuilder.path(node,arm,site.lane,dst,end.lane,.leftTurn)
            let link=Connector(from:lent,to:end,points:points)
            appendBorrowTurn(link,at:j,from:id,to:target,kind:.leftTurn)
        }
        return id
    }

    private mutating func appendBorrowTurn(_ link:Connector,at j:Int,from src:Int,to dst:Int,kind:Maneuver) {
        let local=junctions[j].node.links.count
        junctions[j].node.links.append(link)
        let crossing=junctions[j]
        let tape=ReservationPath(link.points,center:crossing.centerPlane,factor:crossing.rasterScale)
        let allowed=lanes[src].allowed.intersection(lanes[dst].allowed)
        turnsFrom[src].append(turns.count)
        junctions[j].turns.append(turns.count)
        turns.append(RoadTurn(junction:j,local:local,src:src,dst:dst,turn:kind,allowed:allowed,
                              length:crossing.isPaved ? tape.metres:0,mask:tape.cells))
    }
}
