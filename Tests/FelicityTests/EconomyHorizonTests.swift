import Foundation
import Testing
import FelicityContracts
@testable import Felicity

/// A controlled experiment. Freeze land development, street layout, utility
/// supply and weather. Advance real residents, leases, employment, procurement,
/// production, trade, dividends and credit. Never publish this as a play save.
enum EconomicHorizon {
    /// Preserve quantities apart from turnover. In a shortage, higher sales
    /// can reflect a higher price or a different mix rather than more goods.
    private struct Basket {
        var units:Int64=0,sales:Int64=0,constantValue:Int64=0
        var delivery:Int64=0,wanted:Int64=0
        var open=0,selling=0,closingEmpty=0

        mutating func record(_ l:Lot,_ f:Enterprise) {
            let sold=Int64(f.counter ?? 0)
            units+=sold
            sales+=f.ledger.retail
            constantValue+=sold*l.product.value
            delivery+=Int64(f.fulfilled)
            wanted+=Int64(f.orders)
            if l.active,l.workers>0,f.solvent {
                open+=1
                if sold>0 {selling+=1}
                if (l.stock[l.product] ?? 0)==0 {closingEmpty+=1}
            }
        }

        static let heading="day,product,units,sales,constant_value,delivery,wanted,open,selling,closing_empty\n"
        func row(_ day:Int,_ product:Product)->String {
            var cells=[String(day),product.rawValue]
            cells += [units,sales,constantValue,delivery,wanted].map(String.init)
            cells += [open,selling,closingEmpty].map(String.init)
            return cells.joined(separator:",")+"\n"
        }
    }

    private struct Origin {
        let use:Use
        let jobs,tenant:Int
        let limit:Int64
        let breached:Bool
        init(_ l:Lot) {
            use=l.kind;jobs=l.fixedJobs;tenant=l.enterprise?.tenants ?? 1
            limit=max(5000,Int64(l.jobs)*11500)*4
            breached=l.cash < -limit
        }
    }
    static func run(input:URL,output:URL,days:Int)throws {
        guard (1...3650).contains(days),!FileManager.default.fileExists(atPath:output.path) else {
            throw Violation("Expected 1–3650 days and a new output directory")
        }
        var city=try WorldFile.read(input)
        let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
        let original=Dictionary(uniqueKeysWithValues:city.town.lots.filter(\.trading).map{($0.id,Origin($0))})
        let breached=original.values.filter(\.breached).count
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:false)
        var panel=try IndustrySurvey(output.appendingPathComponent("industries.csv"))
        let path=output.appendingPathComponent("households.csv")
        let columns="day,hour,people,workers,working_age,savings,shopping,retail,leases,repair_budget,repairs,declared,paid,fund,breached_at_start,within_old_limit,still_over_old_limit,vacant,replaced,peak_insolvent\n"
        try Data(columns.utf8).write(to:path,options:.withoutOverwriting)
        let file=try FileHandle(forWritingTo:path)
        defer {try? file.close()}
        try file.seekToEnd()
        let goods=output.appendingPathComponent("retail.csv")
        try Data(Basket.heading.utf8).write(to:goods,options:.withoutOverwriting)
        let sales=try FileHandle(forWritingTo:goods)
        defer {try? sales.close()}
        try sales.seekToEnd()
        var baskets=[Product:Basket]()
        var spend:Int64=0,retail:Int64=0,rent:Int64=0,maintenance:Int64=0,repairs:Int64=0
        var declared:Int64=0,paid:Int64=0,peak=0
        for step in 1...(days*24) {
            var book=CivicJournal()
            let opening=city.town.exchange.dividendFund ?? 0
            city.town.hour+=1
            try city.town.occupancy(&book,streets:graph,people:city.people)
            guard city.reconcilePeople(graph,advance:true,insideTick:true,book:&book),
                  let accounts=city.census.settlement,accounts.residual==0 else {
                throw Violation("Residents at step \(step)")
            }
            city.town.businesses(&book,graph:graph,individuals:true,surface:city.land.region.surface,
                                 source:city.land.region.sheet.manifest.seed)
            let pool=city.town.exchange.dividendFund ?? 0
            guard let audit=city.town.exchange.posted,audit.validArchive,
                  audit.shoppers==accounts.shopping,
                  (audit.repairBudget ?? 0)<=accounts.leases/4,
                  audit.industryPayroll+audit.publicPayroll==accounts.income,
                  opening+(audit.dividends ?? 0)-(accounts.dividends ?? 0)==pool,
                  city.town.exchange.balance==city.town.exchange.stock(city.town.lots),
                  Endurance.employmentMatches(city.town) else{throw Violation("Accounts at step \(step)")}
            try panel.post(city.town,hour:step)
            for l in city.town.lots where l.storefront {
                guard let firm=l.enterprise else {throw Violation("Missing firm at site \(l.id)")}
                baskets[l.product,default:Basket()].record(l,firm)
            }
            spend+=accounts.shopping;retail+=audit.retail;rent+=accounts.leases
            maintenance+=audit.repairBudget ?? 0;repairs+=audit.repairs ?? 0
            declared+=audit.dividends ?? 0;paid+=accounts.dividends ?? 0
            peak=max(peak,audit.insolvent)
            if step%24 != 0 {continue}
            var rows=""
            for p in baskets.keys.sorted(by:{$0.rawValue<$1.rawValue}) {
                if let totals=baskets[p] {rows+=totals.row(step/24,p)}
            }
            try sales.write(contentsOf:Data(rows.utf8))
            baskets.removeAll(keepingCapacity:true)
            var current=0,over=0,vacant=0,replaced=0,sites=0
            for l in city.town.lots where l.trading {
                guard let before=original[l.id],before.use==l.kind,before.jobs==l.fixedJobs,
                      let f=l.enterprise,f.valid else {throw Violation("Site \(l.id) at \(step)")}
                sites+=1
                guard before.breached else{continue}
                if f.tenants != before.tenant {replaced+=1}
                else if !f.solvent {vacant+=1}
                else if l.cash < -before.limit {over+=1}
                else {current+=1}
            }
            guard current+over+vacant+replaced==breached,sites==original.count else{
                throw Violation("Cohort at \(step)")
            }
            let t=city.town
            var fields=[step/24,t.hour,t.population,t.employed,t.workingAge ?? 0].map(String.init)
            fields += [accounts.closing,spend,retail,rent,maintenance,repairs,declared,paid,pool].map(String.init)
            fields += [breached,current,over,vacant,replaced,peak].map(String.init)
            try file.write(contentsOf:Data((fields.joined(separator:",")+"\n").utf8))
            spend=0;retail=0;rent=0;maintenance=0;repairs=0;declared=0;paid=0;peak=0
        }
        try file.synchronize()
        try sales.synchronize()
        print("Matched \(days*24) household, payroll, sales, dividends and stock settlements across \(original.count) businesses")
    }
}

struct EconomyHorizonTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FEL_ECONOMY_INPUT"] != nil))
    func fixedNetworkSolvency() throws {
        let env=ProcessInfo.processInfo.environment
        let input=try #require(env["FEL_ECONOMY_INPUT"])
        let output=try #require(env["FEL_ECONOMY_OUTPUT"])
        let days=try #require(Int(env["FEL_ECONOMY_DAYS"] ?? "150"))
        try EconomicHorizon.run(input:URL(fileURLWithPath:input),
                                output:URL(fileURLWithPath:output),days:days)
    }
}
