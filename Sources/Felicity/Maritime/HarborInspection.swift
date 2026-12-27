import Foundation
import simd
import Metal
import FelicityContracts

/// A standard DEM project. The player tools and the scenario share the same
/// wharf validator, survey, port accounts, traffic, utilities and save codec.
enum HarborInspection {
    static func coast(turn:Bool=false)throws->Land {
        let n=513
        var raw=[UInt16](repeating:0,count:n*n)
        let spec=MapManifest("org.felicity.coastlab",names:["en":"East Shoal","zh-Hans":"东屿港"],
                             form:.heightfield,seed:96327,latitude:30,canopy:0.57,architecture:.asian,
                             start:[-348,-213],heights:n,minimum:-36,maximum:110)
        for i in raw.indices {
            let pos=V2(Float(i%n),Float(i/n))*64-WorldScale.half
            let x=turn ? -pos.y:pos.x,z=turn ? pos.x:pos.y
            let island=smooth((abs(z)-1830)/1460)
            let offset=island*(sin(z*0.003)*794+sin(z*0.0013)*1420)
            let inland=smooth((-x-975)/2341)
            let rock=sin(x*0.0011+z*0.00183)*sin(x*0.0021-z*0.00138)
            let plateau:Float=3.35+0.18*sin(z/154)+inland*(49+33*rock)
            let surface=mixF(plateau,-24.35+4*rock,smooth((x-offset)/64))
            raw[i]=UInt16(clamp((surface-spec.minimum)/(spec.maximum-spec.minimum),0,1)*65535)
        }
        return try SurveySheet(spec,raw:raw).ground()
    }
    static func city(populate:Bool=true)throws->City {
        let land=try coast()
        var c=City(land:land,plan:Plan(),town:Town(sandbox:true))
        let zValues:[Float]=[-885,-732,-579,-426,-273,-120,120,282,444,606,768,930,1092,1254,1416,1578,1740]
        try layout(&c.plan,on:land,populate:populate,streets:zValues)
        let net=try Network(c.plan,land:land),g=StreetGraph(c.plan,net)
        try terminal(&c,net:net,graph:g,land:land)
        if populate {try populateHarbor(&c,net:net,g:g,land:land,zValues:zValues)}
        return c
    }
    // Keep construction of the base network, terminal and the populated
    // district on separate frames. A blank port needs only the first two.
    private static func layout(_ plan:inout Plan,on land:Land,populate:Bool,streets zValues:[Float])throws {
        var lane=Section.preset(.street)
        lane.trees=false;lane.lamps=true
        var boulevard=Section.preset(.avenue);boulevard.lamps=true;boulevard.trees=true
        try plan.make(.straight,[[-84,-1160],[-84,1810]],boulevard,land)
        if populate {
            for z in zValues {try plan.make(.straight,[[-930,z],[-84,z]],abs(z)==120 ? boulevard:lane,land)}
            for x:Float in [-930,-720,-470,-246] {try plan.make(.straight,[[x,-885],[x,1740]],lane,land)}
            var deck=Section.preset(.street)
            deck.profile = .bridge;deck.elevation=1.77
            try plan.make(.straight,[[369,1254],[369,1664]],deck,land)
            for z:Float in [1254,1664] {
                try plan.make(.straight,[[-84,z],[369,z]],deck,land)
            }
            var track=Section.preset(.rail);track.lamps=false
            try plan.make(.straight,[[-151,-1560],[-151,78]],track,land)
        }
    }
    private static func terminal(_ c:inout City,net:Network,graph:StreetGraph,land:Land)throws {
        try c.town.zone([-56,0],as:.port,in:0,net:net,streets:graph,land:land,instant:true,edition:.regional)
        let w=c.wharf(at:[4,0],kind:.oceanTerminal,port:1,bearing:0,automatic:false)
        _=try c.buildPort(c.marineWork(w,net:net))
        _=try c.buildPort(c.directServices(w,net:net))
    }
    private static func populateHarbor(_ c:inout City,net:Network,g:StreetGraph,land:Land,zValues:[Float])throws {
        func site(_ key:Use,_ p:V2,_ edition:BuildingEdition = .district)throws {
            try c.town.zone(p,as:key,in:0,net:net,streets:g,land:land,instant:true,edition:edition)
        }
        try site(.port,[-54,1498],.district)
        try site(.works,[-333,1396])
        try site(.organic,[-380,1396])
        _=try c.buildPort(.specialization(3,nil,.fishCannery))
        _=try c.buildPort(.specialization(4,nil,.seafoodHall))
        _=try c.buildPort(c.bridgeWork(at:[369,1470],design:.doubleBascule,radius:36,net:net))
        func quay(_ type:WharfKind,_ x:Float,_ z:Float,port:Int=2)throws->Wharf {
            let part=c.wharf(at:[x,z],kind:type,port:port,bearing:0,automatic:type == .railGantry)
            do{_=try c.buildPort(c.marineWork(part,net:net))}
            catch{throw Violation("\(type.rawValue) • \(error)")}
            return part
        }
        let fishing=try quay(.fishingDock,4,1470)
        _=try quay(.netFarm,154,1546)
        _=try quay(.armourMole,206,1407)
        _=try quay(.harborLight,265,1407)
        _=try quay(.publicPier,4,1561)
        _=try quay(.coldStore,-37,1360)
        _=try quay(.railGantry,-179,-20,port:1)
        _=try c.buildPort(c.routeShip(from:fishing,via:[[554,1470],[773,1540]],net:net))
        let types:[Use]=[.power,.waterworks,.treatment,.transformer,.police,.fire,.garbage,.heating,.telecom,.post,.maintenance,.station,.clinic,.school]
        let mix:[Use]=[.apartment,.mixed,.works,.warehouse,.retail,.eco,.office,.mixed,.apartment,.works,.affordable,.tower,.rowhouse,.organic,.department,.office,.warehouse]
        var i=0
        for z in zValues {for side:Float in [-1,1] {
            for x in stride(from:Float(-885),through:-190,by:44) {
                let j=i%47,k=j<types.count ? types[j]:mix[(7*i)%mix.count]
                do {try site(k,[x,z+side*27]);i+=1}catch{continue}
            }
        }}
        c.town.serviceSites(on:net,streets:g,land:land)
        c.town.networkUpkeep=c.plan.upkeep
        c.town.prepareTransit(graph:g)
        for _ in 0..<23 {try c.town.step(g,land:c.land)}
        c.reconcilePeople(g)
        c.rig.camera=Camera(focus:[806,11,15],yaw:1.21,pitch:0.51,range:957)
        c.rig.marks=[c.rig.camera,Camera(focus:[408,12,0],yaw:1.35,pitch:0.83,range:2208),
            Camera(focus:[921,24,0],yaw:0.62,pitch:0.28,range:201),
            Camera(focus:[103,4,1478],yaw:0.93,pitch:0.65,range:260),
            Camera(focus:[369,7,1470],yaw:-0.89,pitch:0.49,range:158)]
    }

