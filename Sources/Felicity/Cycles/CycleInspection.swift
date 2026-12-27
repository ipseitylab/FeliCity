import Foundation
import simd
import MetalKit
import FelicityContracts

/// A reproducible, editable neighbourhood assembled with normal placement
/// and admission rules. It contains no pre-authored pedestrian motion.
enum CycleInspection {
    static func build()throws->City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true);c.town.nameKey="riversideName"
        c.town.environment.solarClock=true;c.town.environment.lockedWeather = .sunshine
        Land.box([-763,-497],[749,535],18){i,p in
            let fade=smooth(max(abs(p.x)-720,abs(p.y)-456)/41)
            c.land.bed[i]=mixF(6.13+0.133*sin(p.y/84)+0.062*cos(p.x/36),c.land.bed[i],fade)
            c.land.water[i].x=max(0,-c.land.bed[i])
        }
        var street=Section.preset(.street)
        street.lamps=true;street.trees=false
        var schoolStreet=street
        schoolStreet.customize()
        schoolStreet.parts=[Strip(.sidewalk,width:3.5),Strip(.nonMotor,direction:-1,width:2.55),Strip(.green),
            Strip(.drive,direction:-1),Strip(.drive),Strip(.green),Strip(.nonMotor,width:2.55),Strip(.sidewalk,width:3.5)]
        for z:Float in [0,158,246,337,-162,-244,-328] {
            try c.plan.make(.straight,[[-663,z],[665,z]],z==0 ? schoolStreet:street,c.land)
        }
        for x:Float in [-572,-304,58,362,586] {
            try c.plan.make(.straight,[[x,-328],[x,337]],street,c.land)
        }
        let net=try Network(c.plan,land:c.land)
        let g=StreetGraph(c.plan,net)
        func insert(_ k:Use,_ x:Float,_ z:Float,_ e:BuildingEdition = .district)throws {
            let kind:BuildingEdition
            switch k {
            case .power,.waterworks:kind = .local
            case .treatment,.transformer,.heating:kind = .regional
            case .apartment,.tower,.mixed,.eco,.office,.affordable,.tech:
                let item=Int(hashF(Int(x*14+z*3)) * 11)
                kind=item<4 ? .local:item<9 ? .district:.regional
            default:kind=e
            }
            try c.town.zone([x,z],as:k,in:x<58 ? 0:1,net:net,streets:g,land:c.land,instant:true,edition:kind)
            if k == .power || k == .waterworks {c.town.lots[c.town.lots.count-1].plant?.capacity=140}
        }
        try insert(.school,-185,-34,.regional)
        try insert(.kindergarten,-51,-21,.regional)
        try insert(.middleSchool,176,-31,.regional)
        try insert(.seniorHigh,476,-29,.regional)
        try insert(.publicLibrary,-113,26,.regional)
        try insert(.park,-195,28,.regional)
        try insert(.university,-430,-27,.regional)
        try insert(.courthouse,-189,134,.district)
        try insert(.legalAid,-123,134,.district)
        try insert(.civicHall,-53,134,.district)
        let civic:[Use]=[.power,.waterworks,.treatment,.transformer,.clinic,.fire,.police,.garbage,.telecom,.heating,
                         .station,.post,.maintenance,.telecom,.power,.waterworks,.heating,.transformer,.power,.waterworks,.heating,.power,.waterworks]
        let uses:[Use]=[.apartment,.affordable,.office,.mixed,.retail,.tower,.apartment,.tech,.eco,.office,.mixed,.apartment,.leisure,.works]
        var i=0
        for z:Float in [246,-244,158,-162,337,-328,0] {
            for s:Float in [1,-1] {
                for x in stride(from:Float(-539),through:560,by:34.5) {
                    let k=i<civic.count ? civic[i]:uses[i%uses.count]
                    do{try insert(k,x,z+s*18);i+=1}catch{continue}
                }
            }
        }
        c.town.networkUpkeep=c.plan.upkeep
        for _ in 0..<20 {try c.town.step(g,land:c.land)}
        let ok=c.reconcilePeople(g)
        guard ok else{throw Violation("populationDrift")}
        for q:V2 in [[-157,13],[-453,12],[131,13],[429,13],[-352,-12],[254,-12],[-257,174],[-36,-178],[221,233],[412,-229]] {
            let check=SidewalkSurvey(c.town,land:c.land,network:net,streets:g)
            for delta:Float in [0,-8,8,-16,16,-25,25] {
                if let parking=try? check.proposal(q+[delta,0],size:.regular) {
                    let edit=BikeEdit(site:parking,install:true)
                    if edit.apply(to:&c.town,reverse:false){break}
                }
            }
        }
        guard let b=c.town.cycling?.bays.first,let surface=b.strip,(c.town.cycling?.bays.count ?? 0)>=4 else{throw Violation("bikeNoRoom")}
        c.town.serviceBikes()
        c.town.recordOutlook(g)
        c.rig.camera=Camera(focus:surface.center+[0,0.87,0],yaw:2.669,pitch:0.38,range:15.4)
        c.rig.marks=[c.rig.camera,Camera(focus:[-132,9,-28],yaw:0.285,pitch:0.65,range:264),
                     Camera(focus:[333,11,-33],yaw:-0.25,pitch:0.729,range:311),
                     Camera(focus:[-156,7,7],yaw:1.248,pitch:0.143,range:61),
                     Camera(focus:[-12,8,-32],yaw:0.033,pitch:1.03,range:958)]
        for kind in [Use.kindergarten,.middleSchool,.courthouse] {
            guard let site=c.town.lots.first(where:{$0.kind==kind}) else{throw Violation("badFile")}
            c.rig.marks.append(overview(site,c,g))
        }
        return c
    }
    private static func overview(_ site:Lot,_ c:City,_ g:StreetGraph)->Camera {
        let elevation=site.buildingGrade(c.land,on:g)+Float(site.kind.floors)*1.72
        let yaw=atan2(-site.tangent.y,site.tangent.x)
        let school=site.kind.daySchool
        let range=max(site.footprint.x*1.19,site.footprint.y*1.31)
        return Camera(focus:xyz(site.center,elevation),yaw:yaw+(school ? 0.43:0.31),
                      pitch:school ? 0.53:0.364,range:range)
    }
    static func morning(_ c:inout City)throws {
        let net=try Network(c.plan,land:c.land),graph=StreetGraph(c.plan,net)
        while c.town.hour%24 != 7 {
            try c.advanceClock(graph,network:net)
        }
        // Advance the same fixed traffic step and calendar used in play.
        for _ in 0..<680 {
            _=c.calendar.advance(2);c.tick+=2
            c.tickTraffic(0.08,graph)
        }
        let onStreet=c.traffic.running
        let t=c.town
        print("Service · energy \(t.power) / \(t.load) · water \(t.water) / \(t.demand) · wards \(t.outlook?.districts.map(\.residents) ?? [])")
        for l in t.lots where l.kind.governmentFacility || l.kind.daySchool {
            print("\(l.kind) · staff \(l.workers)/\(l.jobs) · utilities \(l.reliability) · learners \(l.settlement?.enrolled ?? 0) · output \(l.governmentOutput(t.hour,budget:t.budget))")
        }
        if let school=onStreet.first(where:{$0.driver?.street?.lead.dress != nil && $0.driver?.street?.lead.dress != .casual}) {
            let p=school.position
            let yaw=atan2(-school.dir.x,school.dir.y)
            c.rig.marks[3]=Camera(focus:p+[0,0.93,0],yaw:yaw+0.896,pitch:0.209,range:7.18)
        }
        print("Morning · \(c.town.population) residents · \(c.town.cycling?.bays.count ?? 0) bays · \(c.town.cycling?.claims.count ?? 0) reservations · \(onStreet.count) trips on street")
    }
    @MainActor static func run(_ d:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(d,args)
        var c=try build()
        try morning(&c)
        let dest=lens.root.appendingPathComponent("Southbank.fel")
        try WorldFile.write(c,to:dest)
        let read=try WorldFile.read(dest)
        guard read.town.cycling?.valid==true,read.town.cycling==c.town.cycling,
              read.people.validReservations,read.rig.marks.count==PlayableCity.southbank.views.count,
              read.town.lots.filter({$0.kind.daySchool && ($0.settlement?.enrolled ?? 0)>0}).count==4,
              read.town.lots.filter({$0.kind.governmentFacility && $0.workers>0}).count==3,
              read.town.cycling?.claims.isEmpty==false,
              read.traffic.running.contains(where:{$0.driver?.street?.lead.dress != nil && $0.driver?.street?.lead.dress != .casual})
              else{throw Violation("badFile")}
        if lens.keys.contains("archive-only") {return}
        let world=try BuiltWorld(read)
        for (i,name) in ["hire","primary","secondary","morning","plan","nursery","junior","court"].enumerated() {
            try lens.take(name,read,world,read.rig.marks[i])
        }
        for site in read.town.lots where site.kind.governmentFacility {
            let focus=xyz(site.center,site.buildingGrade(read.land,on:world.streets)+Float(site.kind.floors)*1.71)
            let yaw=atan2(-site.tangent.y,site.tangent.x)
            let camera=Camera(focus:focus,yaw:yaw+0.41,pitch:0.329,range:site.footprint.x*1.364)
            try lens.take(site.kind.rawValue,read,world,camera,sun:3.77)
        }
        var checked=read
        var council=checked.town.cityPolicy
        council.cycles=CyclePolicy(cameras:true,airWatch:true)
        checked.town.council=council
        checked.town.surveyStreets(world.streets)
        checked.flyTrafficPatrol(world.streets)
        if let posts=checked.town.watch?.posts,let at=posts.min(by:{
            distance_squared($0.position.plane,V2(-160,0))<distance_squared($1.position.plane,V2(-160,0))}) {
            let yaw=atan2(at.axis.x,at.axis.y)
            let camera=Camera(focus:at.position+xyz(-perp(at.axis)*1.5,4.08),yaw:yaw+0.46,pitch:0.194,range:9.79)
            try lens.take("traffic-monitor",checked,world,camera)
        }
    }
}
