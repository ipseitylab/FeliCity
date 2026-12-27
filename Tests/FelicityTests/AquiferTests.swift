import Foundation
import Testing
@testable import Felicity

struct AquiferTests {
    @Test func basinStorageConservesEveryMillilitre()throws{
        let west=V2(-16383,-16383),east=V2(16383,16383)
        var field=Aquifers(total:Aquifers.capacity)
        let taken=field.take(.max,at:west)
        #expect(taken==Aquifers.limit)
        #expect(field.take(1,at:west)==0)
        #expect(field.volume[Aquifers.key(east)]==Aquifers.limit)
        field.equilibrate()
        #expect(field.volume[0]==2*(Aquifers.limit/8))
        #expect(field.volume[1]==Aquifers.limit-Aquifers.limit/8)
        #expect(field.volume[63]==Aquifers.limit)
        #expect(field.valid(total:Aquifers.capacity-taken))
        var total=Aquifers.capacity-taken
        for i in 1...1200 {
            let p=V2(Float(i*31%32768-16384),Float(i*73%32768-16384))
            total-=field.take(Int64(10_000_000+i),at:p)
            field.equilibrate()
            field.recharge(7_000_003);total+=7_000_003
            #expect(field.valid(total:total))
        }
        field.recharge(.max)
        #expect(field.valid(total:Aquifers.capacity))
    }
    @Test func optionalStorageMigratesAndRejectsBadCells()throws{
        var climate=Environment()
        #expect(climate.waterValid && climate.availableWater(at:.zero)==6250)
        climate.basins=Aquifers(total:400_000_000_000)
        let file=try JSONEncoder().encode(climate)
        let restored=try JSONDecoder().decode(Environment.self,from:file)
        #expect(restored==climate && restored.waterValid)
        climate.aquifer-=1
        #expect(!climate.waterValid)
        climate.basins=try JSONDecoder().decode(Aquifers.self,from:Data(#"{"volume":[9223372036854775807,-1]}"#.utf8))
        #expect(!climate.waterValid)
        climate.aquifer = .infinity
        #expect(!climate.waterValid)
    }
}
