import Foundation
import Testing
import FelicityContracts
@testable import Felicity

/// A point-in-time audit from the normal reader. Keep original lot and tenant
/// IDs so a lease turnover can never be classified as debt repayment.
enum CreditSnapshot {
    static func export(_ input:URL,to file:URL)throws {
        let city=try WorldFile.read(input)
        let town=city.town
        guard city.census.net==city.people.count,Endurance.employmentMatches(town),
              town.exchange.balance==town.exchange.stock(town.lots) else{throw Violation("City totals")}
        var lines="site,use,hour,tenant,active,protected,fixed_jobs,positions,workers,cash,limit,debt,excess,overdue,complete_days,profit7,short,opening,interest,carry\n"
        var seen=Set<Int>(),over=0,mismatch=0
        for lot in town.lots where lot.trading {
            guard seen.insert(lot.id).inserted,let firm=lot.enterprise,firm.valid else{
                throw Violation("Invalid enterprise at site \(lot.id)")
            }
            let ceiling=max(Int64(5000),Int64(lot.jobs)*11500)*4
            let debt=max(0,-lot.cash),excess=max(0,debt-ceiling)
            let review=firm.staffing,days=review?.earnings ?? []
            let net7=days.suffix(7).reduce(Int128(0)){$0+Int128($1)}
            let overdue=review?.overdueHours ?? 0
            if excess>0 {over+=1}
            if firm.solvent,(overdue>0) != (excess>0) {mismatch+=1}
            var cells=[String(lot.id),lot.kind.rawValue,String(town.hour),String(firm.tenants)]
            cells += [firm.solvent ? "1":"0",lot.customization?.protectedLease==true ? "1":"0"]
            cells += [lot.fixedJobs,lot.jobs,lot.workers].map(String.init)
            cells += [lot.cash,ceiling,debt,excess].map(String.init)
            cells += [String(overdue),String(days.count),days.count>=7 ? String(net7):"",review?.shortShift==true ? "1":"0"]
            cells += [String(firm.ledger.opening),String(firm.ledger.interest),String(firm.interestCarry ?? 0)]
            lines+=cells.joined(separator:",")+"\n"
        }
        try Data(lines.utf8).write(to:file,options:.withoutOverwriting)
        print("hour",town.hour,"people",city.people.count,"jobs",town.employed,"firms",seen.count,
              "over",over,"active clock differences",mismatch,"tax",town.tax,"overrides",town.fiscalPolicy?.corporate.count ?? 0)
    }
}


struct CreditSnapshotTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FEL_CREDIT_INPUT"] != nil))
    func loanBook() throws {
        let env=ProcessInfo.processInfo.environment
        let input=try #require(env["FEL_CREDIT_INPUT"])
        let output=try #require(env["FEL_CREDIT_OUTPUT"])
        try CreditSnapshot.export(URL(fileURLWithPath:input),to:URL(fileURLWithPath:output))
    }
}
