import Foundation
import MetalKit
import simd
import FelicityContracts

@MainActor enum StreetPortraits {
    static func run(_ d:MTLDevice,args:[String])throws {
        let film=args.contains("motion-clip")
        let lens=try FieldCamera(d,args,width:film ? 1600:2176,height:film ? 1000:1360)
        var c=try AccessInspection.sample()
        let world=try BuiltWorld(c),g=world.streets
        guard let start=g.closest([-458,-52]),let end=g.closest([-229,-52]),
              let route=g.footpath(start,end,rules:[:],startSide:-1,endSide:-1) else{throw Violation("walk")}
        func add(_ id:Int,_ at:Float,_ lateral:Float,_ pace:Float=1.39)throws {
            var traffic=Traffic()
            guard traffic.add(route,origin:1,to:2,kind:4,rate:pace,offset:at,passenger:id),
                  var m=traffic.running.first else{throw Violation("footpath")}
            m.driver?.id=id;m.driver?.footOffset=lateral
            let p=m.position,dir=m.dir
            m.driver?.previousPosition=p-xyz(dir*pace*0.1,0)
            m.driver?.previousDir=dir
            c.traffic.running.append(m)
        }
        var models=[Int:Int]()
        for i in 1..<100 where models.count<4 {
            let k=Int(hashF(i*1031+762)*4)
            if models[k]==nil {models[k]=i}
        }
        if film {
            for (j,design) in [0,2,3,1].enumerated() {
                if let id=models[design] {try add(id,0.422-Float(j)*0.00762,j%2==0 ? 0.392:-0.33,1.279+Float(j)*0.08)}
            }
            for k in 0..<150 {
                try autoreleasepool {
                    let focus=c.traffic.running[1]
                    let blend=Float(c.traffic.residual ?? 0)*10
                    let p=focus.renderedPose(blend).position
                    let q=smooth(Float(k)/149)
                    let yaw=atan2(-focus.dir.x,focus.dir.y)+0.64+q*1.39
                    let camera=Camera(focus:p+V3(0,0.837,0),yaw:yaw,pitch:0.131+0.043*q,range:4.41+q*1.65,fov:37)
                    try lens.take(String(format:"walk-%04d",k),c,world,camera)
                }
                c.tickTraffic(1/30,g)
            }
            return
        }
        try streetLineup(lens,c,world,route)
        if !lens.keys.isEmpty && !lens.keys.contains(where:{$0.hasPrefix("stride") || $0.hasPrefix("detail") || $0.hasPrefix("motion") || $0=="footway" || $0=="pack"}) {return}
        for k in 0...3 {
            guard let id=models[k] else{throw Violation("wardrobe")}
            c.traffic=Traffic()
            try add(id,0.404,0)
            let base=c.traffic.running[0]
            let p=base.position
            let turn=atan2(-base.dir.x,base.dir.y)
            try lens.take("stride-\(k)",c,world,Camera(focus:p+V3(0,0.83,0),yaw:turn+0.57,pitch:0.118,range:2.65,fov:44))
            if k==0 || k==1 {
                try lens.take("detail-\(k)",c,world,Camera(focus:p+V3(0,1.43,0),yaw:turn+0.37,pitch:0.016,range:0.98,fov:37))
            }
            if k==2 {
                try lens.take("pack",c,world,Camera(focus:p+V3(0,1.18,0),yaw:turn+2.49,pitch:0.111,range:1.78,fov:46))
                for i in 0..<9 {
                    let step=c.traffic.running.first!
                    let focus=step.position+V3(0,0.84,0)
                    try lens.take("motion-\(i)",c,world,Camera(focus:focus,yaw:turn+1.42,pitch:0.16,range:2.83,fov:45))
                    c.tickTraffic(0.1,g)
                }
            }
        }
        c.traffic=Traffic()
        for k in 0..<19 {try add(31+k,0.301+Float(k)*0.00813,k%2==0 ? 0.45:-0.454)}
        let center=c.traffic.running[6]
        try lens.take("footway",c,world,Camera(focus:center.position+V3(0,0.91,0),yaw:atan2(-center.dir.x,center.dir.y)+0.435,pitch:0.266,range:9.8))
        print("Visible pedestrians \(lens.renderer.fleet.walkers.count) • shared vertices \(lens.renderer.fleet.walkers.vertices.length) bytes")
    }
}

extension StreetPortraits {
    static func streetLineup(_ lens:FieldCamera,_ initial:City,_ world:BuiltWorld,_ route:Journey)throws {
        let names:[(String,StreetParty)]=[
            ("bicycle",.init(lead:.init(54,30),mode:.bicycle)),
            ("shared",.init(lead:.init(109,32),mode:.shared)),
            ("kick",.init(lead:.init(61,21),mode:.kickScooter)),
            ("e-bike",.init(lead:.init(41,26),mode:.electric)),
            ("moto",.init(lead:.init(15,54),mode:.motorcycle)),
            ("delivery",.init(lead:.init(781,35),mode:.electric,courier:true)),
            ("courier-moto",.init(lead:.init(102,29),mode:.motorcycle,courier:true)),
            ("family",.init(lead:.init(97,33),companion:.init(8,7),partner:.init(31,36),journey:.outing,stop:2)),
            ("pushchair",.init(lead:.init(22,36),mode:.buggy,companion:.init(35,1),journey:.outing,stop:2)),
            ("cane",.init(lead:.init(75,82),mode:.cane)),
            ("elder",.init(lead:.init(67,74))),
            ("child",.init(lead:.init(76,8))),
            ("nursery",.init(lead:.init(66,4,.nursery),companion:.init(71,32),journey:.dropOff,stop:2)),
            ("primary",.init(lead:.init(81,8,.primary),companion:.init(5,35),journey:.dropOff,stop:2)),
            ("junior",.init(lead:.init(41,13,.junior),mode:.bicycle)),
            ("senior",.init(lead:.init(45,17,.senior)))]
        for (name,party) in names {
            let side=name+"-profile",rear=name+"-rear"
            if !lens.keys.isEmpty && lens.keys.isDisjoint(with:[name,side,rear]) {continue}
            var c=initial;c.traffic=Traffic()
            guard c.traffic.add(route,origin:1,to:2,kind:party.mode.riding ? 9:4,rate:party.pace,offset:0.406,passenger:party.lead.id) else{throw Violation("portrait")}
            c.traffic.running[0].driver?.street=party
            let v=c.traffic.running[0]
            let d=v.dir,p=v.position
            let center=p+V3(0,party.mode == .buggy ? 0.812:party.lead.child && !party.isGroup ? 0.63:0.861,0)
            let focus=center+xyz(d*(party.mode == .buggy ? 0.415:0),0)
            let yaw=atan2(-d.x,d.y),radius:Float=party.mode.riding || party.isGroup ? 3.88:3.23
            try lens.take(name,c,world,Camera(focus:focus,yaw:yaw+(party.isGroup ? 0.31:0.966),pitch:0.181,range:radius,fov:37))
            try lens.take(side,c,world,Camera(focus:focus,yaw:yaw+1.543,pitch:0.058,range:radius,fov:37))
            try lens.take(rear,c,world,Camera(focus:focus,yaw:yaw-2.55,pitch:0.186,range:radius,fov:39))
        }
    }
}
