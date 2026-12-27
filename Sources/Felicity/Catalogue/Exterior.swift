import Foundation
import simd

/// Negative codes are local, façade-aligned finishes in librarySurface().
/// Positive values are actual sRGB paint swatches.
enum Finish {
    static let limestone = -1, white = -2, charcoal = -3, clinker = -4, seam = -5
    static let glass = -6, curtain = -7, jade = -8, roof = -9, concrete = -10
    static let timber = -11, alloy = -12, shutter = -13, solar = -14, canopy = -15
    static let grass = -16, asphalt = -17, brass = -18, steel = -19, pool = -20
    static let tile = -21, planted = -22, pad = -23, terra = -24, pale = -25
    static let louvers = -26, graphite = -27, rubber = -28, beacon = -29, stripe = -30
    static let guardGlass = -36, skylight = -37, pearl = -38
    // 39 is reserved for the shared wayfinding atlas.
    static let display = -40, living = -41, canvas = -42, lobby = -43, reflective = -44
    static let scrub = -45, hardstand = -46, charred = -47, settling = -48
    static let ceramic = -31, deck = -32, cedar = -33, slate = -34, screen = -35
}

struct BuildingForm:Sendable,Hashable {
    let asset:BuildingAsset
    var floors:Int
    var stalls:ParkingFacility?
    var sockets:[Int:Attachment]
    var phase:Int
    var drive:DriveLayout?
    var clearFront:V2?
    var court:HousingCourt?
    var previewLaunch=false
    var concertLive=false
    var compactStadium:Bool {asset.compactStadium}
    var yield:Product?
    var yard:IndustrialYard?
    var shell:CommunityShell?
    var fittings:FactoryFittings?
    var terminus:RailEnvelope?
    var module:CampusUnit?
    var sign:String?
    init(_ part:CampusUnit) {
        self.init(part.asset)
        module=part;floors=part.floorCount
        sign=part == .urgentCentre ? Specialty.emergencyCare.code:part.department ? Specialty.generalCare.code:part.faculty ? Subject.engineeringCourse.sign:nil
    }
    init(_ asset:BuildingAsset) {
        previewLaunch=asset.specialization == .spaceport
        self.asset=asset;yard=asset.standardYard;floors=asset.floors;stalls=asset.parking?.type;sockets=[:];phase=0
    }
    init(_ lot:Lot,_ hour:Int) {
        self.init(lot.appearance!)
        previewLaunch=false
        if lot.industry?.sector != nil {yield=lot.product}
        else if lot.kind == .works,lot.yard != nil,[Product.steel,.petrochemical].contains(lot.product) {yield=lot.product}
        yard=lot.yard;court=lot.compound;shell=lot.customization?.shell
        if court==nil && shell==nil && lot.wing==nil {
            clearFront=lot.drivePlan.clearForecourt
        }
        if lot.kind == .works {fittings=FactoryFittings(lot)}
        floors=lot.customization?.floors ?? lot.expandedSize(asset.floors)
        stalls=lot.parking?.type
        sockets=lot.campus?.sockets ?? [:]
        phase=lot.damaged ? 2:hour-lot.born<3 ? 1:0
        if let wing=lot.wing {
            module=wing.unit;floors=wing.unit.floorCount
            sign=wing.specialty?.code ?? wing.faculty?.sign
        }
    }
}

