import Testing
import simd
@testable import Felicity

struct PavementFinishTests {
    @Test func coatingsRetainEveryChannelAndNeverBecomeTerrainOrBulbs() {
        let swatches=[0,1,0xffffff,0xffcc00,0x658256,0xc3bfae,0x474e53,0x38666a,0x0000ff,0xff0000,0x00ff00,0x81ceda]
        for kind in StripKind.allCases {
            for rgb in swatches {
                let strip=Strip(kind,paint:rgb)
                let encoded=Float(PavementFinish.coating(strip,0))
                #expect(encoded>Float(0xffffff) && encoded.isFinite)
                #expect(PavementFinish.swatch(encoded)==rgb)
                let tag=encoded.bitPattern & 0xff00_0000
                if kind.active {#expect(tag==PavementFinish.lane)}
                if kind == .green {#expect(tag==PavementFinish.planted)}
            }
        }
    }

    @Test func laneMetresSurviveBothVertexRepresentations() {
        for x:Float in [-48,-42.5,-3.3,0,1.524,13.6,48] {
            let code=PavementFinish.asphalt(x,width:3.75,median:true,centered:false)
            let bits=Float(code).bitPattern
            #expect((bits & 0xff00_0000)==PavementFinish.surface)
            #expect(abs((Float(bits & 16383)-8192)/128-x)<0.005)
            #expect((bits & 0xc000)==0x4000)
            #expect(Float((bits>>16)&255)/16==3.75)
        }
        var dense=Neighborhood()
        var profile=Section.preset(.avenue)
        profile.customize()
        profile.parts?[0].paint=0x9e493b
        profile.parts?[1].paint=0x658256
        let strokes=dense.strips(profile)
        let values=dense.profile[strokes].map(\.surface.x)
        #expect(values.contains{$0.bitPattern==PavementFinish.lane|0x658256})
        #expect(values.contains{$0.bitPattern==PavementFinish.slab|0x9e493b})
        #expect(values.contains{($0.bitPattern&0xff000000)==PavementFinish.surface})
    }
}

