import Foundation
import simd

/// Physical observations and relative scales for the map. Higher values
/// indicate a cleaner environment or better service, except intensity maps.
extension ServiceLayer {
    func fieldValue(_ p:V2,city:City)->Float? {
        let cell=city.town.environment.local(p)
        switch self {
        case .airQuality,.windField:return 1-min(1,cell.pollution.x*1.9)
        case .soilQuality:return 1-min(1,cell.pollution.y*2.6)
        case .noiseLevel:return 1-clamp((cell.soundLevel-35)/39,0,1)
        case .waterQuality,.waterFlow:
            let v=city.land.fluid(p)
            guard v.x>0.025 else{return nil}
            return 1-min(1,max(cell.pollution.w,v.w/v.x)*5.6)
        case .groundwater:
            let (kind,value)=ResourceSurvey(city.land).sample(p)
            return kind == .aquifer ? value:nil
        case .relief:return clamp((city.land.h(p)+6)/160,0,1)
        case .tourism:return cell.amenity.y
        default:return nil
        }
    }
    func value(_ l:Lot,_ c:Catchment)->Float? {
        let record=l.serviceRecord
        switch self {
        case .smartDevices:
            guard let devices=l.delivery?.network?.equipment,devices.installed>0 else{return nil}
            return Float(devices.online)/Float(devices.installed)
        case .powerGrid:return l.delivery?.electric
        case .waterGrid:return l.delivery?.water
        case .sewer:return l.delivery?.drain
        case .districtHeat:return l.delivery?.heat
        case .medical:return c.care
        case .burial:return 1/(1+Float(record?.deaths ?? 0))
        case .refuse:return c.collection/(1+Float(record?.refuse ?? 0)/500)
        case .fireRisk:return 1-(record?.fire ?? 0)
        case .disaster:return l.damaged ? 0:c.shelter>0 ? 1:0
        case .crime:return 1-(record?.crime ?? 0)
        case .welfare:return c.welfare
        case .transit:return c.station
        case .leisure:return c.park
        case .mail:return 1/(1+Float((record?.mail ?? 0)+(record?.outbox ?? 0))/50)
        case .tourism:return l.lodging.map{simd_reduce_max($0.appeal)}
        case .knowledgeSites,.creativeSites:
            guard l.kind.primary == .business else{return nil}
            let creative=l.industry?.field == .creativeSector || l.industry==nil && l.product == .media
            guard (self == .creativeSites)==creative else{return nil}
            return l.license?.suitability ?? l.quality
        case .residential,.commerce,.industrial,.offices:
            let group:LandUse=self == .residential ? .residential:self == .commerce ? .commercial:self == .industrial ? .industrial:.business
            guard l.kind.primary==group else{return nil}
            return l.license?.suitability ?? l.quality
        case .levels:return l.kind.category==3 ? nil:Float((l.license?.grade ?? l.level)-1)/4
        case .profit:
            guard let firm=l.enterprise else{return nil}
            let money=Float(firm.hourlyProfit)
            return firm.solvent ? 0.5+0.5*money/(abs(money)+1000):0
        case .population:
            guard l.housing>0 else{return nil}
            return min(1,Float(l.residents)*4/(l.footprint.x*l.footprint.y))
        case .happiness:return l.residents>0 ? l.pulse?.mean.y ?? l.quality:nil
        case .vacancies:
            guard l.jobs>0 else{return nil}
            return max(0,Float(l.availableJobs-l.workers)/Float(l.jobs))
        case .supplier:return l.trading && !l.storefront ? l.supplyHealth:nil
        case .customer:return l.trading && !l.ingredientsToBuy.isEmpty ? l.supplyHealth:nil
        default:return nil
        }
    }
    func facility(_ l:Lot)->Bool {
        switch self {
        case .smartDevices:l.kind == .telecom && l.engineer.phone.data
        case .powerGrid:[.solar,.wind,.power,.transformer].contains(l.kind)
        case .waterGrid:l.kind == .waterworks
        case .sewer:l.kind == .treatment
        case .districtHeat:l.kind == .heating
        case .medical:[.hospital,.clinic,.traumaBase].contains(l.kind)
        case .burial:l.kind == .cemetery || l.kind == .crematorium
        case .refuse:l.kind == .garbage
        case .mail:l.kind == .post || l.kind == .postHub
        case .leisure:l.leisureSite != nil || [.park,.stadium,.leisure,.artMuseum,.operaHouse,.scienceCentre].contains(l.kind)
        case .welfare:l.kind == .welfareCenter || l.kind == .civicHall
        case .transit:l.kind == .station || l.kind == .airport || l.kind == .port
        case .crime:l.kind == .policeHQ || l.kind == .police || l.kind == .prison || l.kind == .jail
        case .fireRisk:l.kind == .fire || l.kind == .fireBase || l.kind == .forestWatch
        case .disaster:[.shelter,.evacuationHub,.disasterResponse,.weatherRadar,.quakeStation,.offshoreBuoy].contains(l.kind)
        case .tourism:l.leisureSite.map{!$0.unique} ?? (l.industry == .spaceport || [.artMuseum,.scienceCentre,.hotel,.stadium,.operaHouse,.park].contains(l.kind))
        case .roadSurface:l.kind == .maintenance
        case .parkingSpace:l.kind == .garage
        case .airQuality,.windField,.soilQuality,.noiseLevel:
            l.inService && ([.works,.power,.port,.garbage,.airport].contains(l.kind))
        case .waterQuality,.waterFlow,.groundwater:l.kind == .waterworks || l.kind == .treatment
        default:false
        }
    }
}

