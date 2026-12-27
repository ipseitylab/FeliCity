import Foundation
import MetalKit
import FelicityContracts
import simd

/// One block exercised at pedestrian, traffic and roof scales. Keep the
/// geometry, camera and occupants fixed for comparisons between lighting
/// conditions. All placements go through the player's normal tools.
@MainActor enum MaterialInspection {
    static func block() throws -> City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true)
        var street=Section.preset(.street)
        street.customize()
        street.parts=[Strip(.sidewalk,width:4.1),Strip(.parking,direction:-1),
                      Strip(.drive,direction:-1),Strip(.drive),Strip(.parking),Strip(.sidewalk,width:4.1)]
        street.trees=true
        for z:Float in [-52,-155,61] {
            try c.plan.make(.straight,[[-548,z],[-109,z]],street,c.land)
        }
        for x:Float in [-510,-366,-185] {
            try c.plan.make(.straight,[[x,-205],[x,113]],.preset(.avenue),c.land)
        }
        let net=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,net)
        let pattern:[Use]=[.mixed,.retail,.apartment,.rowhouse,.office,.apartment,.retail,.mixed,.hotel,.department]
        for (k,z) in [Float(-52),-155,61].enumerated() {
            for side:Float in [-1,1] {
                for (i,x) in [Float(-469),-432,-402,-324,-294,-261,-226,-149].enumerated() {
                    let use=pattern[(3*k+i+(side>0 ? 4:0))%pattern.count]
                    let target=V2(x,z+side*18)
                    for edition:BuildingEdition in [.district,.local] {
                        do {
                            try c.town.zone(target,as:use,in:0,net:net,streets:g,land:c.land,instant:true,edition:edition)
                            break
                        }catch let issue as Violation {
                            if edition == .local {print("Unused parcel \(x), \(target.y) · \(issue)")}
                        }
                    }
                }
            }
        }
        guard c.town.lots.count>=25 else{throw Violation("incomplete street")}
        c.town.hour=152*24+14
        c.town.environment.solarClock=false
        let spaces=ParkingIndex(graph:g,town:c.town,land:c.land)
        for (i,bank) in spaces.sites.enumerated() where bank.lot==0 && (i+1)%4 != 0 {
            let model=VehicleModel.owner(i*183+741)
            let paint=model.rgb(8*i+1,paint:.privateUse)
            let seat=bank.book(0,to:0,privateAccess:false)
            c.traffic.parked[seat.key]=Parking(pose:V4(seat.position,seat.facing.x),
                attitude:V4(seat.facing.y,Float(paint),seat.grade ?? 0,seat.crossFall ?? 0),
                road:seat.road,release:c.town.hour+17,model:model)
        }
        guard let a=g.closest([-532,-52]),let b=g.closest([-124,-52]) else{throw Violation("street")}
        for (x,y) in [(a,b),(b,a)] {
            guard let road=g.route(x,y),let walk=g.footpath(x,y,rules:[:],startSide:-1,endSide:-1)
            else{throw Violation("journey")}
            for i in 0..<13 {
                let id=c.traffic.running.count+4
                let car=VehicleModel.owner(429*id+18)
                c.traffic.add(road,origin:1,to:2,kind:0,rate:10.6,color:car.rgb(id,paint:.privateUse),
                              offset:0.038+Float(i)*0.076,model:car)
                for j in 0...2 {
                    let t=0.018+Float(i)*0.075+Float(j*j)*0.008
                    c.traffic.add(walk,origin:1,to:2,kind:4,rate:1.36,offset:t,passenger:id+j)
                }
            }
        }
        print("Block · \(c.town.lots.count) buildings · \(c.traffic.parked.count) parked")
        return c
    }

    static func run(_ device:MTLDevice,args:[String]) throws {
        let lens=try FieldCamera(device,args,width:2304,height:1440)
        var c=try block()
        let world=try BuiltWorld(c)
        if lens.keys.isEmpty || lens.keys.contains(where:{$0.hasPrefix("parking-")}) {
            try parking(c,world,lens)
        }
        guard let hit=c.plan.nearest([-292,-52]),let bay=c.traffic.parked.sorted(by:{$0.key<$1.key}).first(where:{
            distance($0.value.pose.xyz3.plane,[-287,-56])<9
        })?.value else{throw Violation("missing parking")}
        let street=Camera(focus:hit.point+V3(0,3,-1.3),yaw:1.29,pitch:0.337,range:47,fov:40)
        let close=Camera(focus:bay.pose.xyz3+V3(0,0.86,0),yaw:0.96,pitch:0.21,range:7.6,fov:36)
        let walk=Camera(focus:hit.point+V3(0,1.92,-5.8),yaw:1.56,pitch:0.026,range:0,fov:62)
        let window=Camera(focus:hit.point+V3(0,7.6,-14),yaw:0.28,pitch:0.097,range:14,fov:47)
        let roof=Camera(focus:hit.point+V3(0,6,0),yaw:0.9,pitch:0.81,range:155)
        for (name,pose) in [("street",street),("paint",close),("eye",walk),("glass",window),("roof",roof)] {
            try lens.take(name,c,world,pose,sun:2.36)
        }
        for (name,use,elevation,zoom,pitch) in [
            ("store",Use.retail,Float(2.46),Float(11.53),Float(-0.047)),
            ("arcade",.mixed,3.01,14.4,-0.095),("bay",.apartment,8.5,20.3,0.18),
            ("corner",.office,4.26,11.2,-0.149)] {
            guard let lot=c.town.lots.first(where:{$0.kind==use && $0.tangent.x>0.95}),
                  let site=world.geometry.cityMesh.library.sites.first(where:{distance($0.origin.xyz3.plane,lot.center)<0.24}) else{continue}
            let cam=Camera(focus:site.world([0,elevation,lot.footprint.y*0.239]),yaw:atan2(lot.tangent.y,lot.tangent.x)+0.25,
                           pitch:pitch,range:zoom,fov:49)
            try lens.take(name,c,world,cam,sun:2.36)
            if use == .mixed {
                let gate=lot.drivePlan
                let centre=gate.through ? gate.exitX:gate.mouthX
                let ramp=Camera(focus:site.world([centre,0.187,gate.d+5.15]),yaw:cam.yaw-1.094,
                                pitch:0.59,range:12.86,fov:55)
                try lens.take("apron",c,world,ramp,sun:2.36)
            }
        }
        var studio=VisualSettings()
        studio.reflections=0.64;studio.occlusion=0.52
        c.rig.visual=studio
        try lens.take("lens",c,world,street,sun:2.36)
        c.rig.visual=nil
        for (name,hour,weather) in [("dusk",18,WeatherKind.sunshine),("night",22,.sunshine),
                                    ("wet",13,.thunderstorm),("rain-night",21,.thunderstorm)] {
            c.town.hour=152*24+hour
            var air=Environment()
            air.zone = .Df;air.latitude=40;air.lockedWeather=weather;air.solarClock=true
            for h in (c.town.hour-4)...c.town.hour {air.weather(hour:h)}
            c.town.environment=air
            try lens.take(name,c,world,street)
            try lens.take(name+"-paint",c,world,close)
        }
    }
}


