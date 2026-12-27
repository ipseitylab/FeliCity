import Foundation
import simd

struct LibrarySite:Sendable {
    var origin,axis:V4
    var spans:SIMD4<UInt32>
    init(_ lot:Lot,_ base:Float,height:Float,scale:Float=1,y:Float=1,spans:SIMD4<UInt32> = .zero) {
        origin=V4(xyz(lot.center,base),height*y)
        axis=V4(lot.tangent.x,lot.tangent.y,scale,y)
        self.spans=spans
    }
    init(at p:V3,axis dir:V2,height:Float,spans:SIMD4<UInt32>) {
        origin=V4(p,height);axis=V4(dir.x,dir.y,1,1);self.spans=spans
    }
    func world(_ q:V3)->V3 {
        let n=V2(axis.x,axis.y)
        return origin.xyz3+xyz((n*q.x+perp(n)*q.z)*axis.z,q.y*axis.w)
    }
}

struct ParkedRotor:Sendable {
    let base:Int,bay:Int
    let position:V3,heading:V2
    let line:FlightLine
    let lotIndex:Int
}
struct ModelBank:Sendable {
    struct Model:Sendable {
        var spans:SIMD4<UInt32>
        var proxyCount:UInt32
        var height:Float
        var trees:[V4]
        var lamps:[V3]
        var stands:[LandingCircle]
    }
    var mesh=VertexSlab()
    var sites=[LibrarySite]()
    var pads=[ParkedRotor]()
    var dispatch=[DispatchSite]()
    var launchSites=[LaunchSite]()
    var repaints=[Int:UInt32]()
    var keys=[BuildingForm:Model]()
    var bytes:Int {mesh.count*16+repaints.count*32+sites.count*MemoryLayout<LibrarySite>.stride}
    mutating func model(_ spec:BuildingForm,art:[Data]=[])->Model{
        if let present=keys[spec] {return present}
        let source=Exterior(spec,art:art)
        let proxy=source.farProxy
        mesh.append(contentsOf:proxy)
        let spans=SIMD4<UInt32>(UInt32(mesh.count),UInt32(source.envelope.count),
                                 UInt32(source.envelope.count+source.features.count),UInt32(source.count))
        mesh.append(contentsOf:source.envelope)
        mesh.append(contentsOf:source.features)
        mesh.append(contentsOf:source.trim)
        let m=Model(spans:spans,proxyCount:UInt32(proxy.count),height:source.height,trees:source.trees,lamps:source.lamps,stands:source.stands)
        keys[spec]=m
        return m
    }
}
extension Geometry {
    /// Old lots retain their original parcel and economics. A selection of
    /// contemporary exteriors adapts to those older, smaller parcels as well.
    mutating func installModel(_ lot:Lot,base:Float,hour:Int,index:Int,art:[Data]=[],concertLive:Bool=false)->Bool {
        var copy=lot
        let legacy=lot.asset==nil
        if legacy {
            guard !lot.damaged,hour>=lot.born+3 else{return false}
            if lot.kind.daySchool || lot.kind.governmentFacility {copy.edition = .local}
            else if lot.kind == .garage {copy.edition = .district}
            else if let preset=lot.adaptedAirAsset {copy.edition=preset.edition}
            else if lot.campus?.sockets.isEmpty == false {return false}
            else if lot.industry != nil {copy.edition = .district}
            else {switch lot.kind {
            case .park,.stadium:copy.edition = .local
            case .clinic,.hospital,.fire,.traumaBase,.fireBase,.college,.university,.welfareCenter,.police,.policeHQ,
                 .post,.postHub,.taxiStand,.disasterResponse,.station,.airport,.scienceCentre,.operaHouse,.artMuseum,.publicLibrary:
                copy.edition = .local
            case .works,.warehouse:copy.edition = .district
            case .apartment,.mixed,.eco,.affordable,.tech,.corporate,.tower,.finance,.hotel,.office:
                if cityMesh.active && lot.id%73 != 0 || !cityMesh.active && lot.id%3==0 {return false}
                if let forced=lot.customization?.floors,forced>40 {return false}
                copy.edition = lot.customization?.floors != nil || lot.id%3 != 0 ? .district:.local
            default:return false
            }}
        }
        guard let asset=copy.appearance else{return false}
        var (form,scale,vertical)=lot.adaptedModel(asset,hour)
        form.concertLive=concertLive && lot.isConcertArena && form.phase==0
        let model=cityMesh.library.model(form,art:art)
        let extent=length(lot.footprint)*0.5
        let radius=extent>35 ? -sqrt(extent*extent+model.height*model.height)-2:model.height
        let site=LibrarySite(lot,base,height:radius,scale:scale,y:vertical,spans:model.spans)
        cityMesh.library.place(site,tint:lot.tint)
        let drive=lot.drivePlan
        for p in model.trees {
            if p.y*vertical<1.8 && p.z*scale>drive.portal-0.57 && drive.crosses(p.x*scale) {continue}
            forest.append(V4(site.world(p.xyz3),p.w*scale))
        }
        for p in model.lamps {lamps.append(site.world(p))}
        if form.phase==0,form.shell==nil,let layout=lot.dispatchYard ?? lot.salesDisplay {
            cityMesh.library.dispatch.append(DispatchSite(id:lot.id,index:index,site:site,layout:layout))
        }
        if form.phase==0,form.shell==nil,lot.industry == .spaceport {
            let layout=LaunchLayout(lot.footprint*0.5,asset.edition)
            cityMesh.library.launchSites.append(LaunchSite(id:lot.id,index:index,site:site,layout:layout))
        }
        if form.phase==0,!model.stands.isEmpty,let line=lot.flightLine {
            for (i,spot) in model.stands.enumerated(){
                let location=site.aircraftPosition(spot)
                cityMesh.library.pads.append(ParkedRotor(base:lot.id,bay:i,position:location,
                    heading:perp(lot.tangent),line:line,lotIndex:index))
            }
        }
        return true
    }
}
extension ModelBank {
    /// Keep each object-stage launch below 512 mesh threadgroups even
    /// when a large civic building needs several near-detail packets.
    mutating func place(_ site:LibrarySite,tint:Int=0) {
        var start:UInt32=0
        while start<site.spans.w {
            var batch=site
            let limit:UInt32=60*512
            batch.spans.x+=start
            for i in 1...3 {batch.spans[i]=min(limit,max(site.spans[i],start)-start)}
            if (101...0xffffff).contains(tint) {repaints[sites.count]=UInt32(tint)}
            sites.append(batch)
            start+=limit
        }
    }
}

