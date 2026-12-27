import Foundation
import simd
import FelicityContracts

/// An empty survey, authored landscape and generated settlement enter the game
/// through the same network and economy construction path.
enum CityGenerator {
    struct Prepared:Sendable {
        var city:City
        var network:Network
        var graph:StreetGraph

        func buildWorld()throws->BuiltWorld {
            try Task.checkCancellation()
            return BuiltWorld(network:network,geometry:try Geometry(city,net:network),streets:graph)
        }
    }
    static func layout(blocks:Int)throws->Prepared {
        try layout(SurveySheet(MapCatalogue.standard(blocks)))
    }
    static func layout(_ project:MapProject,sandbox:Bool=false,seedTraffic:Bool=true)throws->Prepared {
        try layout(project.survey(),sandbox:sandbox,backdrop:project.backdrop?.city,seedTraffic:seedTraffic)
    }
    static func layout(_ sheet:SurveySheet,sandbox:Bool=false,backdrop:City?=nil,seedTraffic:Bool=true)throws->Prepared {
        try Task.checkCancellation()
        let survey=Subdivision(sheet.manifest)
        if survey.blocks==0 || backdrop != nil {
            return try startSurvey(sheet,sandbox:sandbox,backdrop:backdrop,seedTraffic:seedTraffic)
        }
        // Release the large road, parcel and transit scratch frame before
        // household reconciliation traverses services and transit entrances.
        var prepared=try settlement(sheet,survey:survey,sandbox:sandbox)
        try populate(&prepared.city,graph:prepared.graph,seedTraffic:seedTraffic)
        return prepared
    }

    private static func municipalStart(_ spec:MapManifest,sandbox:Bool)->Town {
        var t=Town(sandbox:sandbox)
        t.environment.startClimate(spec,hour:11);t.environment.solarClock=true
        return t
    }

    static func startSurvey(_ sheet:SurveySheet,sandbox:Bool,backdrop:City?,seedTraffic:Bool)throws->Prepared {
        let spec=sheet.manifest
        var c=backdrop ?? City(land:sheet.ground(),plan:Plan())
        c.land.region.datum=sheet
        var t=municipalStart(spec,sandbox:sandbox)
        t.hour=11
        let p=spec.start
        c.rig.camera=Camera(focus:xyz(p,max(0,c.land.h(p))),yaw:0.32,pitch:0.66,range:820)
        let (network,graph)=try c.plan.foundingRoads(spec,land:c.land,town:&t,authored:backdrop != nil)
        t.gateways=c.plan.gatesWithBoundary(backdrop?.town.gateways ?? c.plan.linkBorders(spec),
                                             priorNextID:backdrop?.plan.nextID)
        guard OutsideLink.withinCapacity(t.gateways) else{throw Violation("capacity")}
        t.networkUpkeep=c.plan.upkeep
        c.town=t
        if backdrop==nil,let hub=c.plan.roads.lazy.compactMap({$0.crossOrders?.first?.anchor}).first {
            // Frame the founding block and the way into town together.
            let delta=hub-p,focus=p+delta*0.44
            c.rig.camera=Camera(focus:xyz(focus,max(0,c.land.h(focus))),yaw:atan2(delta.y,delta.x)+0.25,
                                pitch:0.74,range:max(1120,length(delta)*1.22+300))
        }
        if seedTraffic {c.traffic.primeHighways(graph,town:t)}
        return Prepared(city:c,network:network,graph:graph)
    }

    struct DistrictRoads {
        var addresses=[Int:[(id:Int,extent:ClosedRange<Int>)]]()
        var parallel=Set<Int>()
        var avenues=Set<Int>()
        var busSections=[Int]()
        var railID=0
    }

