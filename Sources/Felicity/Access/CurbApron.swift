import Foundation
import simd

/// Lower the kerb next to the carriageway, without turning the walking
/// line into a succession of ramps. Record both ends of the section to
/// taper the kerb along the street. A paired 4-bit fraction keeps profile
/// reuse high on the city mesh and fixes a maximum height error of 5 mm.
struct CurbApron:Hashable,Sendable {
    let lower:SIMD4<UInt8> // left start, left end, right start, right end
    let openings:Int

    static let wing:Float=0.95
    static let gutter:Float=0.24
    static let flat=CurbApron(openings:0)
    init(openings:Int) {
        let a:UInt8=openings&1 != 0 ? 15:0,b:UInt8=openings&2 != 0 ? 15:0
        lower=[a,a,b,b];self.openings=openings
    }
    init(road:Int,section:Section,estates:EstateIndex,a:V2,b:V2,na:V2,nb:V2) {
        let radius=section.half
        let start=a-na*radius,end=b-nb*radius
        let left=Self.lowering(start,end,-(na+nb)*0.5,road,estates)
        let right=Self.lowering(a+na*radius,b+nb*radius,(na+nb)*0.5,road,estates)
        lower=[left.a,left.b,right.a,right.b]
        openings=(left.clear ? 1:0)|(right.clear ? 2:0)
    }
    private static func lowering(_ a:V2,_ b:V2,_ normal:V2,_ road:Int,_ estates:EstateIndex)
        ->(a:UInt8,b:UInt8,clear:Bool) {
        guard let mouths=estates.cuts[ParcelIndex.key((a+b)/2)] else{return (0,0,false)}
        var u:Float=0,v:Float=0,occupied=false
        for cut in mouths where cut.road==road && dot(perp(cut.axis),normal) < -0.52 {
            let edge=cut.half+gutter
            let p=a-cut.center,q=b-cut.center
            let x=dot(p,cut.axis),y=dot(q,cut.axis)
            if abs(cross2((p+q)*0.5,cut.axis))>8 {continue}
            if abs((x+y)/2)<edge {occupied=true}
            u=max(u,1-(abs(x)-edge)/wing)
            v=max(v,1-(abs(y)-edge)/wing)
        }
        return (UInt8((min(1,u)*15).rounded()),UInt8((min(1,v)*15).rounded()),occupied)
    }
    func level(_ side:Float)->V2 {
        side<0 ? V2(Float(lower.x),Float(lower.y))/15:V2(Float(lower.z),Float(lower.w))/15
    }
    var sides:Int {(lower.x+lower.y>0 ? 1:0)|(lower.z+lower.w>0 ? 2:0)|openings}

    /// Each band carries two heights at each side so the CPU and mesh-shader
    /// paths can use identical dimensions even on a curve or a grade.
    func pave(_ inner:Float,_ outer:Float,_ part:Strip,_ emit:(Float,Float,V2,V2,Int)->Void) {
        let section=level(outer)
        let side:Float=outer>inner ? 1:-1
        let edge=V2(repeating:0.18)-section*0.139
        let top=V2(repeating:0.18)
        let rise=outer-inner
        let apron=inner+side*min(1.18,abs(rise)*0.51)
        let lip=inner+side*min(0.162,abs(rise)*0.19)
        let shoulder=edge+(top-edge)*((lip-inner)/(apron-inner))
        let finish=PavementFinish.coating(part,0xc3bfae)
        emit(inner,inner,.zero,edge,0x888779)
        emit(inner,lip,edge,shoulder,0xcac7b9)
        emit(lip,apron,shoulder,top,finish)
        emit(apron,outer,top,top,finish)
        emit(outer,outer,.zero,top,0x99978d)
    }
}
