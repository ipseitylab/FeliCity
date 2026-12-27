import Testing
import simd
@testable import Felicity

struct FarProxyTests {
    @Test func proxyPrecedesEachSharedBuildingExactlyOnce() {
        var bank=ModelBank()
        for item in BuildingAsset.catalogue {
            let form=BuildingForm(item),geometry=Exterior(form)
            let start=bank.mesh.count
            let m=bank.model(form)
            let proxy=geometry.farProxy
            #expect(!proxy.isEmpty && proxy.count<=30 && proxy.count%3==0)
            #expect(start+proxy.count==Int(m.spans.x))
            #expect(Int(m.proxyCount)==proxy.count && Int(m.spans.w)==geometry.count)
            #expect(bank.model(form).spans==m.spans)
            #expect(bank.mesh.count==start+proxy.count+geometry.count)
            for i in stride(from:0,to:proxy.count,by:3) {
                let p=proxy[i].xyz3
                #expect(length_squared(cross(proxy[i+1].xyz3-p,proxy[i+2].xyz3-p))>0)
            }
        }
    }
    @Test func vesselAndPierProxies() {
        for hull in SeaHull.allCases {
            for loaded in [true,false] {
                let proxy=Exterior(hull:hull,loaded:loaded).farProxy
                #expect(!proxy.isEmpty && proxy.count<=36)
            }
        }
        for kind in WharfKind.allCases {
            let proxy=Exterior(wharf:kind).farProxy
            #expect(!proxy.isEmpty && proxy.count<=36)
        }
        let r=MaritimePass.Ranges(proxy:0,start:30,base:306,medium:990,near:5010)
        #expect(r.vertices(-1)==0..<30)
        #expect(r.vertices(0)==30..<306)
        #expect(r.vertices(1)==30..<990)
        #expect(r.vertices(2)==30..<5010)
    }
}