    /// Both the map picker and city creation stop at this same set of road
    /// alignments before any zoning, residents or vehicles are generated.
    static func districtRoads(_ spec:MapManifest,survey:Subdivision,land:inout Land,plan:inout Plan)throws->DistrictRoads {
        let blocks=survey.blocks,main=survey.main,nodes=Subdivision.nodes
        survey.inlet(&land)
        var district=DistrictRoads()
        for axis in 0...1 {
            for i in 0...blocks {
                try Task.checkCancellation()
                let major=(i-main)%5==0 || i==0 || i==blocks
                var s=Section.preset(major ? .avenue:.street)
                let spine=i==main
                s.trees=major || i%3==0
                if spine {
                    s.parts=[Strip(.sidewalk),Strip(.bus,direction:-1),Strip(.drive,direction:-1),Strip(.drive,direction:-1),
                             Strip(.green),Strip(.drive),Strip(.drive),Strip(.bus),Strip(.sidewalk)]
                    s.walk=false;s.median=false
                } else if !major && i%4==1 {
                    s.parts=[Strip(.sidewalk),Strip(.nonMotor,direction:-1,width:1.9),Strip(.parking,direction:-1),
                        Strip(.drive,direction:-1),Strip(.drive),Strip(.parking),Strip(.nonMotor,width:1.9),Strip(.sidewalk)]
                    s.walk=false;s.median=false
                }
                for extent in survey.grid(axis,i) {
                    let id=plan.nextID
                    if axis==0 {district.parallel.insert(id)}
                    if major {district.avenues.insert(id)}
                    if spine {district.busSections.append(id)}
                    let line=(nodes*extent.lowerBound...nodes*extent.upperBound).map{k in
                        let t=Float(k)/Float(nodes)
                        return axis==0 ? survey.point(t,Float(i)):survey.point(Float(i),t)
                    }
                    let data=survey.profile(Alignment.grade(line,s,land),line,axis,i)
                    plan.add(data,s)
                    district.addresses[axis*100+i,default:[]].append((id,extent))
                }
            }
        }
        // The eastern connection is an elevated commuter and freight viaduct.
        var rail=Section.preset(.rail);rail.profile = .bridge;rail.elevation=7.8
        let track=(0...blocks*nodes).map{k in survey.point(Float(blocks)+0.36,Float(k)/Float(nodes))}
        district.railID=plan.nextID
        plan.add(survey.profile(Alignment.grade(track,rail,land),track,1,main),rail)
        try plan.addBorderRoutes(spec,land:land)
        try plan.startRegionalRoad(land:land,start:survey.center,preferred:district.busSections.first)
        return district
    }

