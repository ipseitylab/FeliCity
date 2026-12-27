import Foundation
import FelicityContracts
import simd
import Testing
@testable import Felicity

@Suite(.serialized)
struct StreetLifeTests {
    func walk(_ id:Int=8,_ age:Int=32,_ mode:SmallVehicle = .foot)->Move {
        var m=Move(route:[V3(0,0,-4),V3(0,0,9)],road:1,rate:1.6,kind:mode.riding ? 9:4,length:13,destination:3,origin:2)
        m.driver=DriverState(id:1,passengerID:id,street:StreetParty(lead:.init(id,age),mode:mode))
        m.guide=Itinerary(user:mode.riding ? .cyclist:.pedestrian,distance:13)
        return m
    }
    func joint(_ rows:[V4],_ bone:Int,_ v:V3)->V3 {
        let a=rows[3*bone],b=rows[3*bone+1],c=rows[3*bone+2]
        return a.xyz3*v.x+b.xyz3*v.y+c.xyz3*v.z+V3(a.w,b.w,c.w)
    }
    @Test func finiteFacesAndCorrectJointRanges()throws {
        var mesh=PersonMesh(),counts=[Int]()
        for model in StreetMesh.allCases {
            counts.removeAll(keepingCapacity:true)
            for level in 0..<4 {
                let n=mesh.indices.count
                mesh.build(model,level:level)
                counts.append(mesh.indices.count-n)
            }
            #expect(counts[0]>counts[3] && counts[3]>0,"\(model) \(counts)")
        }
        let invalid=mesh.vertices.filter{v in
            let n=Int(v.n.w)
            return !v.p.x.isFinite || !v.p.y.isFinite || !v.p.z.isFinite || !v.n.x.isFinite ||
                abs(length(v.n.xyz3)-1)>0.02 || (n&31)>=16 || ((n>>5)&31)>=16
        }
        #expect(invalid.isEmpty)
        #expect(mesh.indices.allSatisfy{Int($0)<mesh.vertices.count})
        let bytes=mesh.vertices.count*32+mesh.indices.count*4
        print("All street models \(bytes) bytes, \(mesh.indices.count/3) indexed triangles across LODs")
        #expect(bytes<21_000_000)
    }
    @Test func palmsAndPedalsTrackCloth()throws {
        for mode in [SmallVehicle.shared,.bicycle,.kickScooter,.motorcycle,.electric] {
            let actor=StreetActor(.init(19,32),mode:mode)
            var m=walk(19,32,mode)
            var maxHand:Float=0,maxFoot:Float=0
            for k in 0..<64 {
                m.distance=Float(k)*0.079
                let pose=RollingPose(m,mode,blend:0.75)
                var rider=Array(repeating:V4.zero,count:50),cycle=rider
                rider.withUnsafeMutableBufferPointer{pose.rider($0,actor:actor,time:Float(k)*0.1)}
                cycle.withUnsafeMutableBufferPointer{pose.bicycle($0,id:19,courier:false)}
                for i in 0...1 {
                    let s:Float=i==0 ? -1:1
                    let hand=joint(rider,8+i*6,WalkPose.wrist(s)+[0,-0.055,0.003])
                    let grip=joint(cycle,3,pose.rig.grip(s))
                    maxHand=max(maxHand,distance(grip,hand))
                    let foot=joint(rider,5+i*6,WalkPose.ankle(s)+[0,-0.079,0.084])
                    let contact=joint(cycle,5+i,pose.rig.pedal(s,0))
                    maxFoot=max(maxFoot,distance(foot,contact))
                }
            }
            #expect(maxHand<0.001 && maxFoot<0.012)
        }
    }
    @Test func familyAndCaneContacts()throws {
        var m=walk()
        let party=StreetParty(lead:.init(6,37),companion:.init(9,5),partner:.init(10,35),journey:.outing,stop:3)
        var gap:Float=0
        for k in 0..<48 {
            m.distance=Float(k)*0.051
            var palms=[V3]()
            for i in 0..<3 {
                let a=try #require(party.actor(i,back:false))
                let pose=WalkPose(m,blend:1,id:a.person.id,clock:3,actor:a)
                var rows=Array(repeating:V4.zero,count:50)
                rows.withUnsafeMutableBufferPointer{pose.write(m,blend:1,into:$0)}
                for j in 0...1 {
                    let s:Float=j==0 ? -1:1
                    palms.append(joint(rows,8+j*6,WalkPose.wrist(s)+[0,-0.055,0.003]))
                }
            }
            gap=max(gap,distance(palms[1],palms[2]),distance(palms[3],palms[4]))
        }
        #expect(gap<0.001)
        let old=StreetActor(.init(16,78),mode:.cane)
        let a=old.cane(phase:0.12,step:0.847,effort:1),b=old.cane(phase:0.27,step:0.847,effort:1)
        #expect(abs(a.foot.z-b.foot.z-0.15*0.847*old.person.size)<0.001)
        #expect(abs(length(a.foot-a.hand)-length(b.foot-b.hand))<0.001)
    }
}

