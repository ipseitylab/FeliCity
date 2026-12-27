import Foundation
import MetalKit
import simd
import FelicityContracts

@MainActor enum ViaductInspection {
    static func sample(stage:Bool=true)throws->City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true);c.town.environment.solarClock=false
        c.town.hour=11
        for i in 0..<Land.count {
            let q=Land.point(i)
            let weight=1-smooth((abs(q.x+305)-65)/146)
            let y:Float=9+sin(q.y/139)*1.36
            c.land.bed[i]=mixF(c.land.bed[i],y,weight)
        }
        let z:[V2]=[[-305,-572],[-305,-301],[-283,38],[-305,285],[-305,572]]
        var main=BoulevardKit.cadFeeder.section
        main.lamps=false
        try c.plan.make(.spline,z,main,c.land)
        if !stage{return c}
        let net=try Network(c.plan,land:c.land)
        try c.plan.elevate(1,style:BoulevardKit.cadViaduct.section,land:c.land,net:net)
        let ground=c.plan.roads[0]
        let cut=MedianOpening(id:1,station:549,width:21)
        try ground.validateOpening(cut,try Network(c.plan,land:c.land))
        c.plan.roads[0].openings=[cut]
        return c
    }

    static func run(_ device:MTLDevice,args:[String])throws {
        let camera=try FieldCamera(device,args)
        var c=try sample()
        let world=try BuiltWorld(c),g=world.streets
        let lower=Chainage(c.plan.roads[0].path)
        let ramps=c.plan.roads.filter{$0.connector != nil}
        print("Slip count \(ramps.count), columns \(world.net.piers.count), missed \(world.net.unsupported.count)")
        for q in world.net.unsupported { print("No footing",q) }
        guard ramps.count==4 else{throw Violation("rampEnds")}
        for (index,r) in ramps.enumerated() {
            let link=r.connector!,sign=link.sign
            let start=g.first[link.start]!+(sign>0 ? 3:g.size[link.start]!-4)
            let finish=g.first[link.end]!+(sign>0 ? g.size[link.end]!-4:3)
            guard let path=g.drive(start,finish,profile:TravelProfile()),path.segments.contains(r.id) else{throw Violation("no route")}
            let survey=Survey(r.path)
            print("Road \(r.id), \(link.start) → \(link.end), \(Int(survey.meters)) m, \(survey.grade) %, yard \(link.lowAt) deck \(link.highAt)")
            let shades=[0xd9d3cb,0x272a34,0x3a597d,0xa3221b]
            for j in 0...6 {
                let offset=(Float(j)*54+Float(index)*12)/max(420,path.guide?.distance ?? 1100)
                c.traffic.add(path,origin:0,to:0,kind:0,rate:12,color:shades[(index+j)%4],offset:offset,model:.cirrus)
            }
        }
        for _ in 0..<92 {c.tickTraffic(0.1,g)}
        let r=ramps[0],axis=Chainage(r.path)
        let photos:[(String,Camera)]=[
            ("overview",Camera(focus:lower.point(425),yaw:0.44,pitch:0.6,range:462)),
            ("weave",Camera(focus:axis.point(102),yaw:-0.55,pitch:0.29,range:105)),
            ("ramp-street",Camera(focus:axis.point(57),yaw:0.07,pitch:1.33,range:95)),
            ("ramp-deck",Camera(focus:axis.point(axis.length-56),yaw:0.12,pitch:0.57,range:89)),
            ("pier",Camera(focus:lower.point(458)+V3(1,3.3,0),yaw:-0.45,pitch:0.05,range:29)),
            ("return",Camera(focus:lower.point(549)+V3(0,0.3,0),yaw:-1.21,pitch:0.16,range:31)),
            ("grade",Camera(focus:axis.point(151),yaw:-1.21,pitch:0.18,range:49))]
        for (name,pose) in photos {try camera.take(name,c,world,pose,sun:3.96)}
        c.rig.camera=photos[1].1;c.rig.marks=photos.map{$0.1};c.town.nameKey="stackTitle"
        let file=camera.root.appendingPathComponent("Expressway.fel")
        try WorldFile.write(c,to:file)
        guard try WorldFile.read(file).plan==c.plan else{throw Violation("badFile")}
        let started=c.traffic.running.count
        for _ in 0..<180 {c.tickTraffic(1,g)}
        print("Through traffic \(started) → \(c.traffic.running.count), removed \(c.traffic.meter.removed)")
        guard c.traffic.running.isEmpty,c.traffic.meter.removed==0 else{throw Violation("traffic")}
    }
}