    private static func settlement(_ sheet:SurveySheet,survey:Subdivision,sandbox:Bool)throws->Prepared {
        let spec=sheet.manifest,blocks=survey.blocks,origin=survey.center
        var c=City(land:sheet.ground(),plan:Plan())
        c.land.region.datum=sheet
        var t=municipalStart(spec,sandbox:sandbox)
        let nodes=Subdivision.nodes
        let roads=try districtRoads(spec,survey:survey,land:&c.land,plan:&c.plan)
        let local=c.land,main=survey.main
        let addresses=roads.addresses,parallel=roads.parallel,avenues=roads.avenues
        let busSections=roads.busSections,railID=roads.railID
        var network=try c.plan.regionalAccess(land:local,start:origin,preferred:busSections.first).network
        var programs=[JunctionSettings]()
        for i in network.junctions.indices {
            let j=network.junctions[i]
            if j.arms.count<=2 {continue}
            let major=j.arms.filter{avenues.contains($0.road)}
            var rule=j.settings
            if !major.isEmpty {
                let mainID=major[0].road,point=survey.inverse(j.center.plane-origin)
                let green=Int((parallel.contains(mainID) ? point.x:point.y)/13.6)
                let split=Set(j.arms.compactMap{a in a.lampLayout?.split==true ? a.id:nil})
                var program=SignalProgram.street(j.arms,split:split,duration:56,offset:-green,coordinated:true)
                program.group=mainID;rule.signal=program
            } else {
                for arm in j.arms {
                    rule.modify(arm.id){a in a.priority=parallel.contains(arm.road) ? .regular:.giveWay}
                }
            }
            programs.append(rule);network.junctions[i].active=rule
        }
        c.plan.junctionSettings=programs
        let g=StreetGraph(c.plan,network)
        try t.establishGovernment(near:origin,network:network,streets:g,land:local)
        try seedParcels(&t,survey:survey,plan:c.plan,network:network,local:local,addresses:addresses)
        t.serviceSites(on:network,streets:g,land:c.land)
        var through=c.plan.gatesWithBoundary([])
        through.append(OutsideLink(id:through.count+1,mode:.passengerRail,road:railID,far:false))
        if let warehouse=t.lots.first(where:{$0.kind == .warehouse && survey.inverse($0.center-origin).x>survey.span*0.36}) {
            through.append(OutsideLink(id:through.count+1,mode:.freightTerminal,road:railID,far:true,terminal:warehouse.id))
        }
        let authored=c.plan.linkBorders(spec,offset:through.count)
        let gateways=through.filter{gate in !authored.contains{$0.mode==gate.mode && $0.road==gate.road}}
        t.gateways=gateways+authored
        t.networkUpkeep=c.plan.upkeep
        t.population=t.lots.reduce(0){$0+$1.residents}
        t.employed=t.lots.reduce(0){$0+$1.workers}
        t.xp=Int(t.population)+t.lots.count*10
        t.seedGrowth()
        for id in busSections+[railID] where spec.layout.transit {
            let r=c.plan.roads[id-1],step=max(2,blocks/9)
            let points=stride(from:0,to:blocks,by:step).filter{id==busSections[0] || !survey.quays || $0<survey.near || $0>=survey.far}.map{r.path[$0*nodes+nodes/2].plane}
            let mode:TransitKind=id==railID ? .train:.bus
            guard points.count>=2 else{continue}
            var line=Line(id:t.lineID,mode:mode,stops:points,vehicles:mode == .train ? 4:10,
                          fare:mode == .train ? 280:90,paint:[0x228576,0x284767,0xb96c36][(t.lineID-1)%3])
            if mode == .bus {
                guard let profile=BusPlatforms.Survey(r,network) else{continue}
                let bindings=points.compactMap{profile.snap($0,travel:points.last!-points[0],network:network)}
                guard bindings.count>=2 else{continue}
                line.callsAt=bindings.map(\.0);line.stops=bindings.map(\.1)
                var table=BusPlatforms(c.plan.roads)
                line.checkCalls(&table,g,t,local,network:network)
            }
            t.lines.append(line);t.lineID+=1
        }
        t.planMetro(survey,c.land,network)
        try Task.checkCancellation()
        try t.step(g,land:c.land)
        try Task.checkCancellation()
        c.town=t
        c.rig.camera=Camera(focus:xyz(origin,max(0,c.land.h(origin))+19),yaw:0.44+spec.layout.degrees*Float.pi/180,pitch:0.58,range:1080)
        if survey.quays {
            c.rig.camera=Camera(focus:xyz(survey.point(Float(main)-2,Float(main)+0.5),53),yaw:0.34+spec.layout.degrees*Float.pi/180,pitch:0.31,range:734)
        }
        return Prepared(city:c,network:network,graph:g)
    }

    private static func populate(_ c:inout City,graph:StreetGraph,seedTraffic:Bool)throws {
        guard c.reconcilePeople(graph),c.people.audit(serial:c.census.serial) else{throw Violation("populationDrift")}
        try c.town.validate()
        if seedTraffic {c.traffic.primeHighways(graph,town:c.town)}
    }

