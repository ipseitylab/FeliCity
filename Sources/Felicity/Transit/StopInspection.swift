import MetalKit
import Foundation
import simd
import CivicCore
import FelicityContracts

@MainActor enum StopInspection {
    private static func queue(_ city:City,_ graph:StreetGraph,_ people:Int32)throws->City {
        var c=city
        c.town.lines[0].fleet=LineFleet(offset:0)
        c.town.prepareTransit(graph:graph)
        guard let table=c.town.lines[0].dispatches else{throw Violation("invalidRoute")}
        let id=Int32(c.town.lines[0].id)
        let second=Int64(c.town.hour)*3600
        c.calendar.within=Int(table.arrivals[1])*CityCalendar.ticksPerSecond
        c.town.calls=[StationCall(FelCall(start:second,line:id,back:0,stop:1,boarded:people,alighted:0,aboard:people,
                                             changing:0,waited:people*36,earned:people*200,spare:0)),
                      StationCall(FelCall(start:second,line:id,back:0,stop:2,boarded:0,alighted:people,aboard:0,
                                             changing:0,waited:0,earned:0,spare:0))]
        try c.town.validateBoardings()
        return c
    }
    static func run(_ device:MTLDevice,args:[String])throws {
        var city=try City.start(sample:false)
        let lens=try FieldCamera(device,args)
        city.town=Town(sandbox:true);city.town.environment.solarClock=false
        var s=Section.preset(.avenue)
        s.parts=[Strip(.sidewalk,width:3.4),Strip(.bus,direction:-1),Strip(.drive,direction:-1),
                 Strip(.green),Strip(.drive),Strip(.bus),Strip(.sidewalk,width:3.4)]
        s.trees=false;s.lamps=false
        try city.plan.make(.straight,[[-560,24],[-110,24]],s,city.land)
        var line=Line(id:52,mode:.bus,stops:[[-482,24],[-308,24],[-147,24]])
        let n=try Network(city.plan,land:city.land)
        try line.attachPosts(on:city.plan,network:n)
        var extra=line;extra.id=109;extra.paint=0xac4131;extra.vehicles=1
        city.town.lines=[line,extra];city.town.lineID=110
        let world=try BuiltWorld(city)
        guard let post=world.geometry.roadside.stops.first(where:{$0.side==1 && $0.services.first?.ordinal==2}),
              let trip=line.journey(world.streets,city.town,city.land,reverse:false) else{throw Violation("busClearance")}
        print("Bus stop \(post.origin) on \(post.road), faces \(post.front), lines \(post.services.map(\.line))")
        let board=Camera(focus:post.origin+[0,2.281,0],yaw:2.98,pitch:0.08,range:3.7)
        let shelter=Camera(focus:post.origin+[-2,1.58,0],yaw:3.72,pitch:0.17,range:9.8)
        try lens.take("stop-board",city,world,board)
        try lens.take("stop-shelter",city,world,shelter)
        let waiting=try queue(city,world.streets,4)
        try lens.take("stop-wait",waiting,world,shelter)
        city.traffic.add(trip,origin:0,to:0,kind:2,rate:12,line:line.id,color:line.paint,model:.city12,look:.civicTransit,body:.cityBus)
        guard !city.traffic.running.isEmpty else{throw Violation("busClearance")}
        city.traffic.running[0].driver?.departure=DepartureLoad(start:0,back:false,limit:line.seatCount,cars:1,load:[5,line.seatCount*3/4,0])
        city.traffic.running[0].driver?.riders=5
        var arrived=false
        for _ in 0..<1000 {
            city.tickTraffic(0.1,world.streets)
            guard let bus=city.traffic.running.first else{break}
            if let dwell=bus.driver?.dwell,(1.35...1.75).contains(dwell),bus.rate<0.01,bus.validLoad,
               distance_squared(bus.position,post.origin)<40 {
                print("In service. Speed \(bus.rate), stop offset \(distance(bus.position,post.origin))")
                try lens.take("stop-dwell",city,world,Camera(focus:post.origin+[-0.6,1,0],yaw:0.93,pitch:0.25,range:17))
                try lens.take("stop-boarding",city,world,Camera(focus:bus.position+[1.61,1.64,1.2],yaw:0.45,pitch:0.082,range:6.9))
                arrived=true;break
            }
        }
        guard arrived else{throw Violation("no bus at the stop")}
        for elevated in [false,true] {
            var c=try TransferInspection.sample(.crossStraight)
            c.plan=Plan()
            if elevated {try c.plan.make(.straight,[[-635,0],[645,0]],.preset(.avenue),c.land)}
            let style=Section.busRapidTransit(elevated:elevated)
            try c.plan.make(.straight,[[-610,0],[630,0]],style,c.land)
            try c.plan.make(.straight,[[181,-480],[181,480]],.preset(.street),c.land)
            let net=try Network(c.plan,land:c.land)
            var l=Line(id:12,mode:.brt,stops:[[-382,0],[5,0],[400,0]])
            var config=LineFleet();l.applyRapidDefaults(&config);l.fleet=config
            try l.attachPosts(on:c.plan,network:net)
            c.town.lines=[l];c.town.lineID=13
            let scene=try BuiltWorld(c,network:net)
            guard let p=scene.geometry.roadside.stops.first(where:{$0.side==1 && $0.services.first?.ordinal==2}),
                  let platform=p.rapid,platform.raised==elevated,platform.landing != nil,
                  let trip=l.journey(scene.streets,c.town,c.land,reverse:false) else{throw Violation("rapidClearance")}
            c.traffic.add(trip,origin:0,to:0,kind:2,rate:14,line:l.id,color:l.paint,model:.rapidBus,look:.civicTransit,body:.brtExpress)
            guard !c.traffic.running.isEmpty else{throw Violation("rapidClearance")}
            c.traffic.running[0].driver?.departure=DepartureLoad(start:0,back:false,limit:l.seatCount,cars:1,load:[20,l.seatCount,0])
            c.traffic.running[0].driver?.riders=20
            var served=false
            for _ in 0..<1400 {
                c.tickTraffic(0.1,scene.streets)
                guard let bus=c.traffic.running.first else{break}
                if let dwell=bus.driver?.dwell,(1.35...1.75).contains(dwell),bus.rate<0.01,bus.validLoad,
                   distance_squared(bus.position,p.origin)<54 {served=true;break}
            }
            guard served else{throw Violation("missed BRT berth")}
            lens.revision+=1
            let tag=elevated ? "brt-deck":"brt-surface"
            try lens.take(tag,c,scene,Camera(focus:p.origin+[0,1.1,-3],yaw:0.64,pitch:0.42,range:68))
            try lens.take(tag+"-doors",c,scene,Camera(focus:p.origin+[2,1.4,-0.26],yaw:2.02,pitch:0.17,range:19))
            if elevated,let bus=c.traffic.running.first {
                let side=Camera(focus:bus.position+[1.08,1.45,0.88],yaw:1.115,pitch:0.062,range:5.6,fov:58)
                try lens.take("brt-cabin",c,scene,side)
                var night=c;night.town.environment.solarClock=true;night.town.hour=21
                try lens.take("brt-cabin-late",night,scene,side)
                let waiting=try queue(night,scene.streets,13)
                try lens.take("brt-platform",waiting,scene,Camera(focus:p.origin+[3.6,1.43,1.4],yaw:1.57,pitch:0.047,range:6.6))
                try lens.take("brt-queue",waiting,scene,side)
                for _ in 0..<16 {c.tickTraffic(0.1,scene.streets)}
                try lens.take("brt-closed",c,scene,side)
            }
            if elevated {try lens.take("brt-stairs",c,scene,Camera(focus:p.origin+[-6,-2,11],yaw:0.29,pitch:0.24,range:43))}
        }
    }
}
