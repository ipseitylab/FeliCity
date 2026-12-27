import Foundation
import simd
import FelicityContracts

/// Aggregation is per front door. A registered cellular device uses one
/// slot for both voice and data. A Wi-Fi or satellite connection may also
/// need a slot on a separate voice carrier.
struct CellAllocation {
    struct Sector {
        let lot,site,hub:Int
        let mode:ExchangeNode
        let budget:Int
        var meter:StationMeter
        var requested=0,traffic=0,telemetry=0
        var room:Int {meter.limit-meter.registered}
    }
    enum Session {
        case alarm,mobile,call,gateway
        var equipment:Bool {self == .alarm || self == .gateway}
    }
    struct Demand {
        let count:Int,load:Int
        var group:PhoneGroup = .stationary
        var speech=0,data=0,index:Int32=0
        var equipment=EquipmentMeter()
        var wirelessTarget=0,granted=0
        var gatewayCount:Int {(wirelessTarget+11)/12}
        var viaRadio:Int {min(granted*12,wirelessTarget)}
        func needed(_ role:Session)->Int {
            switch role {
            case .alarm:min(1,gatewayCount)-granted
            case .mobile:count-data
            case .call:count-speech
            case .gateway:gatewayCount-granted
            }
        }
    }
    struct Binding {
        let building,sector:Int32
        let clients:Int32
        let strength:Float
        let role:Session
    }
    var stations=[Sector]()
    var traffic=[Demand]()
    var allocations=[Binding]()
    var result=[RadioAccess]()
    var totals=Connectivity()
    var quality=[Float]()
    var lastMile=[Int]()

    init(_ t:Town,layout:RadioFootprint,dispatch:ServiceDispatch,land:Land,demand:MobileDemand?=nil) {
        self.init(t,layout:layout,grid:dispatch.grid,lookup:dispatch.lookup,electric:dispatch.electric,land:land,demand:demand)
    }

    init(_ t:Town,layout base:RadioFootprint,grid:RoutingGrid,lookup:[Int],electric:UtilityPass?=nil,
         land:Land,demand:MobileDemand?=nil) {
        var layout=base
        if let demand {layout.sample(demand,town:t,land:land)}
        func supply(_ lot:Lot,_ k:Int)->Float {
            guard k>=0 else{return 0}
            return electric?.ratio(k,priority:lot.criticalPower) ?? lot.delivery?.electric ?? 0
        }
        lastMile.reserveCapacity(t.lots.count)
        traffic.reserveCapacity(t.lots.count)
        let work=(8..<18).contains(t.hour%24)
        let evening=(18..<23).contains(t.hour%24)
        for (i,l) in t.lots.enumerated() {
            let k=lookup[i]
            let people=work ? (l.residents*47+99)/100:l.residents
            let jobs=work ? l.workers:(l.workers*(evening ? 26:13)+99)/100
            let active=l.inService && l.born+3<=t.hour
            let users=active ? (demand.map{Int($0.occupants[i])} ?? (people+jobs)):0
            let load=l.kind == .tech || l.kind == .corporate ? 2950:evening ? 1720:1030
            let scale=l.utilityScale.z
            var d=Demand(count:users,load:max(1,Int(Float(load)*scale)))
            totals.devices+=users
            var wired=0
            // A station's control traffic is already in its backhaul.
            // Handsets have batteries, building equipment needs mains.
            if active && l.kind != .telecom {
                d.equipment = .inventory(l)
                let power=supply(l,k)
                if power>0.1 {
                    let fixed=grid.hasFibre(k)
                    // A supervised alarm has an independent cellular path.
                    // Off fibre, group up to 12 endpoints behind each modem.
                    d.wirelessTarget=fixed ? 1:d.equipment.installed
                    if fixed {
                        let home=l.residents*(evening ? 1260:work ? 205:458)
                        let seat=l.product.digital ? 2100:l.kind.category==3 ? 745:420
                        let busy=home+l.workers*(work ? seat:seat/5)
                        wired=Int(Float(busy)*clamp(scale,0.4,3)*power)
                        // Reserve the last mile for sensors even overnight.
                        wired+=d.equipment.installed*Self.sensorKbps
                    }
                }
            }
            lastMile.append(min(200_000_000,wired))
            traffic.append(d)
        }
        if let demand {
            var counts=MobileCounts()
            for g in demand.groups {
                traffic.append(Demand(count:g.count,load:g.kbps,group:g.group))
                totals.devices+=g.count
                counts.add(g.count,g.group)
            }
            totals.mobile=counts
        }
        guard !layout.stations.isEmpty else{return}
        let weather=t.environment
        let storm=clamp(weather.wet*0.72+weather.snow*0.32,0,1)
        stations.reserveCapacity(layout.stations.count)
        for i in layout.stations {
            let l=t.lots[i],type=l.engineer.phone,spec=type.profile
            let k=lookup[i]
            let powered=supply(l,k)
            let dry=clamp(1-2.2*max(0,land.depth(l.center)-0.13),0,1)
            let fixed=type.usesFibre
            let available=k>=0 && (!fixed || grid.hasFibre(k))
            let scale=available && powered>0.15 ? min(3,ServiceDispatch.outputScale(l,t))*dry*powered:0
            let fade=1-storm*(type == .satelliteEarth ? 0.41:type == .urbanNR ? 0.13:0.046)
            let limit=Int(Float(spec.clients)*scale)
            let capacity=Int(Float(spec.trunk)*scale*fade)
            var meter=StationMeter(limit:limit,gateways:0,coverage:limit>0 ? min(1,fade*sqrt(powered)):0)
            meter.mobile=MobileCounts()
            if limit==0 {
                if !l.inService || l.born+3>t.hour || l.engineer.capacity==0 {meter.failure = .cellStopped}
                else if powered<=0.15 {meter.failure = .cellNoPower}
                else if !available {meter.failure = .cellNoFibre}
                else if dry<0.01 {meter.failure = .cellFlood}
                else {meter.failure = .cellStopped}
            }
            let sector=Sector(lot:i,site:l.id,hub:k,mode:type,budget:capacity,meter:meter)
            stations.append(sector);totals.capacity+=limit
        }
        totals.stations=stations.count
        allocations.reserveCapacity(t.lots.count)
        // Register at most one safety gateway per building before peak
        // handset demand. Further gateways compete for remaining slots.
        assign(layout,.alarm)
        assign(layout,.mobile)
        assign(layout,.call)
        assign(layout,.gateway)
    }

