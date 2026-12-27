import Foundation
import simd

extension PropertyDrive {
    init?(_ lot:Lot,along g:StreetGraph,land:Land?) {
        guard lot.kind != .offshoreBuoy,lot.inService,!lot.damaged,let k=g.address(lot),
              let style=g.styles[lot.road],style.kind != .rail && style.kind != .freeway else{return nil}
        let kerb=g.nodes[k].xyz
        var copy=lot
        // Legacy blank parcels could be saved with the frontage reversed.
        if copy.edition==nil && dot(perp(copy.tangent),kerb.plane-copy.center)<0 {copy.tangent = -copy.tangent}
        self.init(copy,ground:land.map{copy.buildingGrade($0,on:g)} ?? kerb.y-0.21)
    }
}
extension Journey {
    /// A through drop-off lane at the entrance or an in-and-out call at
    /// the service door. The dispatcher's single logical visit corresponds
    /// to one physical waiting point even on a multi-address delivery.
    mutating func call(_ next:Journey,at lot:Lot,model:VehicleModel,along graph:StreetGraph,land:Land?) {
        guard points.count>1,next.points.count>1,let a=points.last,let b=next.points.first else{return}
        guard let drive=PropertyDrive(lot,along:graph,land:land),!drive.layout.isGarage,
              (drive.approach != nil || distance(a.plane,lot.center)<110 && distance(b.plane,lot.center)<110) else{
            unload(next,at:lot,small:model.long<5.4);return
        }
        let arrival=unit((a-points[points.count-2]).plane),outgoing=unit((next.points[1]-b).plane)
        let site=drive.layout,forward=drive.outward
        // A short residential ramp has no space to back and then turn a
        // full-length trailer. A delivery must stay parallel to the legal
        // frontage lane unless the lot provides a through lane or a dock.
        // Keep its physical stop and return leg in both cases.
        let through=site.through && site.w*1.4>model.long+3.1
        let apron=drive.project([site.aisle,site.grade,site.portal])
        let depth=abs(dot(b.plane-apron.plane,drive.outward))
        let longVehicle=model.group == .largeTrucks && !through && drive.approach==nil
        if longVehicle && site.kind != .warehouse &&
           (model == .tractorTrailer || depth<model.long+3.52) {
            unload(next,at:lot,small:false)
            return
        }
        var road=DriveTrail(drive,at:a)
        let incoming=road.enterGrounds(arrival)
        if through {
            let side:Float=dot(incoming,drive.axis)>=0 ? 1:-1
            let span=min(0.451*site.w,max(2.25,site.exitX-3.27))
            let x=span*side
            let height=site.grade+0.024
            let z=site.pathZ
            let enter=drive.project([-site.exitX*side,height,site.d])
            let inward=unit(drive.axis*(side*0.33)-forward)
            if drive.approach==nil {
                road.curve(enter,incoming,inward,reach:6.4)
                road.curve(drive.project([-x,height,z]),inward,drive.axis*side,reach:3.17)
            }else{road.curve(drive.project([-x,height,z]),incoming,drive.axis*side,reach:5.5)}
            road.line([0,height,z]);road.stops.insert(road.points.count-1)
            road.line([x,height,z])
            if drive.approach==nil {
                let throat=unit(drive.axis*(side*0.33)+forward)
                road.curve(drive.project([site.exitX*side,height,site.d]),drive.axis*side,throat,reach:3.17)
                road.leaveGrounds(b,from:throat,to:outgoing,reach:6.4)
            }else{road.leaveGrounds(b,from:drive.axis*side,to:outgoing,reach:5.5)}
        }else{
            let stop=V3(site.aisle,site.grade,site.portal+min(model.long*0.5+0.37,site.d-site.portal-0.46))
            let mouth=drive.project([site.mouthX,site.grade,site.d+0.08])
            // Pull past the entrance for dock loading, back in square to
            // the freight door, unload, then leave cab first.
            if model.long>=7.3 && site.kind == .warehouse {
                let previous=road.points.last ?? a
                let along=dot(mouth.plane-previous.plane,incoming)
                let past=max(2.14,along+min(model.long*0.68,site.w*0.76))
                road.put(previous+xyz(incoming*past,0))
                road.reverseStart=road.metres
                road.curve(mouth,-incoming,-forward)
                // Set back far enough that the cab can wait fully behind
                // the live lane even when a short dock also serves a semi.
                let setback=max(0,model.long*0.5+3.37-depth)
                let dock=max(-site.d+model.long*0.5+0.22,site.portal+0.13-setback)
                road.line([site.aisle,site.grade,dock])
                road.reverseEnd=road.metres
                road.stops.insert(road.points.count-1)
                road.put(mouth)
            }else{
                let toward=unit(-forward-drive.axis*(site.skew/max(1,site.d-site.portal)))
                road.curve(mouth,incoming,toward)
                road.line(stop)
                road.stops.insert(road.points.count-1)
                road.reverseStart=road.metres
                let x=site.mouthX-dot(outgoing,drive.axis)*min(1.35,site.gateWidth*0.27)
                let retreat=drive.project([x,site.grade,site.d+min(2.8,model.long*0.42)])
                let facing=unit(outgoing*0.46-forward)
                road.curve(retreat,forward,-facing)
                road.reverseEnd=road.metres
                road.leaveGrounds(b,from:facing,to:outgoing,reach:3.69)
            }
            if road.points.last != b {road.leaveGrounds(b,from:forward,to:outgoing)}
        }
        guard let leg=road.leg(guide?.user ?? .serviceVan,limit:model.long>7 ? 2.85:3.31),
              leg.stops.count==1 else{unload(next,at:lot,small:model.long<5.4);return}
        join(leg);join(next)
    }

    /// The same gate is used when the vehicle begins and ends a shift.
    /// Below-grade staging is occluded by the envelope between calls.
    mutating func based(at lot:Lot,along graph:StreetGraph,land:Land?) {
        guard let gate=PropertyDrive(lot,along:graph,land:land),
              !gate.layout.visibleParking,gate.layout.kind != .patio else{return}
        leave(gate,slot:0);enter(gate,slot:0)
    }
}
