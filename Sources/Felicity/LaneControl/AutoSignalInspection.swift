import Foundation
import MetalKit
import simd
import FelicityContracts

@MainActor enum AutoSignalInspection {
    // Use the same default Section, make, Preview and BuiltWorld calls as
    // a new city. No node settings, priority edits, templates or fixtures.
    static func run(_ device:MTLDevice,args:[String])throws {
        if args[1]=="--inspect-lights" {
            let c=try WorldFile.read(URL(fileURLWithPath:args[2]))
            let net=try Network(c.plan,land:c.land)
            let intersections=net.junctions.filter{$0.paved}
            let lit=intersections.filter{$0.program(c.town.rules) != nil}
            let heads=lit.reduce(0){total,j in
                total + j.arms.reduce(0){$0+j.lamps($1,program:j.program(c.town.rules)!,clock:c.traffic.simulationTime,rules:c.town.rules).count}
            }
            print("At grade \(intersections.count) • enabled \(lit.count) • custom \(lit.filter{$0.active?.signal != nil}.count) • auto \(lit.filter{$0.active?.signal==nil}.count) • motor heads \(heads)")
            return
        }
        let lens=try FieldCamera(device,args)
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true)
        c.town.environment.solarClock=false
        let s=Section()
        try c.plan.make(.straight,[[-546,-50],[-90,-50]],s,c.land)
        try c.plan.make(.straight,[[-340,-211],[-340,-50]],s,c.land)
        let first=try BuiltWorld(c)
        guard let tee=first.net.junctions.first,tee.active==nil,tee.arms.count==3,tee.program(c.town.rules) != nil else{throw Violation("tee")}
        let angle=Camera(focus:tee.center+[0,1,0],yaw:1.07,pitch:0.61,range:63)
        try lens.take("three-approaches",c,first,angle)
        var next=c.plan
        try next.make(.straight,[[-340,-50],[-340,117]],s,c.land)
        let edit=try Preview(city:c,next:next,base:first.net,erase:false,cached:first.geometry)
        guard !edit.bad,let planned=edit.world.roadside.junctions.first,planned.arms.count==4 else{throw Violation("preview")}
        c.plan=next
        lens.revision+=1
        let w=try BuiltWorld(c)
        guard let j=w.net.junctions.first,let p=j.program(c.town.rules),p==planned.program(c.town.rules),j.active==nil,
              let a=j.arms.first(where:{$0.along<0 && $0.road==1}),let m=a.mouth else{throw Violation("crossroad")}
        print("Automatic • 3 → \(j.arms.count) • \(p.cycle)s • \(p.phases.count) phases • \(j.links.count) links • preview = committed")
        let n=perp(m.tangent),span=a.style.half-a.style.sidewalk(-a.along)
        let base=m.stop-n*(span+0.46)+m.tangent*0.87
        let x=j.lightOffset(a,span:span,control:nil) ?? 0
        let head=xyz(base+n*x+m.tangent*0.16,j.center.y+5.8)
        let yaw=atan2(-m.tangent.x,m.tangent.y)
        let pose=Camera(focus:head,yaw:yaw-0.07,pitch:-0.12,range:9.3)
        let crossing=Camera(focus:xyz(m.stop-m.tangent*2.1-n*(span+0.61),j.center.y+2.36),yaw:atan2(-n.x,n.y)+0.12,pitch:-0.037,range:4.87)
        try lens.take("four-approaches",c,w,angle)
        try lens.take("driver",c,w,Camera(focus:head,yaw:yaw,pitch:-0.18,range:22.5))
        for (name,color) in [("red",SignalAspect.red),("green",.green),("amber",.amber)] {
            guard let second=(0..<p.cycle).first(where:{p.aspect(a.id,.through,at:Double($0))==color && (color != .red || p.aspect(a.id,.through,at:Double($0),pedestrian:true) == .green)}) else{throw Violation("phase")}
            c.traffic.exactClock=Double(second);c.traffic.time=Float(second)
            try lens.take("motor-"+name,c,w,pose)
            if color != .amber {try lens.take("crossing-during-"+name,c,w,crossing)}
            if color == .green {
                var dusk=c;dusk.town.environment.solarClock=true;dusk.town.hour=23
                try lens.take("night",dusk,w,angle)
            }
        }
        for i in c.plan.roads.indices {c.plan.roads[i].section.lanes=6}
        let wide=try BuiltWorld(c)
        lens.revision+=1
        guard let node=wide.net.junctions.first,let west=node.arms.first(where:{$0.id==a.id}),
              let control=node.program([:]),let stop=west.mouth,west.lampLayout?.split==true else{throw Violation("wide approach")}
        let mount=xyz(stop.stop+n*west.style.offset(4)*Float(west.along)+m.tangent,node.center.y+5.8)
        let side=Camera(focus:mount,yaw:yaw-0.11,pitch:-0.119,range:12.3)
        let curb=Camera(focus:mount,yaw:yaw-0.38,pitch:0.21,range:17.4)
        let view=Camera(focus:mount,yaw:yaw-0.06,pitch:-0.102,range:22.8)
        for turn in [Maneuver.through,.leftTurn] {
            guard let second=(0..<control.cycle).first(where:{control.aspect(west.id,turn,at:Double($0)) == .green}) else{throw Violation("protected phase")}
            c.traffic.exactClock=Double(second);c.traffic.time=Float(second)
            let shown=node.lamps(west,program:control,clock:Double(second),rules:[:])
            guard shown.count>=2,shown.first(where:{$0.movement==(turn == .through ? .leftTurn:.through)})?.aspect == .red else{throw Violation("lamp bank")}
            print("Independent \(second)s • \(shown.map{$0.aspect})")
            try lens.take("protected-"+turn.rawValue,c,wide,side)
            if turn == .leftTurn {
                try lens.take("gantry",c,wide,curb)
                try lens.take("protected-driver",c,wide,view)
                var night=c;night.town.environment.solarClock=true;night.town.hour=23
                try lens.take("protected-dark",night,wide,view)
            }
        }
    }
}