extension StreetLifeTests {
    func familyFixture(age:Int=7)throws->(City,StreetGraph) {
        let land=flatLab()
        var c=City(land:land,plan:Plan(),town:Town(sandbox:true))
        try c.plan.make(.straight,[[-230,0],[230,0]],.preset(.street),land)
        let net=try Network(c.plan,land:land),graph=StreetGraph(c.plan,net)
        try c.town.zone([-112,16],as:.apartment,in:0,net:net,streets:graph,land:land,instant:true,edition:.local)
        try c.town.zone([-44,16],as:.park,in:0,net:net,streets:graph,land:land,instant:true,edition:.district)
        try c.town.zone([32,16],as:.kindergarten,in:0,net:net,streets:graph,land:land,instant:true,edition:.district)
        for i in c.town.lots.indices {c.town.lots[i].residents=i==0 ? 3:0;c.town.lots[i].workers=0}
        c.town.hour=30;c.town.reconcile()
        c.census.serial=3;c.census.arrivals=3
        let father=Resident(1,1,0,36*365,12000,3,93,1)
        let mother=Resident(2,1,0,35*365,12000,4,91,1)
        let child=Resident(3,1,0,Int32(age*365),12000,0,94,1)
        c.people=[father,mother,child]
        guard c.reconcilePeople(graph) else{throw Violation("family")}
        return (c,graph)
    }
    func book(_ city:inout City,_ g:StreetGraph,person:Int,from:Int=0,to:Int=1,purpose:Int=4)throws->StreetParty {
        let home=city.town.lots[from],place=city.town.lots[to]
        let a=try #require(g.address(home)),b=try #require(g.address(place))
        let start=city.traffic.nextVehicle ?? 1
        var busy=city.traffic.assignedPeople
        let ok=city.traffic.streetTrip(city.people[person],people:city.people,start:home,destination:place,
                             from:a,to:b,mode:1,purpose:purpose,meters:distance(home.center,place.center),
                             town:city.town,graph:g,closed:[],land:city.land,progress:0,busy:&busy)
        try #require(ok)
        city.holdPassengers(since:start)
        return try #require(city.traffic.running.last?.driver?.street)
    }
    @Test func realFamilyRollReturnedAndCancelled()throws {
        var (city,g)=try familyFixture()
        let group=try book(&city,g,person:0)
        #expect(group.journey == .outing && group.mode == .foot)
        #expect(group.companion?.id==3 && group.partner?.id==2)
        #expect(city.traffic.assignedPeople==Set([1,2,3]))
        for id in 1...3 {#expect((city.people.card(id)?.flags ?? 0)&2==2)}
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(city,to:file)
        var read=try WorldFile.read(file)
        #expect(read.traffic.running.first?.driver?.street==group)
        city.traffic.resetFlow();city.ingestReceipts()
        #expect(city.traffic.assignedPeople.isEmpty)
        for id in 1...3 {#expect((city.people.card(id)?.flags ?? 0)&2==0)}
        var stopped=false
        for _ in 0..<2700 where !read.traffic.running.isEmpty {
            read.tickTraffic(0.1,g)
            if let d=read.traffic.running.first?.driver,d.dwell>0 {stopped=true}
        }
        read.ingestReceipts()
        #expect(stopped && read.traffic.running.isEmpty)
        for id in 1...3 {
            let card=try #require(read.people.card(id))
            #expect(card.flags&2==0 && card.location==1)
        }
    }
    @Test func escortPickupAndStroller()throws {
        var (city,g)=try familyFixture(age:4)
        let drop=try book(&city,g,person:2,to:2,purpose:2)
        #expect(drop.journey == .dropOff && drop.companion != nil && drop.lead.dress == .nursery)
        #expect(drop.actor(1,back:false) != nil && drop.actor(1,back:true)==nil)
        for _ in 0..<4400 where !city.traffic.running.isEmpty {city.tickTraffic(0.1,g)}
        city.ingestReceipts()
        #expect(city.people.card(3)?.location==3 && city.people.card(1)?.location==1)
        let pickup=try book(&city,g,person:2,from:2,to:0,purpose:5)
        #expect(pickup.journey == .collect && pickup.actor(1,back:false)==nil && pickup.actor(1,back:true) != nil)
        for _ in 0..<4400 where !city.traffic.running.isEmpty {city.tickTraffic(0.1,g)}
        city.ingestReceipts()
        #expect(city.people.card(3)?.location==1 && city.people.card(1)?.location==1)
        var (baby,streets)=try familyFixture(age:1)
        let push=try book(&baby,streets,person:0)
        #expect(push.mode == .buggy && push.companion?.age==1)
    }
}
