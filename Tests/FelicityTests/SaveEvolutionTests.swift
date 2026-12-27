import Testing
import Foundation
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct SaveEvolutionTests {
    @Test func compactCityAndRollingRecovery() throws {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let template=ProcessInfo.processInfo.environment["FEL_VERIFIED_SAMPLE"]
        var c=try template.map{try WorldFile.read(URL(fileURLWithPath:$0))} ?? PlayableCity.academy.read()
        let file=temp.appendingPathComponent("World.fel")
        let base=c.tick
        for (offset,mode) in [Archive.CompressionMode.rapid,.compact,.dense].enumerated() {
            c.tick=base+UInt64(offset)
            let start=ContinuousClock.now
            try WorldFile.write(c,to:file,mode:mode)
            let written=ContinuousClock.now
            let check=try WorldFile.read(file)
            let decoded=ContinuousClock.now
            #expect(check.tick==c.tick && check.people==c.people && check.census.net==c.census.net)
            #expect(check.town.lots==c.town.lots && check.town.funds==c.town.funds)
            #expect(check.town.orders==c.town.orders && check.town.exchange.incoming==c.town.exchange.incoming)
            #expect(check.traffic.running.map(\.position)==c.traffic.running.map(\.position))
            #expect(check.traffic.running.map(\.route)==c.traffic.running.map(\.route))
            #expect(check.traffic.running.map(\.alignment)==c.traffic.running.map(\.alignment))
            #expect(check.traffic.departures?.map(\.route)==c.traffic.departures?.map(\.route))
            #expect(check.traffic.parked==c.traffic.parked)
            #expect(check.traffic.parkingLedger==c.traffic.parkingLedger)
            #expect(check.land.water==c.land.water && check.plan==c.plan)
            #expect(check.calendar==c.calendar && check.census==c.census && check.rig==c.rig)
            #expect(check.town.closing==c.town.closing && check.town.accounts==c.town.accounts)
            let disk=try Data(contentsOf:file,options:.mappedIfSafe)
            let codecs:Set<UInt8>=mode == .dense ? [2,3,4,5,6]:[mode == .compact ? 2:1]
            #expect(disk[10]==UInt8(mode.rawValue))
            var offset=32,pages=0
            while offset<disk.count-32 {
                let stored=disk.withUnsafeBytes{Int($0.loadUnaligned(fromByteOffset:offset+16,as:UInt32.self))}
                if disk[offset+7] != 0 {
                    #expect(codecs.contains(disk[offset+7]))
                    pages+=1
                }
                offset+=24+stored
            }
            #expect(pages>0 && offset==disk.count-32)
            print("City round trip \(mode) • \(disk.count) bytes • \(pages) packed • \(check.people.count) individual records")
            print("Snapshot \(mode) • write and verify \(start.duration(to: written)) • read \(written.duration(to: decoded))")
        }
        for prior in Archive.generations(file).prefix(2){try Data([1,2]).write(to:prior,options:.atomic)}
        let (recovered,usedBackup)=try WorldFile.recover(file)
        #expect(usedBackup && recovered.tick==base && recovered.people==c.people)
    }
}