    static let sensorKbps=8

    /// Deferred acceptance. All clients requesting the same tower receive a
    /// proportional allotment with an integer carry. Unserved clients try
    /// the next viable site instead of overbooking the strongest one.
    private mutating func assign(_ layout:RadioFootprint,_ role:Session) {
        var pending=traffic.indices.filter{traffic[$0].needed(role)>0},retry=[Int]()
        guard !pending.isEmpty else{return}
        for i in pending {traffic[i].index=layout.start(i)}
        var choice=[Int32](repeating:-1,count:traffic.count)
        var remainder=[Int](repeating:0,count:stations.count)
        var available=stations.map(\.room)
        for _ in 0..<18 where !pending.isEmpty {
            for i in pending {
                let need=traffic[i].needed(role)
                choice[i] = -1
                guard need>0 else{continue}
                let stop=layout.start(i+1)
                var offset=traffic[i].index
                var best:Float=0.12
                while offset<stop {
                    let link=layout.path(offset),k=Int(link.station)
                    offset+=1
                    let s=stations[k]
                    guard s.room>0,(role == .call ? s.mode.voice:s.mode.data) else{continue}
                    let gain=link.gain*s.meter.coverage
                    guard gain>best else{continue}
                    if role.equipment {
                        // Prefer link margin over peak speed. A wired
                        // building only needs a cellular alarm channel.
                        if lastMile[i]>0 && !s.mode.voice {continue}
                        best=gain
                    }
                    choice[i]=offset-1
                    if !role.equipment {break}
                }
                if choice[i]>=0 {
                    stations[Int(layout.path(choice[i]).station)].requested+=need
                }
                // A rejected gateway retries after its best site filled.
                if !role.equipment {traffic[i].index=offset}
            }
            retry.removeAll(keepingCapacity:true)
            for i in pending where choice[i]>=0 {
                let path=layout.path(choice[i]),k=Int(path.station)
                let need=traffic[i].needed(role)
                let requested=stations[k].requested
                let grant:Int
                if requested<=available[k] {grant=need}
                else {
                    remainder[k]+=need*available[k]
                    grant=remainder[k]/requested;remainder[k]%=requested
                }
                if grant<need {retry.append(i)}
                if grant==0 {continue}
                if role.equipment {
                    let before=traffic[i].viaRadio
                    traffic[i].granted+=grant
                    let sensors=traffic[i].viaRadio-before
                    stations[k].meter.gateways=(stations[k].meter.gateways ?? 0)+grant
                    stations[k].telemetry+=Self.sensorKbps*sensors
                    if lastMile[i]>0 {lastMile[i]-=Self.sensorKbps*sensors}
                    allocations.append(.init(building:Int32(i),sector:Int32(k),clients:Int32(sensors),strength:path.gain,role:role))
                }else{
                    stations[k].meter.clients+=grant
                    stations[k].meter.mobile?.add(grant,traffic[i].group)
                    let speech=stations[k].mode.voice
                    if speech {traffic[i].speech+=grant}
                    if role == .mobile {traffic[i].data+=grant}
                    let load=role == .call ? 8:traffic[i].load+(speech ? 8:0)
                    stations[k].traffic+=load*grant
                    allocations.append(.init(building:Int32(i),sector:Int32(k),clients:Int32(grant),strength:path.gain,role:role))
                }
            }
            for k in stations.indices where stations[k].requested>0 {
                stations[k].meter.requests+=stations[k].requested
                stations[k].requested=0
                available[k]=stations[k].room
                remainder[k]=0
            }
            swap(&pending,&retry)
        }
    }
}
extension CellAllocation {
    mutating func settle(_ data:inout UtilityPass,grid:RoutingGrid,town:inout Town,lookup:[Int])throws {
        // Last-mile demand and wired radio heads share the same constrained
        // fibre graph. Orbiting backhaul bypasses the ducts entirely.
        for i in lastMile.indices where lastMile[i]>0 {
            data.values[lookup[i]].ordinary+=Int64(lastMile[i])
        }
        for (i,n) in grid.peers {data.values[i].local=n}
        for s in stations where s.mode.usesFibre && s.hub>=0 && s.meter.limit>0 {
            data.values[s.hub].ordinary+=Int64(min(s.budget,max(32,s.traffic+s.telemetry)))
        }
        try data.execute(grid,.telemetry)
        for j in stations.indices {
            let s=stations[j]
            var meter=s.meter
            meter.budgetKbps=s.budget
            meter.demandKbps=s.traffic+s.telemetry
            if meter.limit>0 && s.hub>=0 {
                let factor=s.mode.usesFibre ? data.ratio(s.hub):1
                meter.backhaul=factor
                // Peak transfer rate per active terminal accounts for
                // contention. An idle device still occupies a registration.
                let busy=max(1,Float(meter.clients)*(s.mode == .municipalWiFi ? 0.18:0.09))
                let speed=min(s.mode.profile.peak,Float(max(0,s.budget-s.telemetry))/1000/busy)
                // An upload surge can exhaust throughput while registration
                // slots remain. Voice and low-rate controls stay connected.
                let share=min(1,Float(max(0,s.budget-s.telemetry))/Float(max(1,s.traffic)))
                meter.rate=s.mode.data ? speed*factor*share:0
                if meter.congested {totals.saturated+=1}
            }
            stations[j].meter=meter
            town.lots[s.lot].transmitter=meter
        }
        result=Array(repeating:RadioAccess(),count:traffic.count)
        quality=Array(repeating:0,count:traffic.count)
        var strongest=quality
        var wireless=quality
        for binding in allocations {
            let i=Int(binding.building),s=stations[Int(binding.sector)],m=s.meter
            let gain=m.coverage*binding.strength
            if binding.role.equipment {
                let usable=m.backhaul*min(1,gain*2.62)
                wireless[i]+=Float(binding.clients)*usable
                if usable>0 && result[i].gatewaySite==nil {result[i].gatewaySite=s.site}
                continue
            }
            let portion=Float(binding.clients)/Float(max(1,traffic[i].count))
            let fraction=portion*m.backhaul
            if s.mode.voice {result[i].speech+=fraction*min(1,gain*2.35)}
            if binding.role == .mobile {
                let usable=fraction*min(1,gain*2.62)
                let rate=m.rate*gain
                result[i].throughput+=rate*portion
                result[i].connections+=usable
                let share=min(1,Float(m.budgetKbps ?? 1)/Float(max(1,m.demandKbps ?? 1)))
                quality[i]+=usable*min(share,0.14+sqrt(rate/26))
            }
            let weight=fraction*gain*(binding.role == .call ? 0.15:1)
            if weight>strongest[i] {result[i].serving=s.site;strongest[i]=weight}
        }
        var speed:Double=0
        var equipment=EquipmentMeter()
        for i in result.indices {
            let d=traffic[i]
            result[i].handsets=d.count
            if d.equipment.installed>0 {
                var meter=d.equipment
                let fixed=lastMile[i]>0 ? data.ratio(lookup[i]):0
                meter.wired=Int((Float(meter.installed-d.viaRadio)*fixed).rounded())
                meter.wireless=Int(wireless[i].rounded())
                result[i].equipment=meter
                equipment.add(meter)
            }
            quality[i]=min(1,quality[i])
            result[i].speech=min(1,result[i].speech)
            result[i].connections=min(1,result[i].connections)
            let n=Float(traffic[i].count)
            totals.speech+=Int((n*result[i].speech).rounded())
            totals.online+=Int((n*result[i].connections).rounded())
            speed+=Double(n*result[i].throughput)
        }
        totals.equipment=equipment
        totals.megabits=Float(speed/Double(max(1,totals.devices)))
        guard totals.valid else{throw Violation("gridAudit")}
    }