extension Exterior {
    /// Distant massing derived from the actual shell, independent of the
    /// parcel dimensions. Omit paving around tall volumes. Sample the largest
    /// projected face in each orientation for a stable roof and facade tint.
    var farProxy:[V4] {
        guard let first=envelope.first else{return []}
        var bottom=first.y,top=first.y
        for vertex in envelope {bottom=min(bottom,vertex.y);top=max(top,vertex.y)}
        let cutoff=bottom+0.08*(top-bottom)
        var lo=V2(repeating:Float.greatestFiniteMagnitude),hi = -lo
        var roof=Float(Finish.roof),wall=Float(Finish.limestone)
        var roofArea:Float=0,wallArea:Float=0
        for i in stride(from:0,to:envelope.count,by:3) {
            let a=envelope[i],b=envelope[i+1],c=envelope[i+2]
            if max(a.y,b.y,c.y)<cutoff {continue}
            let area=abs(cross(b.xyz3-a.xyz3,c.xyz3-a.xyz3))
            if area.y>roofArea {roofArea=area.y;roof=a.w}
            if area.x+area.z>wallArea {wallArea=area.x+area.z;wall=a.w}
            for k in i..<(i+3) {
                let p=envelope[k].xyz3.plane
                lo=simd_min(lo,p);hi=simd_max(hi,p)
            }
        }
        let center=(lo+hi)*0.5
        let span=simd_max(hi-lo,V2(repeating:0.125))
        var proxy=self
        proxy.tier=0;proxy.envelope=[]
        proxy.block(center.x,center.y,top,span.x,span.y,top-bottom,Int(wall),top:Int(roof))
        return proxy.envelope
    }
}