extension MaterialInspection {
    static func parking(_ sample:City,_ world:BuiltWorld,_ lens:FieldCamera)throws {
        var c=sample
        c.traffic.running.removeAll()
        let g=world.streets,spaces=ParkingIndex(graph:g,town:c.town,land:c.land)
        let list=spaces.sites.filter{$0.kerb != nil && $0.axis.x>0.93 && abs($0.center.y+48)<1 &&
                                    $0.center.x > -300 && $0.center.x < -232}
        guard let bank=list.first(where:{b in list.contains{abs($0.center.x-b.center.x-6.4)<0.1} &&
                                              list.contains{abs($0.center.x-b.center.x+6.4)<0.1}}),
              let start=g.closest([-326,-52]),let approach=g.closest([-348,-52]),let end=g.closest([-209,-52]) else{throw Violation("kerb")}
        c.traffic.parked[bank.base]=nil
        for b in list where abs(b.center.x-bank.center.x)>6 && abs(b.center.x-bank.center.x)<7 {
            c.traffic.parked[b.base]=Parking(pose:V4(b.p,b.axis.x),attitude:V4(b.axis.y,Float(0xb5c6cc),b.kerb?.grade ?? 0,0),
                                         road:b.road,release:c.town.hour+3,model:.cirrus)
        }
        let ticket=bank.book(0,to:1,privateAccess:false)
        var profile=TravelProfile(user:.privateCar,stock:.cirrus)
        profile.finishOn=g.parallelAnchor(bank,car:.cirrus,profile:profile,rules:[:],blocked:[])
        guard profile.finishOn != nil,var trip=g.drive(start,bank.at,profile:profile) else{throw Violation("kerb anchor")}
        guard trip.parallelPark(bank,car:.cirrus,leaving:false),
              c.traffic.add(trip,origin:5,to:1,kind:0,rate:8,color:0xb03c2e,passenger:9,booking:ticket,model:.cirrus)
        else{throw Violation("kerb reverse")}
        guard let through=g.route(approach,end),
              c.traffic.add(through,origin:4,to:8,kind:0,rate:9,color:0x2f4e66,model:.lagoon)
        else{throw Violation("kerb follower")}
        let pose=Camera(focus:bank.p+V3(0,0.5,-1.1),yaw:0.07,pitch:1.03,range:16,fov:41)
        var photos=0
        for _ in 0..<900 {
            c.tickTraffic(0.1,g)
            guard let car=c.traffic.running.first(where:{$0.driver?.passengerID==9}) else{break}
            if let k=car.onSite,k.kerb != nil {
                let f=(car.distance-k.start)/(k.end-k.start)
                if photos<3,f>Float(photos)*0.33+0.11 {
                    try lens.take("parking-\(photos+1)",c,world,pose,sun:2.36)
                    photos+=1
                }
            }
        }
        guard photos==3,c.traffic.parked[bank.base]?.owner==9 else{throw Violation("kerb incomplete")}
        try lens.take("parking-4",c,world,pose,sun:2.36)
    }
}