    // Keep generator scratch storage out of the subsequent service,
    // transit and household planning calls on the worker thread.
    private static func seedParcels(_ t:inout Town,survey:Subdivision,plan:Plan,network:Network,local:Land,
                                    addresses:[Int:[(id:Int,extent:ClosedRange<Int>)]])throws {
        let blocks=survey.blocks,main=survey.main,nodes=Subdivision.nodes
        t.development=survey.metropolitan ? Set(Research.allCases.map(\.rawValue)):["gridTech","roadTech"]
        t.hour=31
        t.environment.solarClock=true
        t.environment.aquifer=560000
        let publicSites:[Use]=[
            .power,.waterworks,.transformer,.waterworks,.clinic,.school,.fire,.park,.police,.garbage,
            .station,.maintenance,.school,.university,.park,.treatment,.heating,.telecom,.post,.waterworks,
            .solar,.wind,.shelter,.garage,.park,.telecom,.stadium,.bank,.park,.power,
            .waterworks,.heating,.telecom,.garbage,.school,.park,.station,.clinic,.police,.fire]
        let homes:[Use]=[.tower,.tower,.apartment,.affordable,.mixed,.apartment,.tower,.eco,.rowhouse,.tower]
        let trades:[Use]=[.corporate,.retail,.finance,.office,.department,.tech,.corporate,.works,.hotel,
                          .warehouse,.office,.retail,.corporate,.works,.tech,.leisure,.office,.department,.organic,.works]
        var index=0
        var grid=[Int:[V2]]()
        let reserved=t.lots.map(Plot.init)
        var markets=0
        for row in 0..<blocks {
            try Task.checkCancellation()
            for col in 0..<blocks {
                if survey.quays && row>=survey.near && row<survey.far {continue}
                let ch=survey.character(row:row,col:col)
                let suburb=Float(max(abs(row-main),abs(col-main)))/Float(main)
                for k in 0..<8 {
                    let axis=k<6 ? 0:1
                    let far=(k>=3 && k<6) || k==7
                    let across=axis==0 ? row:col,along=axis==0 ? col:row
                    let key=axis*100+across+(far ? 1:0)
                    guard let segment=addresses[key]?.first(where:{$0.extent.contains(along) && $0.extent.upperBound>along}) else{continue}
                    let r=plan.roads[segment.id-1]
                    let station=nodes*(along-segment.extent.lowerBound)+(axis==0 ? (k%3+1)*4:8)
                    let p=r.path[station],normal=perp(unit((r.path[station+1]-r.path[station-1]).plane))
                    let side:Float=(axis==0 ? 1:-1)*(far ? -1:1)
                    let center=p.plane+normal*side*(r.section.half+14.1)
                    guard local.h(center)>1.2,!network.occupied(center,except:r.id,extra:11.6) else {continue}
                    let plot=Plot(center:center,axis:perp(normal),half:[11,11])
                    if reserved.contains(where:{$0.overlaps(plot)}) {continue}
                    let cell=Network.key(center)
                    var collision=false
                    for y in -1...1 {for x in -1...1 {
                        if let nearby=grid[cell+x+y*2048],nearby.contains(where:{distance_squared($0,center)<23.5*23.5}) {collision=true}
                    }}
                    if collision {continue}
                    grid[cell,default:[]].append(center)
                    let id=t.nextID,roll=hashF(id*4471+survey.seed),pick=hashF(id*181+survey.seed),tall=hashF(id*47+survey.seed)
                    let centre=min(1,max(0,1.16-suburb))
                    var assigned:Use
                    if (id+row*7+col*3)%5==0 || index<18 {
                        assigned=publicSites[index%publicSites.count];index+=1
                    } else if !survey.metropolitan {
                        let choice=min(homes.count-1,Int(pick*Float(homes.count)))
                        if roll<0.579 {
                            assigned=(centre>0.62 && (choice==8 || choice==7)) ? .tower:homes[choice]
                        }else{
                            assigned=col>=blocks-4 && row<main && roll<0.89 ? .works:trades[Int(pick*Float(trades.count))]
                        }
                    }else if ch.estate {
                        assigned=roll<0.40 ? .works:roll<0.67 ? .warehouse:roll<0.93 ? .tech:.department
                    }else if ch.coast && roll<0.23 {
                        assigned=pick<0.56 ? .park:pick<0.72 ? .leisure:pick<0.93 ? .hotel:.station
                    }else if roll<min(0.85,0.60+0.55*(ch.residential-0.58)-0.38*ch.energy) {
                        let apartment:Use=pick>0.86 ? .affordable:pick>0.61 ? .mixed:.apartment
                        let peak=hashF(col*535+row*2749)
                        if ch.oldTown {assigned=roll<0.15 ? .rowhouse:apartment}
                        else if ch.residential<0.48 && ch.central<0.25 {assigned=pick<0.26 ? .rowhouse:pick<0.52 ? .eco:apartment}
                        else if pick<min(0.85,0.40+0.52*ch.energy+(peak-0.46)*0.41+0.36*(ch.residential-0.59)) {assigned = .tower}
                        else {assigned=pick>0.97 && ch.energy<0.28 ? .eco:apartment}
                    }else{
                        if ch.energy>0.35 && pick<0.71 {assigned=pick<0.23 ? .finance:pick<0.42 ? .tech:.corporate}
                        else if ch.oldTown {assigned=pick<0.35 ? .retail:pick<0.56 ? .hotel:pick<0.72 ? .organic:.office}
                        else {assigned=trades[Int(pick*Float(trades.count))]}
                    }
                    if assigned.category==3 && index>15 {
                        let variety=Int(hashF(id*1703)*12)
                        switch assigned {
                        case .clinic:assigned=variety<3 ? .hospital:variety==4 ? .traumaBase:assigned
                        case .school:assigned=variety<3 ? .middleSchool:variety<5 ? .kindergarten:variety<7 ? .seniorHigh:variety==7 ? .college:assigned
                        case .shelter:assigned=variety<3 ? .welfareCenter:variety==4 ? .evacuationHub:assigned
                        case .fire:assigned=variety<2 ? .fireBase:variety==3 ? .disasterResponse:assigned
                        case .police:assigned=variety<3 ? .policeHQ:assigned
                        case .post:assigned=variety<3 ? .postHub:assigned
                        case .park:
                            let alternatives:[Use]=[.cemetery,.crematorium,.prison,.jail,.courthouse,.snowDepot,.weatherRadar,.disasterResponse,.quakeStation,.observatory,.forestWatch,.taxiStand]
                            if id%4==0 {assigned=alternatives[variety]}
                            else if id%4==1 && variety==0 {assigned = .civicHall}
                            else if id%4==1 && variety==1 {assigned = .legalAid}
                        default:break
                        }
                    }
                    let district=ch.borough
                    var lot=Lot(id:id,kind:assigned,center:center,tangent:perp(normal)*side,
                                road:r.id,index:station,district:district,born:-24)
                    if assigned == .telecom {
                        let tech:ExchangeNode=centre>0.48 || roll>0.42 ? .urbanNR:pick>0.18 ? .packetUMTS:.voiceGSM
                        lot.edition=tech.grade
                        lot.plant=Engineering(transceiver:tech)
                    }
                    var choice=PropertyRules()
                    let rise=Int((tall*0.61+centre*0.39)*26)
                    // This generator places one 15–19 m wide envelope on a
                    // 22 m lot. Keep a varied silhouette without generating
                    // 90-storey towers on these small blocks.
                    let slenderLimit=30+Int(7*hashF(id*211))
                    switch assigned {
                    case .tower:
                        let spine=10+Int(ch.residential*12+tall*14)
                        let floors=min(slenderLimit,survey.metropolitan ? spine+Int(ch.energy*(5+15*tall)):19+rise)
                        choice.floors=floors;choice.housing=floors*(survey.metropolitan ? 15:11)
                    case .affordable,.apartment,.mixed:
                        let texture=hashF(col*531+row*1501)
                        let standard=5+Int(ch.residential*6+texture*6+tall*4+ch.energy*4)
                        let floors=survey.metropolitan ? ch.oldTown ? 4+Int(tall*4):standard:6+rise/2
                        choice.floors=floors;choice.housing=floors*(assigned == .mixed ? survey.metropolitan ? 12:8:survey.metropolitan ? 14:11)
                        if assigned == .mixed {choice.jobs=28}
                    case .office,.finance,.corporate,.tech:
                        let maximum=(assigned == .office ? 6:10)+Int(ch.central*8+tall*tall*13)
                        let highrise=Int(pow(ch.energy,1.35)*(21+42*tall))
                        let floors=min(slenderLimit,survey.metropolitan ? ch.oldTown ? 4+Int(tall*3):maximum+highrise:(assigned == .office ? 7:13)+rise)
                        choice.floors=floors;choice.jobs=floors*(survey.metropolitan ? 16:13)
                    case .works:
                        lot.output=Product.allCases[markets%27];markets+=1
                        if lot.product == .grain || lot.product == .cotton {lot.precinct = .farms}
                        if lot.product == .oil {lot.precinct = .drilling}
                    case .hotel:lot.precinct = .resort;choice.floors=ch.oldTown ? 5:8+rise/2
                    case .stadium:lot.precinct = .arena
                    case .university:lot.precinct = .campus
                    case .park:lot.precinct=hashF(id)<0.5 ? .gardens:.reserve
                    default:break
                    }
                    if assigned == .garbage {
                        var plant=Engineering()
                        plant.waste=[.sorting,.collectionDepot,.incinerator,.landfill,.recovery,.transferStation][id%6]
                        lot.plant=plant
                    }
                    if assigned == .power && id%11==0 {
                        var plant=Engineering();plant.generator = .incineration;lot.plant=plant
                    }
                    if [.hospital,.disasterResponse].contains(assigned) {
                        var building=CivicBuilding()
                        building.sockets[4] = .helipad;lot.campus=building
                    }
                    lot.customization=choice
                    if survey.metropolitan {
                        let branch:SpecialUse?
                        switch assigned {
                        case .works where ch.estate && pick<0.33:branch = .industrialTech
                        case .works where ch.estate && pick<0.47:branch = .pharmaceutical
                        case .works where ch.estate && pick<0.61:branch = .autoWorks
                        case .tech where ch.energy>0.12:branch = .softwareCampus
                        case .office where ch.oldTown:branch = .mediaQuarter
                        case .finance:branch = .financialCentre
                        case .hotel where ch.coast:branch = .touristStrip
                        case .leisure where ch.oldTown:branch = .nightMarket
                        case .eco:branch = .greenHousing
                        case .affordable:branch = .cooperative
                        default:branch=nil
                        }
                        if let branch {
                            try lot.specialize(branch,hour:0)
                            lot.license?.suitability=0.7
                        }
                    }
                    if lot.edition != nil && reserved.contains(where:{$0.overlaps(Plot(lot))}) {continue}
                    lot.level=assigned.category==3 ? 4:1+Int(2.7*hashF(id*709))
                    lot.residents=Int(Float(lot.housing)*(0.944+hashF(id*397)*0.048))
                    lot.workers=lot.jobs
                    lot.cash=Int64(max(2_000_000,lot.jobs*26000))
                    t.lots.append(lot)
                    t.nextID+=1
                }
            }
        }
    }
}

