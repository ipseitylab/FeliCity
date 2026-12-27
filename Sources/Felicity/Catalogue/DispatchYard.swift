import Foundation
import simd

/// The production cap, lane paint, parked vehicle instances and inspector
/// share one layout. Coordinates are local to the property, street at +z.
struct DispatchYard:Sendable {
    let columns,rows:Int
    let left,top,right,aisle:Float
    static let pitch:Float=2.56,depth:Float=5.25,drive:Float=5.8
    init(_ size:V2) {
        let w=size.x/2,d=size.y/2
        aisle=w>=15 ? 5.65:0.85
        right=w-aisle
        columns=max(3,Int((right-w*0.12)/Self.pitch))
        left=right-Float(columns)*Self.pitch
        let available=d*0.992
        let pair=2*Self.depth+Self.drive
        let pairs=Int(available/pair)
        rows=max(1,pairs*2+(available-Float(pairs)*pair>=Self.depth+Self.drive ? 1:0))
        top=d-Float((rows+1)/2)*Self.drive-Float(rows)*Self.depth-min(3.2,max(0.45,d*0.073))
    }
    /// Sales stock is held by the store. Only a small number of units
    /// are put on display, away from the left-hand delivery entrance.
    init(showroom size:V2) {
        let w=size.x/2,d=size.y/2
        aisle=0;rows=1
        columns=w>=14 ? 3:w>=10 ? 2:1
        right=w*0.895
        left=right-Float(columns)*Self.pitch
        top=d*0.304-1.25+1.99
    }
    var capacity:Int {columns*rows}
    func z(_ row:Int)->Float {
        top+(Float(row)+0.5)*Self.depth+Float((row+1)/2)*Self.drive
    }
    func spot(_ index:Int)->V3 {
        V3(left+(Float(index%columns)+0.5)*Self.pitch,0.047,z(index/columns))
    }
    static func color(_ index:Int)->Int {
        let paints=[0xf5f4ef,0x214046,0xb8c8d6,0xf3f6fa,0x92c7c5,0x59647b,0xc9c8cc,0x256f96,0xeae8df,0x343d4c,0xac4443,0xeee9de]
        return paints[(index*7+index/9)%paints.count]
    }
}

extension Lot {
    var salesDisplay:DispatchYard? {industry == .evDealer ? DispatchYard(showroom:footprint):nil}
    var dispatchYard:DispatchYard? {industry == .evFactory ? DispatchYard(footprint):nil}
}

struct DispatchSite:Sendable {
    let id,index:Int
    let site:LibrarySite
    let layout:DispatchYard
    func parked(in lots:[Lot])->Int {
        let lot=lots.indices.contains(index) && lots[index].id==id ? lots[index]:lots.first{$0.id==id}
        guard let lot,lot.industry == .evFactory || lot.industry == .evDealer,!lot.damaged else{return 0}
        return clamp(lot.stock[.electricCar] ?? 0,0,layout.capacity)
    }
}

extension Exterior {
    func dispatchExhibits(_ stock:Int?=nil)->[StudioLight.Exhibit] {
        // Display cars belong only to the showroom and catalogue. In the
        // city, occupied bays are drawn by the traffic simulation.
        if spec.phase==0 && (asset.use.uniqueInstitution || asset.use == .prosecutorOffice) {
            let drive=asset.makeLot().drivePlan,body=CoachMesh(.cirrus,lod:2)
            return (0..<drive.civicSpaces).compactMap { i -> StudioLight.Exhibit? in
                guard i>1 && (i*7+3)%11<7 else{return nil}
                let (p,heading)=drive.parking(i)
                func turn(_ a:V4)->V4 {V4(a.z*heading.x,a.y,-a.x*heading.x,a.w)}
                var points=body.vertices
                for j in points.indices {
                    points[j].point=turn(points[j].point)+V4(p,0)
                    points[j].normal=turn(points[j].normal)
                }
                return StudioLight.Exhibit(vertices:points,pose:AutoInstance(.cirrus,paint:.privateUse,rgb:DispatchYard.color(i)))
            }
        }
        let sales=asset.specialization == .evDealer
        guard sales || asset.specialization == .evFactory,spec.phase==0 else{return []}
        let yard=sales ? DispatchYard(showroom:half*2):DispatchYard(half*2)
        let body=CoachMesh(.cirrus,lod:2)
        return (0..<clamp(stock ?? (sales ? yard.capacity:yard.capacity*4/5),0,yard.capacity)).map { i in
            let p=V4(yard.spot(i),0)
            let sign:Float=(i/yard.columns).isMultiple(of:2) ? 1:-1
            var points=body.vertices
            let flip=V4(sign,1,sign,1)
            for j in points.indices {
                points[j].point=points[j].point*flip+p
                points[j].normal *= flip
            }
            return StudioLight.Exhibit(vertices:points,pose:AutoInstance(.cirrus,paint:.privateUse,rgb:DispatchYard.color(i)))
        }
    }
}
