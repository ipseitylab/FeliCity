import MetalKit
import Foundation
import simd
import FelicityContracts

@MainActor enum SignalInspection {
    static func sample()throws->City {
        var city=try City.start(sample:false)
        city.town=Town(sandbox:true);city.town.environment.solarClock=false
        city.town.hour=5
        var main=Section()
        main.lanes=6;main.median=false;main.trees=false;main.lamps=false
        main.openStrips()
        main.configure(3,LaneControl(limit:45,pocket:Staging(kind:.turnPocket,length:10)))
        main.configure(4,LaneControl(limit:55))
        main.configure(5,LaneControl(limit:35))
        var cross=Section()
        cross.median=false;cross.trees=false;cross.lamps=false
        cross.configure(1,LaneControl(limit:40,tidal:Reversal(start:7,end:12)))
        try city.plan.make(.straight,[[-546,-50],[-90,-50]],main,city.land)
        try city.plan.make(.straight,[[-340,-211],[-340,117]],cross,city.land)
        var bus=BoulevardKit.cadTransit.section
        bus.trees=false;bus.lamps=false
        try city.plan.make(.spline,[[-557,53],[-450,44],[-319,65],[-169,67],[-110,23]],bus,city.land)
        let n=try Network(city.plan,land:city.land)
        guard let node=n.junctions.first(where:{$0.arms.contains{$0.road==1}}) else{throw Violation("junction")}
        var settings=node.settings
        settings.signal=SignalProgram.protectedTurns(node.arms)
        settings.modify(ArmID(road:1,along:-1)){$0.heads = .arrowHeads}
        city.plan.set(settings,at:node)
        return city
    }
    static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        var c=try sample()
        let world=try BuiltWorld(c),g=world.streets
        guard let node=world.net.junctions.first(where:{$0.arms.contains{$0.road==1}}),
              let arm=node.arms.first(where:{$0.road==1 && $0.along<0}),let mouth=arm.mouth,
              let from=g.closest([-397,-50]),let goal=g.closest([-340,-174]),
              let trip=g.drive(from,goal,profile:TravelProfile(originLane:3)),
              let gate=trip.guide?.gates.first,let controller=node.program(c.town.rules) else{throw Violation("no signal")}
        let facing=mouth.tangent
        let span=arm.style.half-arm.style.sidewalk(-arm.along)
        let lamps=xyz(mouth.stop-perp(facing)*(span*0.54)+facing*0.81,node.center.y+5.84)
        let yaw=atan2(-facing.x,facing.y)
        let signal=Camera(focus:lamps,yaw:yaw-0.184,pitch:0.063,range:8.2)
        let vertical=Camera(focus:node.center,yaw:0,pitch:1.506,range:95)
        let entering=Camera(focus:node.center+V3(-5,0,0),yaw:yaw+0.39,pitch:0.58,range:65)
        guard c.traffic.add(trip,origin:0,to:0,kind:0,rate:11,color:0x9e231e,model:.cirrus) else{throw Violation("cannot drive")}
        try lens.take("stage-map",c,world,vertical)
        try lens.take("right-of-way",c,world,signal)
        guard let guide=world.geometry.roadside.guides.first(where:{$0.road==1 && $0.direction.x < -0.9}) else{throw Violation("turn guide")}
        let face=guide.pole+xyz(perp(guide.direction)*guide.length*0.5,5.32)
        try lens.take("guide",c,world,Camera(focus:face,yaw:yaw-0.117,pitch:-0.16,range:15))
        for _ in 0..<152 {c.tickTraffic(0.1,g)}
        guard let driver=c.traffic.running.first,driver.driver?.stageStop != nil,driver.rate<0.1 else{throw Violation("staging")}
        print("First stop \(gate.line) m, staged at \(driver.distance) m, speed \(driver.rate), through green")
        try lens.take("pocket",c,world,entering)
        try lens.take("pocket-top",c,world,vertical)
        c.rig.camera=entering
        c.town.nameKey="signalDemo"
        c.rig.marks=[entering,vertical,signal]
        if let mast=world.geometry.roadside.gantries.first,let strip=mast.slots.first {
            c.rig.marks.append(Camera(focus:mast.origin+xyz(mast.normal*strip.offset,5.87),yaw:0.15,pitch:0.106,range:11))
        }
        try WorldFile.write(c,to:lens.root.appendingPathComponent("Signals.fel"))
        for _ in 0..<41 {c.tickTraffic(0.1,g)}
        try lens.take("amber",c,world,signal)
        for _ in 0..<48 {c.tickTraffic(0.1,g)}
        try lens.take("protected",c,world,signal)
        try lens.take("left",c,world,entering)
        guard controller.aspect(arm.id,.leftTurn,at:c.traffic.simulationTime) == .green else{throw Violation("light")}
        if let mast=world.geometry.roadside.gantries.first,let strip=mast.slots.first {
            let p=mast.origin+xyz(mast.normal*strip.offset,5.87)
            let shot=Camera(focus:p,yaw:0.15,pitch:0.106,range:11)
            try lens.take("reversible",c,world,shot)
            c.town.hour=7
            for _ in 0..<140 {c.tickTraffic(0.1,g)}
            try lens.take("reversed",c,world,shot)
        }
        if let post=world.geometry.roadside.limits.first(where:{$0.road==1 && $0.sign>0}) {
            let yaw=atan2(post.heading.x,-post.heading.y)
            let p=post.origin+xyz(post.outward*5.5,5.6)
            try lens.take("limits",c,world,Camera(focus:p,yaw:yaw-0.13,pitch:-0.026,range:10.6))
        }
        if let post=world.geometry.roadside.limits.first(where:{$0.road==2 && $0.sign>0}) {
            let camera=Camera(focus:post.pole+[0,2.61,0],yaw:atan2(post.heading.x,-post.heading.y)-0.14,pitch:0.03,range:5.44)
            let prior=c.town.rules[2]
            c.town.rules[2,default:Control()].speed=30
            try lens.take("speed-30",c,world,camera)
            c.town.rules[2,default:Control()].speed=80
            try lens.take("speed-80",c,world,camera)
            c.town.rules[2]=prior
        }
        try lens.take("stencils",c,world,Camera(focus:xyz([-240,65],c.land.h([-240,65])),yaw:-0.47,pitch:0.97,range:64))
    }
}