enum DistrictCheck {
    static func run(_ blocks:Int,hours:Int,save:URL?=nil)throws {
        let start=Date()
        var build=try CityGenerator.layout(blocks:blocks)
        let g=build.graph
        if ProcessInfo.processInfo.environment["FEL_LOW_CACHE"]=="1" {g.mobility.retire(true)}
        var c=build.city
        build.city=try City.start(sample:false)
        let base=Date()
        if ProcessInfo.processInfo.environment["FEL_COMPILE_DISTRICT"]=="1" {
            let geo=try Geometry(c,net:build.network)
            let group=geo.cityMesh
            print(String(format:"Terrain + structural compile %.2f s | %d field pages | static %.1f M vertices / %d culling commands / %d plants | %d GPU buildings / %d road spans / %d light standards | RSS %llu MiB",Date().timeIntervalSince(base),geo.floor.region.detail.count,Float(geo.verts.count)/1e6,geo.batches.count,geo.forest.count,group.stock.count,group.roadways.count,group.lampPosts.count,Soak.rss()>>20))
        }
        print(String(format:"Northbank build: %.3fs, RSS %llu MiB, roll %.2f MiB",base.timeIntervalSince(start),Soak.rss()>>20,Double(c.people.residentBytes)/1048576))
        print("Sites \(c.town.lots.count) roads \(c.plan.roads.count) signals \(build.network.junctions.filter{$0.program(c.town.rules) != nil}.count) nodes \(g.nodes.count) lane runs \(g.lanes.runs.count) connectors \(g.lanes.turns.count)")
        for step in 0...hours {
            let a=Date()
            if step>0 {try c.town.step(g,land:c.land)}
            let b=Date()
            if step>0 && !c.reconcilePeople(g,advance:true) {throw Violation("populationDrift")}
            let d=Date()
            if step>0 {try c.allocateMobility(g)}
            let e=Date()
            let t=c.town
            if step<6 || step%12==0 || step==hours {
                let air=t.environment.at(c.land.region.sheet.manifest.layout.center),p=c.census.settlement ?? Accounts()
                print(String(format:"h%04d pop %d employed %d water %.0f / %.0f aquifer %.0f power %.0f / %.0f air %.2f quality %.3f visits %d updated %d deaths %d | town %.2f ms / population %.2f ms / RSS %llu MiB",step,t.population,t.employed,t.water,t.demand,t.environment.aquifer,t.power,t.load,air,t.happiness,p.trips,p.updated,c.census.deaths,b.timeIntervalSince(a)*1000,d.timeIntervalSince(b)*1000,Soak.rss()>>20))
                let usage=c.traffic.statistics
                print(String(format:"Assignment %.2f ms, atlas %.1f MiB | drives %d riders %d cycles %d walk %d blocked %d in flight %d clears %d km %lld fees %lld",e.timeIntervalSince(d)*1000,Double(g.mobility.bytes)/1048576,usage.driving,usage.transit,usage.cycling,usage.walking,usage.blocked,usage.active,usage.arrived,usage.distance/1000,usage.charged))
                fflush(stdout)
            }
            guard t.exchange.stock(t.lots)==t.exchange.balance,t.population==c.people.count else{throw Violation("stock drift")}
        }
        if let save {
            let start=Date()
            try WorldFile.write(c,to:save)
            let middle=Date()
            let read=try WorldFile.read(save)
            guard read.people==c.people,read.town.lots==c.town.lots else{throw Violation("badFile")}
            let bytes=try save.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            print(String(format:"Save %.2fs read %.2fs size %.2f MiB",middle.timeIntervalSince(start),Date().timeIntervalSince(middle),Double(bytes)/1048576))
        }
    }
}
extension Plan {
    /// Land corridors use the road topology. Air, shipping and utility corridors
    /// retain their independent centreline and attach to a border transfer node.
    mutating func addBorderRoutes(_ spec:MapManifest,land:Land)throws{
        for (index,route) in spec.routes.enumerated() {
            guard route.mode == .passengerRail || route.mode == .freightTerminal || route.mode == .highwayGate else{continue}
            var control=route.points
            if route.mode == .highwayGate,!RegionalApproach.toEdge(control[0]) {
                let outside=RegionalApproach.limit(control[0],unit(control[0]-control[1]))
                if distance(outside,control[0])>0.01 {control.insert(outside,at:0)}
            }
            let line=RegionalApproach.survey(control,step:max(12,control.indices.dropFirst().reduce(Float(0)){
                $0+distance(control[$1],control[$1-1])
            }/8000))
            var section=Section.preset(route.mode == .highwayGate ? .freeway:.rail)
            if !route.entering {section.way = .reverse}
            if !route.exiting {section.way = .forward}
            let data=Alignment.grade(line,section,land)
            add(data,section)
            roads[roads.count-1].group=400_000+index
            roads[roads.count-1].surveyWorks(land)
            if route.mode == .highwayGate {roads[roads.count-1].protectBorder()}
        }
        try validate()
    }
    func linkBorders(_ spec:MapManifest,offset:Int=0)->[OutsideLink] {
        var links=[OutsideLink]()
        for (index,description) in spec.routes.enumerated(){
            guard let mode=ExternalMode(rawValue:description.mode.rawValue),let terminus=description.points.last else{continue}
            let lead=roads.first(where:{$0.group==400_000+index})
            func gap(_ r:Road)->Float{min(distance_squared(r.path.first!.plane,terminus),distance_squared(r.path.last!.plane,terminus))}
            let road=lead ?? roads.min(by:{gap($0)<gap($1)})
            let reverse=lead==nil && (road.map{distance_squared($0.path.first!.plane,terminus)>distance_squared($0.path.last!.plane,terminus)} ?? false)
            var destination=OutsideLink(id:offset+links.count+1,mode:mode,road:road?.id ?? 0,far:reverse)
            destination.capacity=description.capacity;destination.inbound=description.entering;destination.export=description.exiting
            destination.corridor=description.points
            links.append(destination)
        }
        return links
    }
}

