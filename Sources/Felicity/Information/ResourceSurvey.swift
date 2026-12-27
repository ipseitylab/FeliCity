import Foundation
import simd

struct Vein:Equatable,Sendable {
    let center:V2,radius:Float
    let kind:Deposit,grade:Float
    func strength(at p:V2)->Float {
        let x=distance_squared(p,center)/(radius*radius)
        return max(0,grade*(1-smooth((x-0.12)/0.88)))
    }
}
/// Generate only the cells touched by production or by the visible map. The seed is
/// the map's own seed, so samples remain stable through saves without rasterising
/// the entire 32 km square into the editable surface atlas.
struct ResourceSurvey:Sendable {
    static let pitch:Float=430
    let seed:UInt32
    let painted:SurfaceAtlas
    init(_ land:Land) {self.init(seed:land.region.sheet.manifest.seed,painted:land.region.surface)}
    init(seed:UInt32,painted:SurfaceAtlas) {self.seed=seed;self.painted=painted}
    func vein(_ x:Int,_ y:Int)->Vein {
        let key=(x &* 809 &+ y &* 76561) &* 173 &+ Int(seed)
        let rx=hashF(key &+ 2)*0.22+0.39,ry=hashF(key &+ 3)*0.22+0.39
        let p=V2(Float(x)+rx,Float(y)+ry)*Self.pitch
        let raw=1+min(5,Int(hashF(key)*6))
        return Vein(center:p,radius:104+hashF(key &+ 16)*62,kind:Deposit(rawValue:UInt32(raw)) ?? .stone,
                    grade:0.48+hashF(key &+ 7)*0.49)
    }
    func sample(_ p:V2)->(kind:Deposit,grade:Float) {
        let stamp=painted.sample(p)
        if let kind=Deposit(rawValue:(stamp>>4)&15),kind != .none {
            return (kind,Float((stamp>>8)&255)/255)
        }
        let field=vein(Int(floor(p.x/Self.pitch)),Int(floor(p.y/Self.pitch)))
        let q=field.strength(at:p)
        return q>0.01 ? (field.kind,q):(.none,0)
    }
    func productivity(_ item:Product,at p:V2)->Float {
        let (kind,q)=sample(p)
        return kind.supplies(item) ? 1+0.8*q:1
    }
    func wellFlow(_ p:V2)->Float {
        let (kind,q)=sample(p)
        return kind == .aquifer ? 1+q:1
    }
}
extension FieldSamples {
    mutating func resources(_ land:Land) {
        let survey=ResourceSurvey(land)
        let lo=window.origin,hi=lo+window.span,scale=ResourceSurvey.pitch
        for y in Int(floor(lo.y/scale))...Int(floor(hi.y/scale)) {
            for x in Int(floor(lo.x/scale))...Int(floor(hi.x/scale)) {
                let v=survey.vein(x,y)
                add(v.center,v.center,radius:v.radius,value:v.grade,kind:5,altitude:Float(v.kind.rawValue))
            }
        }
        // Authored 2 m deposits take precedence. Merge consecutive equal samples
        // into stripes so even dense painted districts do not produce per-pixel draws.
        let step=clamp(Int(spacing/2),1,32)
        for (page,pixels) in survey.painted.pages {
            let corner=RegionalGrid.corner(page)
            if simd_reduce_min(corner+256-lo)<0 || simd_reduce_min(hi-corner)<0 {continue}
            for y in stride(from:0,to:128,by:step) {
                var x=0
                while x<128 {
                    let code=pixels[y*128+x]&0xfff0
                    if code==0 {x+=step;continue}
                    let first=x
                    repeat{x+=step}while x<128 && (pixels[y*128+x]&0xfff0)==code
                    let a=corner+V2(Float(2*first+step),Float(2*y+step))
                    let b=corner+V2(Float(2*x-step),Float(2*y+step))
                    add(a,b,radius:Float(step)*1.35,value:Float(code>>8)/255,kind:6,altitude:Float((code>>4)&15))
                }
            }
        }
    }
    mutating func assessments(_ town:Town) {
        let price=window.mode == .parcelPrice
        if window.mode != .provision,let field=town.environment.fields {
            let domain=field.domain
            let step=max(1,Int(window.span/(FieldDomain.pitch*100)))
            let r=FieldDomain.pitch*Float(step)*1.18
            for row in stride(from:0,to:domain.height,by:step) {
                for col in stride(from:0,to:domain.width,by:step) {
                    let i=row*domain.width+col,p=domain.center(i)
                    let cell=field.cells[i]
                    add(p,p,radius:r,value:price ? ParcelValue(cell).shade:cell.healthy,kind:4)
                }
            }
        }
        for (i,l) in town.lots.enumerated() {
            if window.mode == .provision && !l.trading && l.housing==0 {continue}
            let d=l.footprint,p=l.center
            let grade=price ? town.price(at:i).shade:window.mode == .provision ? town.provisionRating(at:i):town.environment.local(p).healthy
            let axis=l.tangent*max(0,(d.x-d.y)*0.5)
            if price {add(p,p,radius:max(73,d.y),value:grade,kind:4)}
            add(p-axis,p+axis,radius:max(10,d.y*0.58),value:grade,kind:3)
        }
    }
}