struct ChainLinks {
    let root:Lot
    var peers=[Lot]()
    var shipments=[Shipment]()
    var missing=[Product]()
    var external=0
    init(_ lot:Lot,in town:Town,inbound:Bool) {
        root=lot
        let wanted=Set(lot.linkedInputs)
        var present=Set<Product>()
        for site in town.lots where site.id != lot.id && site.active && site.trading && site.enterprise?.solvent != false {
            if inbound {
                if site.storefront || !wanted.contains(site.product) {continue}
                if site.isBuffer && (site.stock[site.product] ?? 0)==0 {continue}
                present.insert(site.product)
            }else if lot.storefront || !site.linkedInputs.contains(lot.product) {continue}
            if site.isBuffer && lot.isBuffer {continue}
            peers.append(site)
        }
        if inbound {missing=lot.ingredientsToBuy.filter{!present.contains($0)}}
        for f in town.exchange.incoming where (inbound ? f.destination:f.source)==lot.id {
            if f.destination==0 || f.source==0 {external+=1}
            shipments.append(f)
        }
    }
}

extension FieldSamples {
    mutating func plot(_ site:Lot,score:Float) {
        let size=site.footprint
        let axis=size.x>size.y ? site.tangent:perp(site.tangent)
        let delta=axis*abs(size.x-size.y)*0.5
        add(site.center-delta,site.center+delta,radius:max(7,min(size.x,size.y)*0.636),value:score,kind:3)
    }
    mutating func landscape(_ city:City) {
        let mode=window.mode
        let pitch=max(mode == .waterFlow || mode == .waterQuality ? 4:8,window.span/112)
        let n=Int(ceil(window.span/pitch))
        for i in 0..<n {for j in 0..<n {
            let p=window.origin+V2(Float(i)+0.5,Float(j)+0.5)*pitch
            guard let strength=mode.fieldValue(p,city:city) else{continue}
            var angle:Float = -10
            if mode == .waterFlow {
                let f=city.land.fluid(p)
                if length(V2(f.y,f.z))>0.009*f.x {angle=atan2(f.z,f.y)}
            }
            add(p,p,radius:pitch*1.36,value:strength,kind:4,altitude:angle)
        }}
    }
    mutating func survey(_ city:City,graph:StreetGraph?) {
        var town=city.town
        let key=window.mode
        if key.environmental || key == .tourism {landscape(city)}
        if key.environmental{return}
        if key == .outside || key == .freight {
            if let graph {tradeRoutes(town,graph)}
            return
        }
        if key.chain,let p=window.selection,let i=town.lot(at:p,range:16),town.lots[i].trading {
            let links=ChainLinks(town.lots[i],in:town,inbound:key == .supplier)
            let engaged=Set(links.shipments.map{key == .supplier ? $0.source:$0.destination})
            for site in links.peers {plot(site,score:engaged.contains(site.id) ? 1:0.5)}
            plot(links.root,score:0.12)
            return
        }
        if key == .transit,let graph {
            _=town.coverage(graph)
            for stop in town.services?.entrances ?? [] {
                add(stop.point,stop.point,radius:37,value:1,kind:3)
            }
        }
        let bays=key == .parkingSpace ? BayInventory(city.traffic).occupied:[:]
        var residents=[Int:SIMD2<Float>]()
        if key == .savings || key == .age {
            for person in city.people where person.home>0 {
                residents[person.home,default:.zero]+=V2(key == .age ? Float(person.years):Float(person.savings),1)
            }
        }
        let values=town.services?.values ?? []
        for (i,l) in town.lots.enumerated() where l.born+3<=town.hour {
            if key == .parkingSpace {
                if l.spaces>0 {plot(l,score:1-Float(bays[l.id<<12] ?? 0)/Float(l.spaces))}
            }else if key == .age || key == .savings {
                if let pair=residents[l.id] {
                    let mean=pair.x/pair.y
                    plot(l,score:key == .age ? mean/85:0.5+0.5*mean/(abs(mean)+400_000))
                }
            }else if let quality=key.value(l,values.indices.contains(i) ? values[i]:Catchment()) {
                plot(l,score:quality)
            }
        }
    }
    mutating func tradeRoutes(_ town:Town,_ graph:StreetGraph) {
        if window.mode == .outside {
            for gate in town.gateways ?? [] {
                let p:V2?
                if let id=gate.terminal {p=town.lots.first{$0.id==id}?.center}
                else if let point=gate.corridor?.last {p=point}
                else if gate.far {p=graph.nodes.last{$0.road==gate.road}?.xyz.plane}
                else {p=graph.nodes.first{$0.road==gate.road}?.xyz.plane}
                if let p {add(p,p,radius:max(70,window.span/53),value:gate.enabled ? min(1,0.22+Float(gate.lastIn+gate.lastOut)/180):0,kind:3)}
            }
            return
        }
        var volume=[Int:Int]()
        for load in town.exchange.incoming {
            for k in load.journey?.corridors ?? [] {volume[Int(k),default:0]+=load.amount}
        }
        let lanes=graph.lanes
        for (k,units) in volume where lanes.runs.indices.contains(k) {
            let run=lanes.runs[k]
            guard let j=run.lanes.first else{continue}
            let axis=lanes.lanes[j]
            var a=graph.lanePoint(axis,at:run.start,offset:0).plane
            let count=max(1,Int(ceil((run.end-run.start)/20)))
            for i in 1...count {
                let b=graph.lanePoint(axis,at:mixF(run.start,run.end,Float(i)/Float(count)),offset:0).plane
                add(a,b,radius:max(5,graph.styles[run.road]?.half ?? 5),value:Float(units)/120,kind:3)
                a=b
            }
        }
    }
}
