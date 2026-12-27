import Foundation
import CivicCore
import FelicityContracts

/// Table of lightweight producers. Each producer materializes only the requested
/// page so a large district never needs a second, fully encoded in-memory copy.
struct SavePages {
    struct Source {
        let tag:String
        let version:UInt16
        let mandatory:Bool
        let range:Range<Int>
        let encode:(Int)throws->Data
    }
    private var sources=[Source]()
    private(set) var count=0
    var requiredPages:[String:Int] {
        var pages=[String:Int]()
        for source in sources where source.mandatory {pages[source.tag,default:0]+=source.range.count}
        return pages
    }
    mutating func add(_ tag:String,count length:Int,version:UInt16=1,required:Bool=true,
                      encode:@escaping(Int)throws->Data){
        guard length>0 else{return}
        sources.append(Source(tag:tag,version:version,mandatory:required,range:count..<(count+length),encode:encode))
        count+=length
    }
    mutating func object<T:Encodable>(_ tag:String,_ value:T,required:Bool=true){
        add(tag,count:1,required:required){_ in
            let encoder=PropertyListEncoder();encoder.outputFormat = .binary
            return try encoder.encode(value)
        }
    }
    mutating func table<T:Encodable>(_ tag:String,_ list:[T],size:Int=128,required:Bool=true){
        add(tag,count:(list.count+size-1)/size,required:required){i in
            let encoder=PropertyListEncoder();encoder.outputFormat = .binary
            return try encoder.encode(Array(list[i*size..<min(list.count,(i+1)*size)]))
        }
    }
    mutating func blocks<T>(_ tag:String,_ values:[Int:[T]],items:Int){
        let keys=values.keys.sorted()
        add(tag,count:keys.count){i in
            let id=keys[i]
            guard let page=values[id],page.count==items else{throw Violation("badFile")}
            var payload=Data()
            var key=Int64(id).littleEndian
            withUnsafeBytes(of:&key){payload.append(contentsOf:$0)}
            page.withUnsafeBytes{payload.append(contentsOf:$0)}
            return payload
        }
    }
    func part(_ i:Int)throws->Archive.Part {
        guard let source=sources.first(where:{$0.range.contains(i)}) else{throw Violation("badFile")}
        let index=i-source.range.lowerBound
        return Archive.Part(source.tag,version:source.version,required:source.mandatory,
                            index:index,payload:try source.encode(index))
    }
    init(_ c:City)throws{
        if let hire=c.town.cycling {
            table("CYCL",hire.bays,size:64)
            table("HIRE",hire.claims.keys.sorted().compactMap{hire.claims[$0]},size:256)
        }
        if let watch=c.town.watch {table("CCTV",watch.posts,size:1024)}
        if let pending=c.traffic.penalties {table("FINE",pending,size:512)}
        if let source=c.land.region.datum {
            let spec=try source.manifest.json()
            add("MAPD",count:1){_ in spec}
            add("DEMR",count:WorldFile.parts(source.raw.count*2)){i in WorldFile.slice(source.raw,i)}
        }
        table("LINE",c.town.lines,size:8)
        if var metro=c.town.metro{
            let tracks=metro.tracks.values.sorted{$0.id<$1.id}
            metro.tracks=[:];object("METR",metro)
            table("TUBE",tracks,size:1)
        }
        let trips=c.radio.archiveTrips(at:c.town.hour)
        add("CELL",count:(trips.count+8191)/8192,required:false){i in
            let start=i*8192
            return trips[start..<min(start+8192,trips.count)].withUnsafeBytes{Data($0)}
        }
        if let calls=c.town.calls{
            add("CALS",count:(calls.count+8191)/8192){i in
                let first=i*8192,last=min(first+8192,calls.count)
                return calls[first..<last].map(\.wire).withUnsafeBytes{Data($0)}
            }
        }
        table("ZONE",c.town.regions,size:48)
        var campuses=c.town.estates
        let air=AirfieldPage.extract(&campuses)
        table("CMPX",campuses,size:1)
        table("AIRP",air,size:1)
        if var h=c.town.harbor {
            let vessels=h.services
            h.services=[]
            object("PORT",h)
            table("SHIP",vessels,size:1)
        }
        if let clocks=c.traffic.clocks {
            guard clocks.count<=65536,clocks.allSatisfy({$0.key==$0.value.key && $0.value.valid}) else{throw Violation("invalidSignal")}
            table("ACTS",clocks.values.sorted{$0.key<$1.key},size:256)
        }
        if let cells=c.town.coverage?.cells,!cells.isEmpty {
            guard cells.allSatisfy({(0..<1<<22).contains($0.key) && $0.value<128}) else{throw Violation("badFile")}
            let rows=cells.keys.sorted().map{(UInt32($0) | UInt32(cells[$0]!)<<22).littleEndian}
            add("WARD",count:(rows.count+65535)/65536){i in
                let k=i*65536
                return rows[k..<min(k+65536,rows.count)].withUnsafeBytes{Data($0)}
            }
        }
        table("HAUL",c.town.exchange.incoming,size:48)
        table("SVCS",c.town.publicWorks?.operations ?? [],size:32)
        table("ORDR",c.town.orders?.active ?? [],size:64)
        table("DAMS",c.land.devices)
        object("WMET",c.land.waterMeter)
        let rows=c.roadFlow
        let total=rows.count*MemoryLayout<LinkMeter>.stride
        add("VOLS",count:WorldFile.parts(total)){i in WorldFile.slice(rows,i)}
        if let field=c.town.environment.fields {
            let per=16384
            guard field.cells.count==field.domain.count else{throw Violation("badFile")}
            add("ECOF",count:(field.cells.count+per-1)/per){i in
                let lo=i*per,hi=min(lo+per,field.cells.count)
                return field.cells[lo..<hi].withUnsafeBytes{Data($0)}
            }
        }
        blocks("SURF",c.land.region.surface.pages,items:SurfaceAtlas.count)
        blocks("ELEV",c.land.region.detail,items:RegionalGrid.cells)
        blocks("RLOW",c.land.outerWater.blocks,items:RegionalWater.count)
    }
}
struct LoadedPages {
    private(set) var clockTable=[Int:DetectorClock]()
    private var hireBays=[HireBay]()
    private var bicycles=[Int:BikeRide]()
    private var posts=[PatrolPoint]()
    private(set) var penalties=[PenaltyNotice]()
    private var metro:Railway?
    private var lines=[Line]()
    private var serviceCalls=[StationCall]()
    private var phoneTrips=[FelRadioTrip]()
    private var hasOldBoundary=false
    private var manifest:MapManifest?
    private var samples=[UInt16]()
    private var areas=[PlanningArea]()
    private var campuses=[Campus]()
    private var airPage:AirfieldPage?
    private var port:Harbor?
    private var districts=[Int:UInt8]()
    private var cargo=[Shipment]()
    private var calls=[ServiceRun]()
    private var orders=[HomeOrder]()
    private var devices=[WaterWorks](),waterMeter=WaterVariation()
    private var eco=[EcologyCell]()
    private var volumes=[LinkMeter]()
    private var ground=RegionalSurface(),channels=RegionalWater()
    static func block<T>(_ p:Archive.Part,count:Int,type:T.Type)throws->(Int,[T]){
        let stride=MemoryLayout<T>.stride
        guard p.payload.count==8+stride*count else{throw Violation("badFile")}
        return p.payload.withUnsafeBytes{b in
            let key=Int(Int64(littleEndian:b.loadUnaligned(as:Int64.self)))
            let values=[T](unsafeUninitializedCapacity:count){out,n in
                UnsafeMutableRawBufferPointer(out).copyMemory(from:UnsafeRawBufferPointer(rebasing:b[8...]))
                n=count
            }
            return (key,values)
        }
    }
    mutating func accept(_ p:Archive.Part,_ decoder:PropertyListDecoder)throws->Bool{
        switch p.tag {
        case "CYCL":
            let page=try decoder.decode([HireBay].self,from:p.payload)
            guard hireBays.count==64*p.index,(1...64).contains(page.count),
                  hireBays.count+page.count<=CycleService.limit,page.allSatisfy(\.valid) else{throw Violation("badFile")}
            hireBays+=page
        case "HIRE":
            let rows=try decoder.decode([BikeRide].self,from:p.payload)
            guard bicycles.count==256*p.index,(1...256).contains(rows.count),bicycles.count+rows.count<=Traffic.cap else{throw Violation("badFile")}
            for trip in rows {
                guard bicycles.updateValue(trip,forKey:trip.bicycle)==nil else{throw Violation("badFile")}
            }
        case "CCTV":
            let page=try decoder.decode([PatrolPoint].self,from:p.payload)
            guard posts.count==1024*p.index,(1...1024).contains(page.count),
                  posts.count+page.count<=Plan.maxSamples,page.allSatisfy(\.valid) else{throw Violation("badFile")}
            posts+=page
        case "FINE":
            let page=try decoder.decode([PenaltyNotice].self,from:p.payload)
            guard penalties.count==512*p.index,(1...512).contains(page.count),
                  penalties.count+page.count<=Traffic.maxBays,
                  page.allSatisfy(\.validArchive) else{throw Violation("badFile")}
            penalties+=page
        case "LINE":
            let group=try decoder.decode([Line].self,from:p.payload)
            guard (1...8).contains(group.count),p.index*8==lines.count,lines.count+group.count<=128 else{throw Violation("badMetro")}
            lines+=group
        case "METR":
            guard metro==nil,p.index==0 else{throw Violation("badMetro")}
            metro=try decoder.decode(Railway.self,from:p.payload)
            guard metro?.tracks.isEmpty==true else{throw Violation("badMetro")}
        case "TUBE":
            let batch=try decoder.decode([Track].self,from:p.payload)
            guard let first=batch.first,batch.count==1,p.index<2048,
              metro?.tracks.count==p.index,metro?.tracks[first.id]==nil,first.valid else{throw Violation("badMetro")}
            metro?.tracks[first.id]=first
        case "CELL":
            let b=MemoryLayout<FelRadioTrip>.stride,n=p.payload.count/b
            guard p.index*8192==phoneTrips.count,(1...8192).contains(n),n*b==p.payload.count,
                  phoneTrips.count+n<=Population.limit else{throw Violation("badFile")}
            try p.payload.withUnsafeBytes{raw in
                for j in 0..<n {
                    let v=raw.loadUnaligned(fromByteOffset:j*b,as:FelRadioTrip.self)
                    guard v.actor>0,v.origin>0,v.destination>0,(-100_000_000...3599).contains(v.depart),
                          v.finish>=max(0,v.depart),(0...3).contains(v.mode),
                          abs(v.viaX)<65536,abs(v.viaZ)<65536,
                          v.first.validRide,v.second.validRide,(v.mode==2)==(v.first.line>0),
                          v.mode==2 || v.second.line==0 else{throw Violation("badFile")}
                    phoneTrips.append(v)
                }
            }
        case "CALS":
            let b=MemoryLayout<FelCall>.stride
            let n=p.payload.count/b
            guard p.index*8192==serviceCalls.count,n*b==p.payload.count,n<=8192,
              serviceCalls.count+n<=1_048_576 else{throw Violation("badMetro")}
            p.payload.withUnsafeBytes{raw in
                for j in 0..<n {serviceCalls.append(StationCall(raw.loadUnaligned(fromByteOffset:j*b,as:FelCall.self)))}
            }
        case "MAPD":
            guard manifest==nil,p.index==0 else{throw Violation("invalidSurvey")}
            manifest=try MapManifest.decode(p.payload)
        case "DEMR":try MapProject.append(p,to:&samples,spec:manifest)
        case "VOLS":
            let size=MemoryLayout<LinkMeter>.stride,n=p.payload.count/size
            guard p.index*(Archive.maximumPart/size)==volumes.count,n>0,n*size==p.payload.count,volumes.count+n<=400000 else{throw Violation("badFile")}
            p.payload.withUnsafeBytes{b in
                let group=[LinkMeter](unsafeUninitializedCapacity:n){out,count in UnsafeMutableRawBufferPointer(out).copyMemory(from:b);count=n}
                volumes+=group
            }
        case "ECOF":
            let size=MemoryLayout<EcologyCell>.stride,n=p.payload.count/size
            guard p.index*16384==eco.count,n>0,n<=16384,size*n==p.payload.count,eco.count+n<=512*512 else{throw Violation("badFile")}
            p.payload.withUnsafeBytes{b in
                let cells=[EcologyCell](unsafeUninitializedCapacity:n){out,count in
                    UnsafeMutableRawBufferPointer(out).copyMemory(from:b)
                    count=n
                }
                eco+=cells
            }
        case "ORDR":
            let tasks=try decoder.decode([HomeOrder].self,from:p.payload)
            guard orders.count==p.index*64,(1...64).contains(tasks.count),orders.count+tasks.count<=DeliveryDesk.limit,
                  tasks.allSatisfy(\.valid) else{throw Violation("badFile")}
            orders+=tasks
        case "SVCS":
            let tasks=try decoder.decode([ServiceRun].self,from:p.payload)
            guard calls.count==p.index*32,(1...32).contains(tasks.count),calls.count+tasks.count<=PublicWorks.limit,
                  tasks.allSatisfy(\.valid) else{throw Violation("badFile")}
            calls+=tasks
        case "WARD":
            guard !p.payload.isEmpty,p.payload.count%4==0,p.payload.count<=262144,districts.count==p.index*65536,
                  districts.count+p.payload.count/4<=DistrictMap.limit else{throw Violation("badFile")}
            try p.payload.withUnsafeBytes{raw in
                for offset in stride(from:0,to:raw.count,by:4) {
                    let word=UInt32(littleEndian:raw.loadUnaligned(fromByteOffset:offset,as:UInt32.self))
                    let key=Int(word&0x3fffff)
                    guard districts[key]==nil,word>>22<128 else{throw Violation("badFile")}
                    districts[key]=UInt8(word>>22)
                }
            }
        case "ACTS":
            let rows=try decoder.decode([DetectorClock].self,from:p.payload)
            guard p.index*256==clockTable.count,(1...256).contains(rows.count),clockTable.count+rows.count<=65536 else{throw Violation("invalidSignal")}
            for row in rows {
                guard row.valid,clockTable[row.key]==nil else{throw Violation("invalidSignal")}
                clockTable[row.key]=row
            }
        case "PORT":
            guard p.index==0,port==nil else{throw Violation("invalidHarbor")}
            let h=try decoder.decode(Harbor.self,from:p.payload)
            guard h.valid,h.services.isEmpty else{throw Violation("invalidHarbor")}
            port=h
        case "SHIP":
            let group=try decoder.decode([Sailing].self,from:p.payload)
            guard let s=group.first,s.valid,group.count==1,p.index==port?.services.count,p.index<Harbor.maxSailings else{throw Violation("invalidHarbor")}
            port?.services.append(s)
        case "AIRP":
            let group=try decoder.decode([AirfieldPage].self,from:p.payload)
            guard group.count==1 else{throw Violation("invalidCampus")}
            try group[0].attach(to:&campuses,following:airPage)
            airPage=group[0]
        case "CMPX":
            let group=try decoder.decode([Campus].self,from:p.payload)
            guard let entry=group.first,group.count==1,p.index==campuses.count,campuses.count<128,entry.valid else{throw Violation("invalidCampus")}
            campuses.append(entry)
        case "ZONE":
            let list=try decoder.decode([PlanningArea].self,from:p.payload)
            guard areas.count==p.index*48,(1...48).contains(list.count),areas.count+list.count<=256,list.allSatisfy(\.valid)
                else{throw Violation("invalidArea")}
            areas+=list
        case "HAUL":
            let shipments=try decoder.decode([Shipment].self,from:p.payload)
            guard cargo.count==p.index*48,(1...48).contains(shipments.count),cargo.count+shipments.count<=16384,shipments.allSatisfy(\.valid)
                else{throw Violation("badFile")}
            cargo+=shipments
        case "DAMS":
            let entries=try decoder.decode([WaterWorks].self,from:p.payload)
            guard devices.count==p.index*128,(1...128).contains(entries.count),entries.allSatisfy(\.valid),devices.count+entries.count<=512 else{throw Violation("badFile")}
            devices+=entries
        case "WMET":
            guard p.index==0 else{throw Violation("badFile")}
            waterMeter=try decoder.decode(WaterVariation.self,from:p.payload)
            guard [waterMeter.supplied,waterMeter.removed,waterMeter.through,waterMeter.hydroKWh,
                   waterMeter.tracer,waterMeter.rounding].allSatisfy(\.isFinite) else{throw Violation("badFile")}
        case "TILE":
            // Removed from new saves. Pre-0.10 ownership data has no
            // gameplay effect, including when a partially opened city loads.
            guard !hasOldBoundary,p.index==0,p.payload.count<=65536 else{throw Violation("badFile")}
            hasOldBoundary=true
        case "SURF":
            let (k,values)=try Self.block(p,count:SurfaceAtlas.count,type:UInt32.self)
            guard (0..<16384).contains(k),p.index==ground.surface.pages.count,
                  ground.surface.pages[k]==nil,ground.surface.pages.count<SurfaceAtlas.limit,
                  values.allSatisfy(SurfaceAtlas.valid) else{throw Violation("badFile")}
            ground.surface.pages[k]=values
        case "ELEV":
            let (k,values)=try Self.block(p,count:RegionalGrid.cells,type:Float.self)
            guard (0..<16384).contains(k),ground.detail[k]==nil,
                  ground.detail.count<RegionalSurface.maximumBlocks,
                  values.allSatisfy({(-60...220).contains($0)}) else{throw Violation("badFile")}
            ground.detail[k]=values
        case "RLOW":
            let (k,values)=try Self.block(p,count:RegionalWater.count,type:V4.self)
            guard (0..<16384).contains(k),channels.blocks[k]==nil,
                  channels.blocks.count<RegionalWater.maximum,
                  values.allSatisfy({$0.x>=0 && $0.x<1000 && abs($0.y)<20000 && abs($0.z)<20000 && $0.w>=0 && $0.w<1e6}) else{throw Violation("badFile")}
            channels.blocks[k]=values
        default:return false
        }
        return true
    }
    func apply(_ c:inout City)throws{
        if !hireBays.isEmpty || !bicycles.isEmpty {
            guard c.town.cycling?.bays.isEmpty==true,c.town.cycling?.claims.isEmpty==true else{throw Violation("badFile")}
            c.town.cycling?.bays=hireBays;c.town.cycling?.claims=bicycles
        }
        if !posts.isEmpty {
            guard c.town.watch?.posts.isEmpty==true else{throw Violation("badFile")}
            c.town.watch?.posts=posts
        }
        if c.town.watch != nil {
            let policies=c.town.cycleRules,main=c.town.cyclePolicy(-1)
            guard c.town.watch?.indexStations(policies,global:main)==true else{throw Violation("badFile")}
        }
        guard eco.count==c.town.environment.fields?.domain.count ?? 0,eco.allSatisfy(\.valid) else{throw Violation("badFile")}
        c.town.environment.fields?.cells=eco
        guard volumes.allSatisfy(\.valid) else{throw Violation("badFile")}
        c.roadFlow=volumes
        if !lines.isEmpty {
            guard c.town.lines.isEmpty else{throw Violation("badMetro")}
            c.town.lines=lines
        }
        if !serviceCalls.isEmpty {
            guard c.town.calls?.isEmpty != false else{throw Violation("badMetro")}
            c.town.calls=serviceCalls
        }
        if !phoneTrips.isEmpty {
            c.radio.trips=phoneTrips
            c.radio.hour=c.town.hour
        }
        if let metro {
            guard c.town.metro==nil else{throw Violation("badMetro")}
            c.town.metro=metro
        }
        if !districts.isEmpty {
            guard c.town.coverage?.cells.isEmpty==true else{throw Violation("badFile")}
            c.town.coverage?.cells=districts
        }
        guard airPage?.final != false else{throw Violation("invalidCampus")}
        if !campuses.isEmpty {
            guard c.town.campuses?.isEmpty != false else{throw Violation("invalidCampus")}
            c.town.campuses=campuses
        }
        if let port {
            guard c.town.harbor==nil,port.valid else{throw Violation("invalidHarbor")}
            c.town.harbor=port
        }
        if !areas.isEmpty {
            guard c.town.areas?.isEmpty != false,Set(areas.map(\.id)).count==areas.count,areas.allSatisfy({c.town.districts.indices.contains($0.district)}) else{throw Violation("invalidArea")}
            c.town.areas=areas
        }
        if !orders.isEmpty {
            guard c.town.orders?.active.isEmpty==true else{throw Violation("badFile")}
            c.town.orders?.active=orders
        }
        if !calls.isEmpty {
            guard c.town.publicWorks?.operations.isEmpty==true,Set(calls.map(\.id)).count==calls.count else{throw Violation("badFile")}
            c.town.publicWorks?.operations=calls
        }
        if !cargo.isEmpty {
            guard c.town.exchange.incoming.isEmpty else{throw Violation("badFile")}
            c.town.exchange.incoming=cargo
        }
        guard Set(devices.map(\.id)).count==devices.count else{throw Violation("badFile")}
        c.land.devices=devices;c.land.waterMeter=waterMeter
        c.land.region=ground;c.land.outerWater=channels
        if let manifest{c.land.region.datum=try SurveySheet(manifest,raw:samples)}
    }
}