    @MainActor static func shipping(_ device:MTLDevice,args:[String])throws {
        var c=try city(populate:false)
        let lens=try FieldCamera(device,args,width:2520,height:1575)
        guard var h=c.town.harbor else{throw Violation("invalidHarbor")}
        h.services=h.services.filter{$0.bay==3}
        var vessel=h.services[0]
        vessel.apron=0;vessel.stage = .sailingOut;vessel.distance=684
        vessel.speed=11.6;vessel.payload=5300;vessel.loaded=5300
        h.services[0]=vessel;c.town.harbor=h
        c.town.exchange.mined=5300
        let note=SeaNote(line:vessel.id,stage:.outboundHull)
        c.town.exchange.incoming=[Shipment(source:1,destination:0,amount:5300,item:.textiles,due:20,serial:1,
                 state:.held,created:0,port:c.town.gateways?.first?.id,sea:note)]
        try c.town.validatePortLinks()
        c.rig.camera=Camera(focus:xyz(vessel.position,15),yaw:-0.68,pitch:0.248,range:281)
        let world=try BuiltWorld(c)
        try lens.take("hull",c,world,c.rig.camera)
        let bow=xyz(vessel.position+V2(114,0),11)
        try lens.take("stem",c,world,Camera(focus:bow,yaw:-0.72,pitch:0.205,range:79))
        try lens.take("aft",c,world,Camera(focus:xyz(vessel.position-V2(129,0),14),yaw:1.94,pitch:0.41,range:49))
        try lens.take("deck",c,world,Camera(focus:xyz(vessel.position-V2(98,0),26),yaw:-0.91,pitch:0.34,range:84))
        try lens.take("boxes",c,world,Camera(focus:xyz(vessel.position+V2(35,18),18),yaw:-0.59,pitch:0.21,range:37))
        try lens.take("wake",c,world,Camera(focus:xyz(vessel.position-V2(97,0),9),yaw:2.2,pitch:0.36,range:210))
        try lens.take("aerial",c,world,Camera(focus:xyz(vessel.position,13),yaw:-0.54,pitch:0.604,range:306))
    }
    @MainActor static func run(_ device:MTLDevice,args:[String])throws {
        if args.contains("ship-study") {try shipping(device,args:args.filter{$0 != "ship-study"});return}
        let lens=try FieldCamera(device,args)
        var c=try city()
        let g=try BuiltWorld(c)
        var sawShips=false,overhead=false,opened=false
        for i in 0..<66 {
            _=try c.advanceClock(g.streets,stepSeconds:1.5,network:g.net)
            let h=c.town.waterfront
            if !sawShips,h.services.filter({$0.atTerminal && $0.apron==1}).count==7,
               h.services.contains(where:{$0.lifts != nil}){
                try lens.take("dockside",c,g,Camera(focus:[882,18,44],yaw:1.63,pitch:0.55,range:1653))
                try lens.take("intake",c,g,Camera(focus:[886,18,10],yaw:1.09,pitch:0.49,range:429))
                sawShips=true
            }
            if !overhead,let ship=h.services.first(where:{$0.lifts?.contains(where:{$0.progress>7 && $0.progress<21})==true}),
               let task=ship.lifts?.first(where:{$0.progress>7 && $0.progress<21}),
               let w=h.parts.first(where:{$0.id==ship.berth}){
                let p=w.apron(ship.bay)+w.axis*task.agv+perp(w.axis)*task.lateral
                try lens.take("transfer",c,g,Camera(focus:xyz(p,8),yaw:0.83,pitch:0.346,range:34))
                overhead=true
            }
            if !opened,h.bridges.contains(where:{$0.clear}){
                try lens.take("drawbridge",c,g,c.rig.marks[4]);opened=true
            }
            if i%8==0 || i==65 {
                let l=c.town.lots[0],port=c.town.waterfront
                print("Hour \(c.town.hour) • city \(c.town.population), port staff \(l.workers)/\(l.jobs), electric \(l.delivery?.electric ?? -1), data \(l.delivery?.signal ?? -1), \(port.records.autoBoxes) boxes, at sea \(port.services.filter(\.atSea).count), jobs \(port.services.reduce(0){$0+($1.lifts?.count ?? 0)})")
            }
        }
        let archive=lens.root.appendingPathComponent("EastShoal.fel")
        try WorldFile.write(c,to:archive,mode:.compact)
        let restored=try WorldFile.read(archive)
        guard restored.town.harbor==c.town.harbor,restored.town.exchange.incoming==c.town.exchange.incoming else{throw Violation("harbor restore")}
        c=restored
        let world=try BuiltWorld(c)
        guard world.geometry.moving.dynamic.count>30 else{throw Violation("span geometry")}
        for (i,name) in ["stevedore","seven","gantry","fishing","bridge"].enumerated(){
            try lens.take(name,c,world,c.rig.marks[i])
        }
        try lens.take("quay",c,world,Camera(focus:[914,15,41],yaw:1.88,pitch:0.39,range:92))
        try lens.take("dusk",c,world,c.rig.camera,sun:0.72)
        print("Active berth inspection • seven \(sawShips) • container transfer \(overhead) • span up \(opened) • signed railway freight \(c.town.waterfront.records.railFreight)")
        guard c.town.waterfront.records.autoBoxes>0 && sawShips && overhead && opened else {throw Violation("no active cranes")}
        print("Port archive • \(c.town.waterfront.parts.count) modules • \(c.town.waterfront.services.count) certified courses • inventory \(c.town.exchange.stock(c.town.lots)) • net drift \(c.town.exchange.balance-c.town.exchange.stock(c.town.lots))")
    }
}