extension Plan {
    /// A municipal frontage can add one more local street. Include that
    /// step in the survey so the street shown at the pin survives founding.
    mutating func foundingRoads(_ spec:MapManifest,land:Land,town:inout Town,authored:Bool)throws->(Network,StreetGraph) {
        if !authored {
            try addBorderRoutes(spec,land:land)
            try startRegionalRoad(land:land,start:spec.start)
        }
        let approach=try regionalAccess(land:land,start:spec.start)
        return try foundGovernment(near:spec.start,in:&town,land:land,network:approach.network,streets:approach.graph)
    }

    /// A highway has no building frontage. A fresh scenario consisting
    /// entirely of motorways may also need a separate municipal street.
    mutating func foundGovernment(near start:V2,in town:inout Town,land:Land,network:Network,
                                  streets:StreetGraph,preserving routes:Set<Int>=[])throws->(Network,StreetGraph) {
        do {
            try town.establishGovernment(near:start,network:network,streets:streets,land:land)
            return (network,streets)
        }catch let issue as Violation where issue.description=="governmentSiteNeeded" {
            guard let entry=streets.roadGates.min() else{throw issue}
            return try addCivicStreet(near:start,to:&town,land:land,network:network,streets:streets,
                                      gate:streets.nodes[entry].road,preserving:routes)
        }
    }

