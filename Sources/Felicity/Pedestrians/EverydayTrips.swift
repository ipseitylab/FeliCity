import Foundation
import simd

extension StreetGraph {
    func frontageSide(_ lot:Lot,_ point:Int)->Int {
        guard nodes.indices.contains(point) else{return 1}
        let n=nodes[point]
        return dot(lot.center-n.xyz.plane,n.normal)<0 ? -1:1
    }
    func schoolWalk(_ start:Lot,_ destination:Lot,from:Int,to:Int,town:Town,closed:Set<Int>,
                    land:Land?,pace:Float)->Journey? {
        guard var path=footpath(from,to,rules:town.rules,startSide:frontageSide(start,from),
                                endSide:frontageSide(destination,to),closures:closed) else{return nil}
        if start.wing != nil || destination.wing != nil {path.walkCampus(from:start,to:destination,pace:pace)}
        for leaving in [true,false] {
            let site=leaving ? start:destination
            guard site.kind.daySchool,let outside=leaving ? path.points.first:path.points.last else{continue}
            let size=site.footprint*0.5,layout=site.asset?.schoolSite
            let offset=layout?.core.x ?? (site.kind == .kindergarten ? -size.x*0.163:0)
            let grade=land.map{site.buildingGrade($0,on:self)+0.304} ?? outside.y
            let x=site.tangent,z=perp(x)
            let walk=site.center+x*offset
            let progress=layout==nil ? (site.kind == .kindergarten ? max(4.5,size.y*0.28):size.y*0.42):size.y-7.91
            let gate=xyz(walk+z*size.y,grade)
            let end=xyz(walk+z*progress,grade)
            // The pavement runs parallel to the frontage. Turn only after
            // reaching the gate, clear of the service ramp and driveway.
            let approach=outside+xyz(x*dot(gate.plane-outside.plane,x),0)
            var legs=[outside]
            for p in [approach,gate,end] where simd_distance(legs.last!,p)>0.084 {legs.append(p)}
            if leaving {legs.reverse()}
            let distance=legs.metres
            let link=Journey(points:legs,roads:[site.road],seconds:distance/pace,
                segments:Array(repeating:site.road,count:legs.count),guide:Itinerary(user:.pedestrian,distance:distance))
            if leaving {var out=link;out.join(path);path=out}
            else {path.join(link)}
        }
        return path
    }
}
extension Traffic {
    /// A physical walking visit uses one reservation and two independently
    /// routed walks. In a collection trip only the adult walks to school.
    mutating func streetTrip(_ r:Resident,people:Population,start:Lot,destination:Lot,
                             from a:Int,to b:Int,mode:Int,purpose:Int,meters:Float,
                             town:Town,graph g:StreetGraph,closed:Set<Int>,land:Land?,
                             progress:Float,busy:inout Set<Int>)->Bool {
        let school=purpose==2 ? destination.kind:purpose==5 ? start.kind:nil
        let dress=r.years<18 ? SchoolDress(school):.casual
        let schoolDay=dress != .casual
        let lead=StreetPerson(r,dress)
        var party=StreetParty(lead:lead)
        let picking=purpose==5 && schoolDay
        let house=picking ? destination:start
        let place=picking ? start:destination
        let home=picking ? b:a,shop=picking ? a:b
        if schoolDay && r.years<11 && house.id==r.home && meters<610 {
            if let adult=people.companions(of:r,at:house.id,excluding:busy).first(where:{$0.age>=18 && $0.age<=79}) {
                party.companion=adult
                party.journey=picking ? .collect:.dropOff
                party.stop=place.id
            } else if r.years<6 {return false}
        } else if (purpose==3 || purpose==4) && r.years>=18 && r.years<71 && start.id==r.home && meters<397 {
            let family=people.companions(of:r,at:r.home,excluding:busy)
            // The youngest child takes the central spot between adults.
            if let child=family.filter({$0.age<13}).min(by:{$0.age<$1.age}) {
                party.companion=child
                party.partner=family.first{$0.age>=18}
                if child.age<3 {party.mode = .buggy}
                party.journey = .outing;party.stop=place.id
            }
        }
        if party.isGroup {
            let pace=party.pace
            guard var out=g.schoolWalk(house,place,from:home,to:shop,town:town,closed:closed,land:land,pace:pace),
                  let back=g.schoolWalk(place,house,from:shop,to:home,town:town,closed:closed,land:land,pace:pace) else{return false}
            out.stops.insert(out.points.count-1)
            out.join(back)
            guard add(out,origin:house.id,to:house.id,kind:4,rate:pace,passenger:r.number) else{return false}
            running[running.count-1].driver?.street=party
            party.reserve(in:&busy)
            return true
        }
        if r.years<6 {return false}
        let eligible=r.years>=12 && r.years<71
        let choose=hashF(r.number &* 313 &+ 91)
        let cycle=eligible && (mode==3 || (meters>432 && choose>0.29) ||
            (schoolDay && meters>195 && choose>0.73))
        let limit:Float=schoolDay ? 1050:690
        guard meters<(cycle ? 2250:limit),mode != 2 || meters<(schoolDay ? 470:230) else{return false}
        var route:Journey?
        if cycle {
            let p=hashF(r.number &* 7187 &+ 439)
            if r.years>=16 && r.years<52 && p<0.19 {party.mode = .kickScooter}
            else if r.years>=16 && p<0.50 {party.mode = .electric}
            else {party.mode = .bicycle}
            let user:RoadUser=party.mode == .bicycle ? .cyclist:.electricCycle
            let profile=TravelProfile(user:user,driverID:r.number)
            route=g.drive(a,b,profile:profile,control:town.rules,usage:counts,wear:town.wear,closures:closed)
            if route==nil && party.mode != .electric {
                // On streets with no legal cycle track a rider keeps to
                // the footway at reduced speed and yields at crossings.
                route=g.footpath(a,b,rules:town.rules,startSide:g.frontageSide(start,a),
                                 endSide:g.frontageSide(destination,b),cycle:true,closures:closed)
            }
        }
        if route==nil {
            guard meters<limit else{return false}
            party.mode=r.years>=69 && hashF(r.number &* 8191)<(r.years>77 ? 0.78:0.37) ? .cane:.foot
            route=g.schoolWalk(start,destination,from:a,to:b,town:town,closed:closed,land:land,pace:party.pace)
        }
        guard let trip=route else{return false}
        let ride=party.mode.riding
        let pavement=ride && trip.guide?.segments.isEmpty==true
        let pace=pavement ? min(2.84,party.pace):party.pace
        guard add(trip,origin:start.id,to:destination.id,kind:ride ? 9:4,rate:pace,offset:progress,passenger:r.number) else{return false}
        running[running.count-1].driver?.street=party
        return true
    }
}