    func apply(_ i:Int,hub:Int,data:UtilityPass,to value:inout Availability) {
        let served=lastMile[i]>0 && hub>=0 ? data.ratio(hub):0
        value.fixedAccess=served
        value.fixedKbps=Int(Float(lastMile[i])*served)
        value.signal=quality[i]
        value.network=result[i]
    }
}

extension Town {
    /// Populate legacy meters even when a save opens paused. Run power
    /// dispatch on a copy so that reading a save cannot burn fuel twice.
    mutating func upgradeConnectivity(_ graph:StreetGraph,land:Land)throws {
        guard reports != nil,reports?.connectivity?.equipment==nil,!lots.isEmpty else{return}
        var snapshot=self
        snapshot.connect(graph)
        var pass=ServiceDispatch(graph,snapshot)
        try pass.energy(&snapshot,land:land)
        let layout=RadioFootprint(snapshot.lots,land:land)
        var links=CellAllocation(snapshot,layout:layout,dispatch:pass,land:land)
        try links.settle(&pass.data,grid:pass.grid,town:&snapshot,lookup:pass.lookup)
        for i in lots.indices {
            var value=lots[i].delivery ?? Availability()
            links.apply(i,hub:pass.lookup[i],data:pass.data,to:&value)
            lots[i].delivery=value
            lots[i].transmitter=snapshot.lots[i].transmitter
        }
        reports?[.telemetry]=pass.data.audit
        reports?.connectivity=links.totals
        environment.bandwidth=Float(links.totals.onlineTotal)
    }
}
extension RoutingGrid {
    /// Derived once per graph. Join the backbone at each open boundary.
    /// An isolated closed loop also gets a peer at its largest trunk.
    mutating func fibreNetwork(_ graph:StreetGraph) {
        fibre=Array(repeating:false,count:count)
        peers.removeAll(keepingCapacity:true)
        var trunk:Int64=0,main=0
        for line in ducts where line.data>0 {
            fibre[Int(line.u)]=true;fibre[Int(line.v)]=true
            if line.data>trunk {trunk=line.data;main=Int(line.u)}
        }
        for (road,k) in exits {
            guard let section=graph.styles[road] else{continue}
            let capacity=Int64(section.pipes.fibre)*1_000_000
            if capacity>0 {fibre[k]=true;peers[k]=capacity}
        }
        // A city can consist entirely of loops: a boundary-only upstream
        // would make every customer share a single feeder, regardless of
        // the kilometres of backbone they built. Place a passive exchange
        // on the best available junction of each service area. Its trunk
        // still goes through every metered duct between it and its clients.
        struct Candidate {let index:Int,capacity:Int64}
        var areas=[SIMD2<Int32>:Candidate]()
        let n=graph.lanes.runs.count
        for (i,meeting) in graph.lanes.junctions.enumerated() {
            let node=meeting.node
            guard node.arms.count>=3,!node.ramp,node.returnPoint==nil,hasFibre(n+i) else{continue}
            let p=node.center
            let key=SIMD2(Int32(floor(p.x/720)),Int32(floor(p.z/720)))
            var top=0
            for arm in node.arms {top=max(top,arm.style.pipes.fibre)}
            let cap=Int64(top)*1_000_000
            if cap>(areas[key]?.capacity ?? 0) {areas[key]=Candidate(index:n+i,capacity:cap)}
        }
        for site in areas.values {peers[site.index]=site.capacity}
        if peers.isEmpty && trunk>0 {peers[main]=trunk}
    }
    func hasFibre(_ id:Int)->Bool {fibre.indices.contains(id) && fibre[id]}
}