    private mutating func addCivicStreet(near start:V2,to town:inout Town,land:Land,network:Network,
                                 streets:StreetGraph,gate:Int,preserving routes:Set<Int>)throws->(Network,StreetGraph) {
        let group=streets.component[gate]
        let section=Section.preset(.street)
        var anchors=[(Float,Int)]()
        for (i,n) in streets.nodes.enumerated() where streets.component[n.road]==group {
            guard !streets.structures.contains(i),let style=streets.styles[n.road],
                  style.canServeBorder,style.kind != .slip,style.profile != .bridge,style.profile != .tunnel,
                  abs(land.h(n.xyz.plane)-n.xyz.y)<2 else{continue}
            anchors.append((distance_squared(start,n.xyz.plane),i))
        }
        // A new junction splits a lane and can invalidate a committed turn.
        // Prefer an unused approach, then use the usual nearest-site order.
        anchors.sort{a,b in
            let occupiedA=routes.contains(streets.nodes[a.1].road)
            let occupiedB=routes.contains(streets.nodes[b.1].road)
            if occupiedA != occupiedB {return !occupiedA}
            return a.0==b.0 ? a.1<b.1:a.0<b.0
        }
        var attempts=0
        for (_,i) in anchors {
            let node=streets.nodes[i],p=node.xyz.plane
            for sign:Float in [1,-1] {
                let end=p+node.normal*(sign*162)
                guard land.territory.owns(from:p,to:end,margin:section.half+1) else{continue}
                let path=RegionalApproach.survey([p,end],step:9)
                guard path.allSatisfy({land.h($0)>0.4 && land.depth($0)<0.13 &&
                    !network.occupied($0,except:node.road,extra:section.half+1)}) else{continue}
                try Task.checkCancellation()
                attempts+=1
                guard attempts<=12 else{throw Violation("governmentSiteNeeded")}
                var trial=self
                trial.add(Alignment.grade(path,section,land,from:node.xyz.y),section,group:Road.civicStreetGroup)
                try trial.validate()
                // Re-run directional routing after introducing a junction. A
                // connected component alone does not guarantee through traffic.
                guard let links=try? trial.regionalAccess(land:land,start:start,preferred:nextID),
                      links.graph.component[nextID]==links.graph.component[gate],
                      links.graph.hasThroughRoad(in:links.graph.component[gate]) else{continue}
                do {try town.establishGovernment(near:start,network:links.network,streets:links.graph,land:land)}
                catch let issue as Violation where issue.description=="governmentSiteNeeded" {continue}
                self=trial
                return (links.network,links.graph)
            }
        }
        throw Violation("governmentSiteNeeded")
    }
}
