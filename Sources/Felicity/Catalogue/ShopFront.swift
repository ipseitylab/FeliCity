import Foundation
import simd

extension Exterior {
    /// Illuminated fascia, returned edges and a small strip light below
    /// the sign box. Letter spacing uses metres, independently of glyphs.
    mutating func shopSign(_ name:String,at p:V3,width:Float) {
        let paint=SignPaint.shop(name)
        let h=min(0.467,width/(1.35*Float(max(1,name.count))))
        let old=tier
        tier=1
        block(p.x,p.z-0.147,p.y+0.367,width,0.408,0.729,paint.face,top:Finish.alloy,soffit:true)
        tier=2
        notice(name,at:p+V3(0,0,0.075),height:h,paint:paint)
        block(p.x,p.z-0.068,p.y-0.365,width-0.18,0.084,0.032,Finish.beacon)
        tier=old
    }

    mutating func shopFront(_ front:Float,_ width:Float,_ top:Float) {
        let local=edition == .local
        let count=edition == .regional ? 5:3
        let pitch=(width-0.28)/Float(count)
        let tea=type == .leisure
        let fresh=type == .organic
        let mall=type == .department
        let pigment=fresh ? 0x516750:mall ? 0x49342b:tea ? 0x8f3930:edition.choose(0xab5034,0x334958,0xb96c3a)
        let names:[String]
        switch type {
        case .leisure:names=["CAFE",edition.choose("花园咖啡","剧院","中央广场"),"TEA"]
        case .organic:names=["GARDEN","生鲜超市","MARKET"]
        case .department:names=["STUDIO","中央百货","PLAZA"]
        default:names=edition.choose(["生活","便利店","24H"],["花店","书店","面包坊"],["书店","便利店","茶室","西点","餐厅"])
        }
        let y=top-0.524
        for j in 0...count {
            let x=(Float(j)-Float(count)*0.5)*pitch
            tier=1
            block(x,front+0.081,top-0.012,0.224,0.337,top,tea ? Finish.cedar:Finish.limestone)
            if j==count {continue}
            let mid=x+pitch/2
            let name=names[count==5 && names.count==3 ? min(j/2,2):j]
            if count==3 || names.count==5 || j%2==0 {
                shopSign(name,at:[mid,y,front+0.28],width:pitch-0.13)
            }
            if j==count/2 {
                block(mid,front+0.13,2.943,pitch-0.23,0.167,0.13,Finish.steel)
                if !mall {continue}
            }
            if j != count/2 {
                block(mid,front+0.084,0.43,pitch-0.21,0.22,0.42,tea ? Finish.clinker:Finish.timber)
                block(mid,front+0.133,0.45,pitch-0.152,0.355,0.061,Finish.charcoal)
                for side:Float in [-1,1] {
                    block(mid+pitch*0.279*side,front+0.075,2.961,0.072,0.156,2.574,Finish.charcoal)
                }
            }
            // Folded valances and brackets. A clear band above each
            // awning keeps the illuminated lettering readable from below.
            let far=front+(mall ? 1.94:1.51)
            let edge=mall ? Float(2.791):2.552
            let bound=y-0.347
            let colors=(local || tea) && !mall ? 7:1
            for k in 0..<colors {
                let start=x+0.127+(pitch-0.254)*Float(k)/Float(colors)
                let end=start+(pitch-0.254)/Float(colors)
                let roof=k%2==0 ? pigment:Finish.canvas
                quad([start,bound,front+0.165],[end,bound,front+0.165],[end,edge,far],[start,edge,far],roof)
                block((start+end)/2,far,edge,end-start,0.077,0.177,roof)
            }
            tier=2
            for dx:Float in [-1,1] {
                let a=mid+dx*(pitch*0.5-0.194)
                tube([a,bound+0.023,front+0.079],[a,edge-0.085,far],0.032,0.046,Finish.alloy,sides:4)
            }
            if j%2==0 {glow(mid,far-0.14,edge-0.12)}
        }
        if tea && d-front>3.53 {
            let run=min(3.26,d-front-0.71)
            for dir:Float in [-1,1] {
                let x=dir*pitch
                post(x,front+run,0.015,0.79,0.061,Finish.charcoal)
                post(x,front+run,0.78,0.864,0.462,Finish.timber,sides:12)
                for s:Float in [-1,1] {
                    block(x+s*0.827,front+run,0.511,0.406,0.453,0.088,Finish.cedar)
                    block(x+s*1.016,front+run,0.91,0.049,0.455,0.442,pigment)
                    post(x+s*0.827,front+run,0.014,0.455,0.096,Finish.steel)
                }
            }
        }
        tier=0
    }
}
