import Foundation
import Testing
import simd
@testable import Felicity

@Test func specialtyFitAndRestoration()throws {
    var issues=[String]()
    #expect(BuildingAsset.branches.count==SpecialUse.allCases.count*3)
    for branch in SpecialUse.allCases {
        let parents=Use.allCases.filter{$0.primary==branch.primary}
        for p in parents {
            for e in BuildingEdition.allCases {
                let asset=BuildingAsset(p,e)
                var lot=asset.makeLot(born:-13)
                try lot.specialize(branch,hour:0)
                let form=BuildingForm(lot,22),skin=Exterior(form)
                let id=branch.rawValue+"."+p.rawValue+"."+e.rawValue
                #expect(form.asset.specialization==branch && skin.type==branch.target)
                #expect(asset.footprint==lot.footprint)
                #expect(skin.count>144 && skin.count%3==0)
                var excess=V2.zero
                for pt in skin.vertices {
                    excess=simd_max(excess,abs(pt.xyz3.plane)-asset.footprint/2)
                }
                if simd_reduce_max(excess)>0.181 {issues.append("\(id) \(excess)")}
                #expect(skin.height.isFinite && skin.height>2.5)
                try lot.specialize(nil,hour:23)
                #expect(lot.kind==p && lot.appearance==asset && lot.asset==asset)
            }
        }
    }
    if !issues.isEmpty {print("Exterior bounds (\(issues.count))",issues.prefix(40).joined(separator:"\n"))}
    #expect(issues.isEmpty)
}
@Test func privateDevelopmentRetainsPlayerEditionAndBoundary()throws {
    var city=try City.start(sample:false)
    city.town=Town(sandbox:true)
    let poly=Boundary(ring:[[-595,-125],[-89,-125],[-89,85],[-595,85]])
    let area=PlanningArea(id:21,outline:poly,district:0,base:.works,specialization:.industrialTech,edition:.regional)
    _=try city.town.regulate(area,land:city.land)
    try city.plan.make(.straight,[[-553,0],[-148,0]],.preset(.street),city.land)
    let net=try Network(city.plan,land:city.land)
    let roads=StreetGraph(city.plan,net)
    for hour in stride(from:6,through:78,by:6) {
        city.town.hour=hour
        _=city.town.developSites(net,roads,land:city.land)
    }
    let built=city.town.lots
    #expect(built.count>=4)
    for l in built {
        #expect(l.appearance==BuildingAsset(.works,.regional,branch:.industrialTech))
        #expect(Plot(l).corners.allSatisfy{poly.contains($0)})
        #expect(!built.contains{l.id != $0.id && Plot(l).overlaps(Plot($0))})
    }
}
