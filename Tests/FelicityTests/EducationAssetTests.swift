import Foundation
import Testing
import simd
@testable import Felicity

struct EducationAssetTests {
    @Test func youthLibrariesKeepTheirIdentityAndPublicService() throws {
        let models=LeisureCollection.youthLibraries.models
        #expect(Set(models.map(\.id)) == ["venue-childrenLibrary","venue-teenLibrary"])
        for asset in models {
            #expect(asset.group == .education && asset.variants == models)
            #expect(BuildingAsset.index[asset.id] == asset)
            let original=asset.makeLot(born:-24)
            let saved=try JSONEncoder().encode(original)
            let lot=try JSONDecoder().decode(Lot.self,from:saved)
            #expect(lot.appearance == asset && lot.footprint == asset.footprint)
            #expect(lot.kind == .publicLibrary && lot.serviceArea == .school)
            #expect(lot.teachingSeats == 0 && lot.teachingStage == nil)
            #expect(lot.fixedJobs == asset.jobs && lot.operatingCost == asset.upkeep)
        }
    }

    @Test func schoolAndLibraryMeshesFitTheirLots() {
        let schools=[Use.school,.middleSchool,.seniorHigh].flatMap { use in
            BuildingEdition.allCases.map { BuildingAsset(use,$0) }
        }
        for asset in schools+LeisureCollection.youthLibraries.models {
            let drive=asset.makeLot().drivePlan
            let form=Exterior(BuildingForm(asset))
            var invalid=0, obstructed=0
            for mesh in [form.envelope,form.features,form.trim] {
                #expect(!mesh.isEmpty && mesh.count.isMultiple(of:3))
                for i in stride(from:0,to:mesh.count,by:3) {
                    let p=mesh[i].xyz3,q=mesh[i+1].xyz3,r=mesh[i+2].xyz3
                    let area=length_squared(cross(q-p,r-p))
                    if !area.isFinite || area==0 {invalid+=1}
                }
                for v in mesh {
                    if simd_reduce_max(abs(v.xyz3.plane)-form.half)>0.16 {invalid+=1}
                    if v.z>=drive.portal && abs(v.x-drive.aisle)<drive.width/2 &&
                        v.y>0.3 && v.y<drive.serviceHeight {obstructed+=1}
                }
            }
            #expect(invalid==0,"\(asset.id) invalid geometry")
            #expect(obstructed==0,"\(asset.id) blocked service drive")
            #expect(form.vertices.contains{$0.w==Float(Finish.skylight)})
            #expect(!form.lamps.isEmpty && !form.trees.isEmpty)
        }
    }
}
