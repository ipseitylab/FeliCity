import Foundation
import MetalKit
import FelicityContracts
import simd

@MainActor enum TransferInspection {
    static func diamondSite()throws->City {
        var c=try sample(.crossStraight)
        c.town.nameKey="crossDiamond"
        c.plan=Plan()
        // Uphill to the north-east. Keep the original map and its water
        // outside the demonstration area so the player can keep building.
        for i in 0..<Land.count {
            let p=Land.point(i)
            let weight=1-smooth((max(abs(p.x),abs(p.y))-750)/80)
            let slope:Float=sin(p.x/287+0.2)*cos(p.y/319)*5.7+sin(p.y/342)*4.7
            c.land.bed[i]+=weight*(6+slope)
        }
        try c.plan.make(.straight,[[-717,-62],[717,62]],.preset(.avenue),c.land)
        for end:V2 in [[-96,695],[96,-695]] {
            try c.plan.make(.straight,[end,.zero],.preset(.avenue),c.land)
        }
        return c
    }
    static func sample(_ design:CrossDesign)throws->City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true);c.town.nameKey="crossTitle"
        c.town.hour=11;c.town.environment.solarClock=false
        for i in 0..<Land.count {
            let q=Land.point(i),d=max(abs(q.x),abs(q.y))
            let weight=1-smooth((d-820)/139)
            let y:Float=9+sin(q.y/163)*0.41+sin(q.x/219)*0.39
            c.land.bed[i]=mixF(c.land.bed[i],y,weight)
            if weight>0.02 {c.land.water[i] *= 1-weight}
        }
        var upper=Section.preset(.freeway)
        upper.elevation=11;upper.profile = .bridge;upper.crossDesign=design
        try c.plan.make(.straight,[[-811,0],[811,0]],Section.preset(.freeway),c.land)
        try c.plan.make(.straight,[[0,-811],[0,811]],upper,c.land)
        return c
    }

    static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        for (tag,kind) in [("leaf",CrossDesign.crossLeaf),("fly",.crossFly),("right",.crossOuter),("turbine",.crossTurbine)] {
            var c=try sample(kind)
            lens.revision+=1
            let world=try BuiltWorld(c),g=world.streets
            let transfers=c.plan.roads.filter{$0.connector?.bend != nil}
            let net=world.net
            let clearance=net.crossings.map(\.clearance).min() ?? 0
            print("\(tag) • branches \(transfers.count) • columns \(net.piers.count) • portals \(net.piers.filter{$0.portal != nil}.count) • unsupported \(net.unsupported.count) • clearance \(clearance) • verts \(world.geometry.verts.count)")
            let palette=[0xd6d4cf,0x202631,0x39546e,0x932520,0x466264,0x70737c]
            for (i,r) in transfers.enumerated() {
                let turn=r.connector!,sign=turn.climbing ? turn.sign:turn.upperSign
                let exit=turn.climbing ? turn.upperSign:turn.sign
                let origin=g.first[turn.start]!+(sign>0 ? 2:g.size[turn.start]!-3)
                let end=g.first[turn.end]!+(exit>0 ? g.size[turn.end]!-3:2)
                guard let trip=g.drive(origin,end,profile:TravelProfile()),trip.segments.contains(r.id) else{throw Violation("no route")}
                let s=Survey(r.path)
                print("\(turn.bend!.form.rawValue) \(r.id) • length \(Int(s.meters)) m • radius \(s.radius) m • slope \(s.grade) % • \(turn.lowAt) ⇄ \(turn.highAt)")
                for j in 0..<8 {
                    let offset=(Float(j)*0.099+Float(i)*0.038).truncatingRemainder(dividingBy:0.91)
                    let retry=[offset,offset+0.009,max(0,offset-0.012),offset+0.026]
                    guard retry.contains(where:{step in
                        c.traffic.add(trip,origin:0,to:0,kind:0,rate:16,color:palette[(i+j)%palette.count],offset:step,model:.cirrus)
                    }) else{throw Violation("blocked spawn")}
                }
            }
            for _ in 0..<41 {c.tickTraffic(0.1,g)}
            let p=Chainage(c.plan.roads[0].path),branch=try unwrap(transfers.first)
            let axis=Chainage(branch.path)
            let center=p.point(p.length/2)
            let photos:[(String,Camera)]=[
                ("overview",Camera(focus:center,yaw:0.47,pitch:1.28,range:kind == .crossFly ? 1058:654)),
                ("span",Camera(focus:center+[0,6,0],yaw:-1.18,pitch:0.35,range:176)),
                ("cross",Camera(focus:center+[0,8,0],yaw:0.64,pitch:0.32,range:347)),
                ("curve",Camera(focus:axis.point(axis.length*0.52),yaw:0.51,pitch:0.51,range:131)),
                ("split",Camera(focus:axis.point(37),yaw:-0.42,pitch:0.93,range:97)),
                ("merge",Camera(focus:axis.point(axis.length-28),yaw:0.27,pitch:1.18,range:98))]
            for (key,view) in photos {try lens.take(tag+"-"+key,c,world,view,sun:3.83)}
            guard !world.geometry.clipped,net.unsupported.isEmpty,transfers.count==(kind == .crossOuter ? 4:8),
                  net.crossings.allSatisfy({$0.clearance>=$0.required}) else{throw Violation("rampEnds")}
            c.rig.camera=photos[0].1;c.rig.marks=photos.map{$0.1}
            if kind == .crossFly {
                let file=lens.root.appendingPathComponent("Interchange.fel")
                try WorldFile.write(c,to:file)
                guard try WorldFile.read(file).plan==c.plan else{throw Violation("badFile")}
            }
            let initial=c.traffic.running.count
            for _ in 0..<260 where !c.traffic.running.isEmpty {c.tickTraffic(1,g)}
            print("Complete \(initial) → \(c.traffic.running.count), \(c.traffic.meter.removed) removed")
            guard initial==transfers.count*8,c.traffic.running.isEmpty,c.traffic.meter.removed==0 else{throw Violation("traffic")}
        }
    }
    private static func unwrap(_ road:Road?)throws->Road {
        guard let road else{throw Violation("rampEnds")}
        return road
    }
}
