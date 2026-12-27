import Foundation
import simd

/// A palette slot above the ten-bit atlas index keeps vertex codes below
/// the mesh-normal range (-4194304) even with 1024 glyphs. A blank
/// space samples the same paint and night lighting as the letter edges.
enum SignPaint:Int,CaseIterable {
    // Keep these indices in sync with signEnamel in World.metal.
    case vermilion=1, jade, marine, cobalt, plum, ochre, porcelain, turquoise
    case chestnut, violet, bronze
    var face:Int {-512-(rawValue<<12)-36*4}
    static func shop(_ name:String)->Self {
        switch name {
        case "便利店","24H","餐厅","生鲜超市","面包烘焙店":.vermilion
        case "茶室","TEA","GARDEN","生活","花园咖啡":.jade
        case "花店","剧院","西点":.plum
        case "面包坊","MARKET","中央厨房","汽车修理厂":.ochre
        case "CAFE","日生咖啡","中央酒店","中央百货":.chestnut
        case "书店","STUDIO","中央广场","手机专卖店":.porcelain
        case "INN","PLAZA","RESORT":.violet
        case "电动汽车工厂","电动汽车展厅":.turquoise
        case "手机工厂","ATRIUM":.cobalt
        default:.marine
        }
    }
}

/// A single façade, material and glyph table. The frame selects the
/// appropriate baselines at draw time, without invalidating the model bank.
enum SignLayout:Int { case shared, bilingual, english }

extension Exterior {
    mutating func notice(_ text:String,at p:V3,axis:V2=[1,0],height h:Float,paint:SignPaint?=nil,width:Float?=nil) {
        let zh=FacadeNames.chinese(text), en=FacadeNames.english(text)
        let span=width ?? h * Self.noticeLength(text)
        guard zh != en, !zh.isEmpty, !en.isEmpty else {
            lettering(text,at:p,axis:axis,height:h,paint:paint)
            return
        }
        bilingualSign(zh,en,p,axis,h,span,paint)
    }

    mutating func bilingualSign(_ zh:String,_ en:String,_ p:V3,_ axis:V2,_ h:Float,_ span:Float,_ paint:SignPaint?) {
        hasFacadeName=true
        let a=min(h*0.548,span/Self.noticeLength(zh))
        let b=min(h*0.356,span/Self.noticeLength(en))
        let gap=h*0.088
        lettering(zh,at:p+V3(0,(b+gap)/2,0),axis:axis,height:a,paint:paint,layout:.bilingual)
        lettering(en,at:p-V3(0,(a+gap)/2,0),axis:axis,height:b,paint:paint,layout:.bilingual)
        lettering(en,at:p,axis:axis,height:min(h,span/Self.noticeLength(en)),paint:paint,layout:.english)
    }

    private static func noticeLength(_ text:String)->Float {
        text.utf16.reduce(Float(0)){$0+($1>127 ? 1.19:$1==32 ? 0.58:0.833)}
    }

    mutating func lettering(_ text:String,at p:V3,axis:V2,height h:Float,paint:SignPaint?,layout:SignLayout = .shared) {
        let letters=Array(text.uppercased().utf16)
        let right=xyz(axis,0),up=V3(0,h/2,0)
        func pitch(_ unit:UInt16)->Float {h*(unit>127 ? 1.19:unit==32 ? 0.58:0.833)}
        var start:Float = -letters.reduce(Float(0)){$0+pitch($1)}/2
        for b in letters {
            let span=pitch(b)
            defer {start+=span}
            guard let id=StencilAtlas.index[b],b != 32 else{continue}
            let half=right*((b>127 ? 0.5:0.367)*h)
            let c=p+right*(start+span/2)
            let ink=Float(-512-id*4-((paint?.rawValue ?? 0)<<12)-(layout.rawValue<<16))
            let a=V4(c-half+up,ink),b=V4(c+half+up,ink-1),d=V4(c-half-up,ink-2),e=V4(c+half-up,ink-3)
            if tier==0 {envelope += [a,b,e,a,e,d]}
            else if tier==1 {features += [a,b,e,a,e,d]}
            else {trim += [a,b,e,a,e,d]}
        }
    }
}