/// Exterior-only triangle library. Detail tiers are concatenated on upload.
/// Local x follows the street. Positive z faces the street.
struct Exterior {
    let spec:BuildingForm
    var asset:BuildingAsset {spec.asset}
    var type:Use {asset.specialization?.target ?? asset.use}
    var edition:BuildingEdition {asset.edition}
    var half:V2
    var w:Float {half.x}
    var d:Float {half.y}
    var tier=0
    var hasFacadeName=false
    var envelope=[V4](),features=[V4](),trim=[V4]()
    var trees=[V4]()
    var lamps=[V3]()
    var stands=[LandingCircle]()
    var height:Float=0
    var datum:Float=0
    var count:Int {envelope.count+features.count+trim.count}
    var vertices:[V4] {envelope+features+trim}
    var full:Bool {tier<2}
    var accent:Int {
        switch type {
        case .fire,.fireBase,.disasterResponse:return 0xb73d29
        case .police,.policeHQ,.prison,.jail:return 0x37547b
        case .telecom,.office,.corporate,.finance,.tech:return 0x387584
        case .traumaBase,.clinic,.hospital:return 0x0a7d81
        case .organic,.park,.cemetery:return 0x558761
        case .eco,.apartment,.mixed,.affordable,.tower:return 0x977b60
        case .retail,.post,.postHub,.taxiStand,.school:return 0xc7832f
        case .station,.airport,.port,.garage:return 0x316488
        case .welfareCenter,.evacuationHub,.shelter:return 0xc87153
        default:return type.serviceTint
        }
    }
    /// Empty local frame for infrastructure assembled from the same exterior-only primitives.
    init(componentSize size:V2) {
        spec=BuildingForm(BuildingAsset(.port,.local))
        half=size*0.5
    }
    init(_ spec:BuildingForm,art:[Data]=[]) {
        self.spec=spec;half=spec.asset.footprint*0.5
        defer {entrancePlaque()}
        envelope.reserveCapacity(500);features.reserveCapacity(1500);trim.reserveCapacity(1700)
        if let yard=spec.yard {half=yard.size*0.5}
        if let housing=spec.court {housingEstate(housing);return}
        if let structure=spec.terminus {terminal(structure);return}
        if let plan=spec.drive {half=plan.half;serviceGate(plan);return}
        if let part=spec.module {half=part.dimensions*0.5}
        let court:Int
        switch type.group {
        case .leisureGroup,.homes,.education:court=Finish.grass
        case .industry,.wasteGroup,.utilityGroup,.transportGroup:court=Finish.asphalt
        default:court=Finish.concrete
        }
        if asset.specialization == .spaceport && spec.phase==0 && spec.shell==nil {
            // Leave the terrain visible right up to the graded areas. The
            // entire registered plot still blocks buildings and tall trees.
            launchComplex()
            return
        }
        block(0,0,0,2*w,2*d,0.38,Finish.pale,top:court)
        if spec.phase != 0 {construction();return}
        if let shell=spec.shell,art.indices.contains(shell.index) {importedBuilding(shell,art[shell.index]);return}
        if let part=spec.module,!part.shared {campusModel(part);fitOut();return}
        if spec.yard != nil {industrialEstate();return}
        if let site=asset.leisureSite {leisureModel(site);fitOut();return}
        if let k=asset.specialization {
            specialized(k)
            if let settings=spec.fittings {productionEquipment(settings,at:0)}
            fitOut();return
        }
        switch type {
        case .traumaBase,.fireBase:airStation()
        case .kindergarten:nursery()
        case .courthouse,.civicHall,.legalAid,.cityHall,.financeBureau,.prosecutorGeneral,.prosecutorOffice:governmentBuilding()
        case .school,.middleSchool,.seniorHigh:
            if let site=asset.schoolSite {schoolGround(site)}
            else {daySchool()}
        case .hospital,.clinic,.welfareCenter:medicalCentre()
        case .police,.policeHQ:publicSafetyCentre()
        case .artMuseum:modernGallery()
        case .operaHouse,.publicLibrary,.scienceCentre:culturalPavilion()
        case .tech,.corporate,.finance,.office,.tower,.hotel:skyline()
        case .apartment,.mixed,.affordable:cityApartments()
        case .eco,.university,.college:terracedBlock()
        case .park:urbanPark()
        case .stadium:modernStadium()
        case .cemetery:greens()
        case .cottage,.rowhouse:houses()
        case .airport,.station,.port,.garage,.taxiStand:transport()
        case .waterworks,.treatment,.power,.wind,.solar,.heating,.transformer,.telecom:plant()
        case .offshoreBuoy,.forestWatch,.weatherRadar,.quakeStation,.observatory:instruments()
        case .works,.warehouse,.maintenance,.postHub,.garbage,.servicePoint,.snowDepot,.fire,.disasterResponse:depot()
        default:districtBuilding()
        }
        if let settings=spec.fittings {productionEquipment(settings,at:8.54)}
        fitOut()
    }
    @inline(__always) mutating func tri(_ a:V3,_ b:V3,_ c:V3,_ color:Int) {
        let tint=Float(color)
        height=max(height,a.y,b.y,c.y)
        let p=V4(a,tint),q=V4(b,tint),r=V4(c,tint)
        switch tier {
        case 0:envelope.append(p);envelope.append(q);envelope.append(r)
        case 1:features.append(p);features.append(q);features.append(r)
        default:trim.append(p);trim.append(q);trim.append(r)
        }
    }
    mutating func quad(_ a:V3,_ b:V3,_ c:V3,_ d:V3,_ color:Int){
        tri(a,b,c,color);tri(a,c,d,color)
    }
    /// A plate specified by top elevation. The underside is optional and is
    /// emitted only for cantilevers, sky bridges and exposed canopies.
    mutating func block(_ x:Float,_ z:Float,_ topY:Float,_ width:Float,_ depth:Float,_ height:Float,
                        _ walls:Int,top:Int?=nil,soffit:Bool=false,omit:Int=0){
        if width<=0 || depth<=0 || height<0 {return}
        let a=V3(x-width/2,topY,z-depth/2),b=V3(x+width/2,topY,z-depth/2)
        let c=V3(x+width/2,topY,z+depth/2),d=V3(x-width/2,topY,z+depth/2)
        let v=V3(0,height,0)
        if height>0.0001 {
            if omit&1==0 {quad(a-v,b-v,b,a,walls)}
            if omit&2==0 {quad(b-v,c-v,c,b,walls)}
            if omit&4==0 {quad(c-v,d-v,d,c,walls)}
            if omit&8==0 {quad(d-v,a-v,a,d,walls)}
            if soffit {quad(d-v,c-v,b-v,a-v,top ?? walls)}
        }
        if top != 0 {quad(a,b,c,d,top ?? walls)}
    }
    mutating func slab(_ x:Float,_ z:Float,_ y:Float,_ width:Float,_ depth:Float,_ finish:Int){
        block(x,z,y,width,depth,0,finish)
    }
    mutating func beam(_ a:V3,_ b:V3,_ width:Float,_ color:Int,_ rise:Float=0) {
        let n=perp(unit((b-a).plane))*width*0.5,v=xyz(n,0)
        quad(a-v,a+v,b+v,b-v,color)
        if rise>0 {
            let p=V3(0,rise,0)
            quad(a-v-p,a-v,b-v,b-v-p,color);quad(a+v-p,a+v,b+v,b+v-p,color)
        }
    }
    mutating func tube(_ a:V3,_ b:V3,_ r0:Float,_ r1:Float,_ finish:Int,sides:Int=8,cap:Int?=nil) {
        let v=b-a
        guard length_squared(v)>0.000001 else{return}
        let u=normalize(v)
        let f=normalize(cross(u,abs(u.y)<0.91 ? V3(0,1,0):V3(0,0,1))),g=cross(u,f)
        var n=f
        for i in 1...sides {
            let theta=2*Float.pi*Float(i)/Float(sides)
            let m=f*cos(theta)+g*sin(theta)
            quad(a+n*r0,a+m*r0,b+m*r1,b+n*r1,finish)
            if let cap {tri(b,b+n*r1,b+m*r1,cap)}
            n=m
        }
    }
    mutating func post(_ x:Float,_ z:Float,_ low:Float,_ high:Float,_ radius:Float,_ finish:Int,sides:Int=8,cap:Int?=nil){
        tube([x,low,z],[x,high,z],radius,radius,finish,sides:sides,cap:cap ?? finish)
    }
    mutating func ring(_ x:Float,_ z:Float,_ y:Float,_ radius:Float,_ width:Float,_ finish:Int,sides:Int=40) {
        var a=V2(1,0)
        for i in 1...sides {
            let theta=2*Float.pi*Float(i)/Float(sides)
            let b=V2(cos(theta),sin(theta)),p=V3(x,y,z)
            let inner=max(0,radius-width/2),outer=radius+width/2
            quad(p+xyz(a*inner,0),p+xyz(b*inner,0),p+xyz(b*outer,0),p+xyz(a*outer,0),finish)
            a=b
        }
    }
    mutating func tree(_ x:Float,_ z:Float,_ size:Float,_ y:Float=0){
        trees.append(V4(x,y,z,size))
    }
    mutating func glow(_ x:Float,_ z:Float,_ height:Float){
        lamps.append(V3(x,height,z))
    }
    mutating func screen(_ x:Float,_ z:Float,_ base:Float,_ width:Float,_ depth:Float,_ rise:Float,_ color:Int=Finish.pale) {
        if rise<0.1{return}
        let thickness:Float=0.18
        for i:Float in [-1,1] {
            block(x,z+i*(depth-thickness)*0.5,base+rise,width,thickness,rise,color)
            block(x+i*(width-thickness)*0.5,z,base+rise,thickness,depth-2*thickness,rise,color)
        }
    }
    mutating func chiller(_ x:Float,_ z:Float,_ y:Float,_ width:Float=2.8){
        let old=tier;tier=1
        block(x,z,y+1.22,width,1.76,1.22,Finish.louvers,top:Finish.alloy)
        tier=2
        for s:Float in [-1,1] {
            let q=x+s*width*0.24
            post(q,z,y+1.22,y+1.28,0.54,Finish.graphite,sides:12,cap:Finish.screen)
            ring(q,z,y+1.3,0.53,0.047,Finish.steel,sides:16)
        }
        tier=old
    }
    mutating func awning(_ x:Float,_ z:Float,_ y:Float,_ width:Float,_ depth:Float,_ trim:Int) {
        let old=tier;tier=1
        block(x,z+depth*0.5,y,width,depth,0.28,trim,top:Finish.seam,soffit:true)
        let f=z+depth-0.36
        tier=2
        for dx:Float in [-1,1] {
            block(x+dx*(width/2-0.44),f,y-0.26,0.16,0.18,y-0.26,Finish.steel)
        }
        block(x,f,y-0.31,width-0.6,0.05,0.054,Finish.beacon)
        glow(x,f,y-0.42)
        tier=old
    }
    mutating func door(_ x:Float,_ z:Float,_ width:Float=3.6,_ y:Float=0) {
        let old=tier;tier=1
        block(x,z+0.065,y+2.97,width,0.13,2.97,Finish.lobby,top:Finish.charcoal)
        tier=2
        for i:Float in [-0.5,0,0.5] {block(x+i*width,z+0.143,y+2.97,0.082,0.073,2.97,Finish.alloy)}
        for i:Float in [-1,1] {block(x+i*0.16,z+0.2,y+1.65,0.045,0.079,0.74,Finish.steel)}
        tier=old
    }
    mutating func panels(_ p:V2,_ y:Float,_ count:Int,rows:Int=1) {
        let old=tier;tier=1
        for i in 0..<count {for j in 0..<rows {
            let x=p.x+(Float(i)-Float(count-1)/2)*1.99
            let z=p.y+(Float(j)-Float(rows-1)/2)*2.58
            let u=V3(x-0.96,y+0.21,z+1),v=V3(x-0.96,y+0.99,z-1)
            let delta=V3(1.92,0,0)
            quad(u,v,v+delta,u+delta,Finish.solar)
            if rows<5 {block(x,z,y+0.52,0.145,1.08,0.52,Finish.charcoal)}
        }}
        tier=old
    }
    mutating func treesAtFront(_ count:Int){
        for i in 0..<count {
            var x=mixF(-w+1.65,w-1.65,Float(i)/Float(max(1,count-1)))
            if abs(x)<2.8 {continue}
            if let clear=spec.clearFront,x+1.02>clear.x,x-1.02<clear.y {
                // A corner planter can move outward, but never occupy the
                // turning aisle or the adjacent title just to keep a tree.
                if i==0 && clear.x > -w+2.11 {x=clear.x-1.025}
                else if i==count-1 && clear.y < w-2.11 {x=clear.y+1.025}
                else{continue}
            }
            let previous=tier
            tier=1
            let z=d-1.6
            let seat=type.group == .shops || type.group == .business
            block(x,z,0.245,1.96,1.88,0.243,Finish.pale,top:Finish.planted)
            tier=2
            if seat {
                for dz:Float in [0.738,-0.738] {
                    block(x,z+dz,0.393,1.976,0.452,0.138,Finish.cedar)
                }
            }else{
                for dx:Float in [0.661,-0.646] {
                    block(x+dx,z,0.513,0.417,1.493,0.29,Finish.canopy)
                }
            }
            tier=previous
            tree(x,z,4.1+0.68*Float(i%3),0.22)
        }
    }
}
