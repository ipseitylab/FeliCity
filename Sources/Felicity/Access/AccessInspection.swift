import Foundation
import MetalKit
import simd
import FelicityContracts

@MainActor enum AccessInspection {
    static func sample()throws->City {
        var city=try City.start(sample:false)
        city.town=Town(sandbox:true)
        city.town.environment.solarClock=false
        var style=Section.preset(.street)
        style.trees=false
        try city.plan.make(.straight,[[-543,-52],[-98,-52]],style,city.land)
        let net=try Network(city.plan,land:city.land),g=StreetGraph(city.plan,net)
        let sites:[(Float,Use,BuildingEdition)]=[
            (-403,.apartment,.district),(-348,.garage,.local),(-309,.garage,.district),(-267,.garage,.regional),
            (-218,.hospital,.regional),(-156,.postHub,.regional),(-488,.cottage,.district)]
        for (x,k,e) in sites {
            try city.town.zone([x,-70],as:k,in:0,net:net,streets:g,land:city.land,instant:true,edition:e)
        }
        return city
    }
    static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        var town=try sample()
        let built=try BuiltWorld(town),g=built.streets
        let lots=town.town.lots
        let index=ParkingIndex(graph:g,town:town.town,land:town.land)
        func bank(_ i:Int)throws->ParkingBank {
            guard let k=index.byLot[lots[i].id] else{throw Violation("parking bank \(i)")}
            return index.sites[k]
        }
        func view(_ i:Int,_ yaw:Float,_ angle:Float,_ range:Float,_ offset:V3 = .zero)->Camera {
            let drive=PropertyDrive(lots[i],ground:lots[i].buildingGrade(town.land,on:g))
            return Camera(focus:drive.project(offset),yaw:yaw,pitch:angle,range:range)
        }
        let street=try bank(0),flat=try bank(1),deck=try bank(2)
        for (key,places) in [(flat,[1,3,4,6,7,9,10,11]),(deck,[3,9,14,19,21,26,29,31,33,35,37,39,40,43,47])] {
            for i in places {
                let seat=key.book(i,to:key.lot,privateAccess:false)
                let model=VehicleModel.owner(i*467+1234)
                let color=model.rgb(i,paint:.privateUse)
                town.traffic.parked[seat.key]=Parking(pose:V4(seat.position,seat.facing.x),
                   attitude:V4(seat.facing.y,Float(color),0,seat.crossFall ?? 0),road:1,release:town.town.hour+24,
                   model:model,hidden:seat.hide)
            }
        }
        try lens.take("forecourt",town,built,view(0,-0.34,0.249,27,[0,3.48,8.4]))
        try lens.take("cottage",town,built,view(6,0.32,0.332,26,[0,3.08,4.1]))
        try lens.take("basement",town,built,view(3,-0.56,0.57,38,[0,1.92,1.34]))
        try lens.take("deck",town,built,view(2,-0.68,0.68,36,[0,7,0]))
        let original=town
        // Open at the approach, with two real households, separate permits
        // and complete trips. The player can rewind by reopening the sample.
        var demo=town
        demo.town.nameKey="parkingDemo"
        for use in [Use.power,.waterworks,.treatment] {
            var connected=false
            for x:Float in [-501,-452,-149,-208,-258,-408,-365,-300] {
                do {
                    try demo.town.zone([x,-29],as:use,in:0,net:built.net,streets:g,land:demo.land,instant:true,
                                       edition:use == .waterworks ? .local:.district)
                    connected=true;break
                }catch{continue}
            }
            guard connected else{throw Violation("garage utilities \(use.rawValue)")}
        }
        demo.town.lots[0].residents=min(32,lots[0].housing)
        demo.town.reconcile();demo.town.connect(g);demo.reconcilePeople(g)
        let drivers=demo.people.filter{(demo.people.card($0.number)?.homeBay ?? 0)>0}
        guard drivers.count>=2 else{throw Violation("garage drivers")}
        for (k,garage) in [flat,deck].enumerated() {
            let seat=garage.book(k==0 ? 8:45,to:garage.lot,privateAccess:false)
            guard var trip=g.drive(street.at,garage.at,profile:TravelProfile(user:.privateCar)),
                  let home=street.drive,let target=garage.drive else{throw Violation("garage route")}
            trip.leave(home,slot:0);trip.enter(target,slot:k==0 ? 8:45)
            let first=demo.traffic.nextVehicle ?? 0
            guard demo.traffic.add(trip,origin:street.lot,to:garage.lot,kind:0,rate:11,color:k==0 ? 0xa52821:0x14898f,
                    passenger:drivers[k].number,booking:seat,model:k==0 ? .swiftback:.cirrus,look:.privateUse)
                else{throw Violation("garage entry")}
            demo.holdPassengers(since:first)
            if k==0 {
                for _ in 0..<320 {
                    guard let m=demo.traffic.running.first else{throw Violation("garage reservation")}
                    if m.length-m.distance<39 {break}
                    demo.tickTraffic(0.1,g)
                }
            }
        }
        demo.rig.camera=view(1,-0.21,0.91,41,[0,0,7.1])
        demo.rig.marks=[demo.rig.camera,view(2,-0.68,0.64,39,[0,6,3.4]),
                        view(2,0.16,1.04,28,[0,11.6,0]),view(3,-0.39,0.53,39,[0,2,2]),
                        view(4,0.33,0.43,46,[0,4.1,11]),view(5,-0.46,0.43,38,[0,4,5])]
        let scene=lens.root.appendingPathComponent("Courtyard.fel")
        try WorldFile.write(demo,to:scene)
        var repeatDrive=try WorldFile.read(scene)
        repeatDrive.reconcilePeople(g)
        guard repeatDrive.traffic.running.count==2,repeatDrive.people.validReservations else{throw Violation("two reservations \(repeatDrive.traffic.running.count) \(repeatDrive.people.validReservations)")}
        lens.revision+=1
        try lens.take("arrival",repeatDrive,try BuiltWorld(repeatDrive),demo.rig.camera)
        var arrived=Set<Int>()
        let visits=[flat.base+8,deck.base+45]
        for h in 1...84 {
            try repeatDrive.advanceClock(g,stepSeconds:1.5,network:built.net)
            for (j,key) in visits.enumerated() where repeatDrive.traffic.parked[key]?.owner==drivers[j].number {
                if arrived.insert(key).inserted {
                    print("Arrival • +\(h) h • reserved bay \(key) • owner \(drivers[j].number)")
                }
            }
            if arrived.count==2 {break}
        }
        if arrived.count != 2 {
            print("Current permits \(repeatDrive.traffic.garages.tickets), clock \(repeatDrive.traffic.simulationTime)")
            for k in 0..<2 {
                let id=drivers[k].number
                let trip=repeatDrive.traffic.running.first{$0.driver?.passengerID==id}
                print("Actor \(id) • \(repeatDrive.people.card(id)?.parked ?? -1), left \(trip.map{$0.length-$0.distance} ?? -1)")
            }
            throw Violation("garage demo")
        }
        print("Courtyard • both resident vehicles arrived at the reserved stalls")
        lens.revision+=1
        for (i,garage,slot) in [(1,flat,8),(2,deck,45)] {
            town=original
            let seat=garage.book(slot,to:garage.lot,privateAccess:false)
            guard var trip=g.drive(street.at,garage.at,profile:TravelProfile(user:.privateCar)),
                  let drive=garage.drive,let home=street.drive else{throw Violation("route")}
            trip.leave(home,slot:0);trip.enter(drive,slot:slot)
            guard town.traffic.add(trip,origin:street.lot,to:garage.lot,kind:0,rate:11,color:0x9e251d,passenger:1,
                          booking:seat,model:.swiftback,look:.privateUse) else{throw Violation("trip")}
            var shown=false
            for _ in 0..<1300 {
                guard let v=town.traffic.running.first else{break}
                let left=v.length-v.distance
                if !shown && v.onSite?.lot==garage.lot && left<(i==1 ? 6.35:15.3) {
                    try lens.take(i==1 ? "pullin":"helical",town,built,i==1 ? view(1,-0.39,0.92,24):view(2,0.17,0.89,23,[0,11.74,0]))
                    let file=lens.root.appendingPathComponent("arriving-\(i).fel")
                    try WorldFile.write(town,to:file)
                    let reopened=try WorldFile.read(file)
                    guard reopened.traffic.running.first?.guide==v.guide else{throw Violation("resume access")}
                    town=reopened
                    shown=true
                }
                town.tickTraffic(0.1,g)
            }
            guard shown,town.traffic.parked[seat.key]?.pose.xyz3==seat.position,town.traffic.garages.tickets==1 else{throw Violation("park")}
            if i==1 {
                try lens.take("stalls",town,built,view(1,-0.391,0.72,24))
                guard var leave=g.drive(garage.at,street.at,profile:TravelProfile(user:.privateCar)) else{throw Violation("egress")}
                leave.leave(drive,slot:slot);leave.enter(home,slot:0)
                town.traffic.parked[seat.key]=nil;town.traffic.parkingLedger?.owners=[:]
                guard town.traffic.add(leave,origin:garage.lot,to:street.lot,kind:0,rate:11,color:0x9e251d,
                                      model:.swiftback,look:.privateUse) else{throw Violation("leave")}
                for _ in 0..<29 {town.tickTraffic(0.1,g)}
                guard town.traffic.running.first?.reversing==true else{throw Violation("backing")}
                try lens.take("backing",town,built,view(1,-0.39,0.92,24))
            }
            print("Bay \(seat.key) • occupancy, trip continuity, single fee OK")
        }
        town=original
        guard let a=g.address(lots[5]),let b=g.address(lots[4]),
              var service=g.drive(a,b,profile:TravelProfile(user:.rescue)),
              let back=g.drive(b,a,profile:TravelProfile(user:.rescue)) else{throw Violation("service")}
        service.call(back,at:lots[4],model:.ambulance,along:g,land:town.land)
        service.based(at:lots[5],along:g,land:town.land)
        guard town.traffic.add(service,origin:lots[5].id,to:lots[4].id,kind:0,rate:13,service:1,
                              model:.ambulance,look:.healthService) else{throw Violation("clinic")}
        for _ in 0..<850 where town.traffic.running.first?.driver?.stopIndex==0 {
            town.tickTraffic(0.1,g)
        }
        guard let v=town.traffic.running.first,Plot(lots[4]).contains(v.position.plane) else{throw Violation("dropoff")}
        try lens.take("emergency",town,built,view(4,0.331,0.24,24,[0,3.56,14]))
        try lens.take("dock",town,built,view(5,-0.466,0.375,36,[0,4.26,6]))
    }
}
