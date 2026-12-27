import Foundation
import simd

/// The statement is in cents for the last closed hour. Taxes and the retained
/// result accrue on inventory-adjusted earnings. Cash never includes stock.
struct CompanyStatement:Codable,Equatable,Sendable {
    var opening:Int64=0,closing:Int64=0
    var local:Int64=0,outside:Int64=0,retail:Int64=0
    var materials:Int64=0,imports:Int64=0,payroll:Int64=0
    var rent:Int64=0,utilities:Int64=0,shipping:Int64=0,interest:Int64=0
    var tax:Int64=0,investment:Int64=0,assets:Int64=0
    var deliverySales:Int64?
    var publicContracts:Int64?
    var antitrustFine:Int64?
    var repairs:Int64?
    var sales:Int64 {local+outside+retail+(deliverySales ?? 0)+(publicContracts ?? 0)+(repairs ?? 0)}
    var insurance:Int64?,processExpense:Int64?
    var expense:Int64 {
        let fixed=payroll+rent+utilities+interest+(insurance ?? 0)+(processExpense ?? 0)
        return materials+imports+shipping+fixed+(antitrustFine ?? 0)
    }
    var beforeTax:Int64 {sales-expense+assets}
    var profit:Int64 {beforeTax-tax}
    var residual:Int64 {closing-opening-sales+expense+tax-investment}
    var valid:Bool {
        (0...100_000_000_000_000_000).contains(repairs ?? 0) &&
        [opening,closing,local,outside,retail,materials,imports,payroll,rent,utilities,shipping,
         interest,tax,investment,assets,deliverySales ?? 0,publicContracts ?? 0,antitrustFine ?? 0,insurance ?? 0,processExpense ?? 0].allSatisfy{(-100_000_000_000_000_000...100_000_000_000_000_000).contains($0)}
    }
}
struct Enterprise:Codable,Equatable,Sendable {
    var ledger=CompanyStatement()
    var control:CompanyControl?
    var computeHours:Int?,subscriptionHours:Int?
    var hourlyProfit:Double=0
    var hiring:Float=1,skills:Float=0.48,throughput:Float=0.72
    // Requested/confirmed purchases, receipt of earlier shipments, outgoing
    // wholesale units and consumer sales belong to different clocks.
    var orders=0,fulfilled=0,manufactured=0,lostSales=0
    var received:Int?,dispatched:Int?,counter:Int?,missed:Int?
    var insolventSince:Int?
    var lastRoster:Float?
    // Legacy LOTS keeps its roster and tenant. An EMA or an old distress
    // count cannot establish consecutive full days of settled profit.
    var staffing:StaffingReview?
    var lossCarry:Int64?
    // Remainder of principal (cents) × annual rate (bp), divided by bp-hours.
    var interestCarry:Int?
    static let interestScale=10_000*365*24
    var perUnit:Float?
    var restructuringDays:Int {max(0,struggles)}
    var review=0,struggles=0,tenants=1
    var solvent:Bool {insolventSince==nil}
    var valid:Bool {
        (0..<Self.interestScale).contains(interestCarry ?? 0)
        && (0...1_000_000_000_000).contains(lossCarry ?? 0) && (0.5...3).contains(perUnit ?? 1)
        && [orders,fulfilled,manufactured,lostSales,received ?? 0,dispatched ?? 0,counter ?? 0,missed ?? 0].allSatisfy{(0...1_000_000_000).contains($0)}
        && staffing?.valid != false && control?.valid != false && (0...168).contains(computeHours ?? 0) && (0...23).contains(subscriptionHours ?? 0)
        && ledger.valid && ledger.residual==0 && hourlyProfit.isFinite && abs(hourlyProfit)<1e16
        && (0...1).contains(lastRoster ?? 0)
        && (0...1).contains(hiring) && (0...1).contains(skills) && (0...1).contains(throughput)
        && (0...51_000_000).contains(review) && (0...51_000_000).contains(insolventSince ?? 0)
        && (0...51_000_000).contains(struggles) && (0...51_000_000).contains(tenants)
    }
    mutating func begin(_ site:Lot,_ conditions:TradeConditions) {
        ledger=CompanyStatement(opening:site.cash)
        if control==nil && site.industry != .policyInstitute && (site.industry != nil || site.kind.primary.service) {
            control=CompanyControl(parent:CompanyControl.foundingParent(site))
        }
        if let due=control?.fine,due>0 {
            ledger.antitrustFine=min(due,max(0,site.cash))
            control?.fine=0
        }
        ledger.deliverySales=site.doorstepSales
        ledger.insurance=conditions.actual ? site.settlement?.insurance:nil
        orders=0;fulfilled=0;manufactured=0;lostSales=0
        received=0;dispatched=0;counter=0;missed=0
        let baseline=72+Int(hashF(site.id &* 127+tenants &* 533)*138)
        let vacancy=Int(Float(baseline)*(1-0.36*conditions.registration))
        if conditions.actual,let since=insolventSince,conditions.hour>=since+vacancy,site.reliability>0.6 &&
           (site.quality>0.25 || conditions.hour>=since+336) {
            let startup=Int64(max(400_000,site.jobs*17_200))
            ledger.investment=max(0,startup-site.cash);tenants+=1
            insolventSince=nil;staffing=nil;struggles=0;review=conditions.hour
            hourlyProfit=0;throughput=0.5
            hiring=min(0.35,lastRoster ?? 0.35);lastRoster=nil
            lossCarry=nil;perUnit=nil;interestCarry=nil
        }
        guard solvent else{return}
        ledger.outside=site.visitorSales ?? 0
        if conditions.actual,let settlement=site.settlement {
            ledger.payroll=settlement.payroll
            if settlement.payroll>0 {
                let earners=Float(settlement.earners ?? max(1,Int(settlement.payroll/11500)))
                skills=mixF(skills,clamp(Float(settlement.skills)/max(1,earners*4),0,1),0.082)
            }
        } else {ledger.payroll=Int64(site.workers)*11300/24}
        if site.cash<0 {
            let numerator = -Int128(site.cash)*Int128(conditions.loanRate)+Int128(interestCarry ?? 0)
            ledger.interest=Int64(numerator/Int128(Self.interestScale))
            interestCarry=Int(numerator%Int128(Self.interestScale))
        }
        let occupied=max(0,site.workers)*(100-site.hoursCut)
        let value=Double(max(0.04,site.quality))
        // A lease has a fixed site component plus occupied workspace.
        // Suspending a shift does not free floor space.
        let workspaces=site.roster(hiring)+site.deliveryStaff
        let area=0.15*Double(site.jobs)+0.85*Double(workspaces)
        ledger.rent=Int64((value*38+12)*area+Double(3*site.level))
        ledger.utilities=Int64(occupied*(16+site.level*4)/100)
        if site.kind == .works {
            let process=site.process
            let load=process.utilities
            ledger.utilities=Int64(Float(ledger.utilities)*(0.67*load.x+0.33*load.y))
            ledger.processExpense=process.daily/24+Int64((conditions.hour+site.id)%24<Int(process.daily%24) ? 1:0)
        }
        if site.delivery?.heat ?? 1<0.55 {ledger.utilities+=Int64(occupied*9/100)}
    }
    @discardableResult
    mutating func settle(_ site:inout Lot,conditions c:TradeConditions,skill:Int,closingAssets:Int64)->Bool {
        let rate=c.fiscal.corporate[site.product] ?? c.tax
        ledger.assets=closingAssets
        // Book invoices at receipt. A prior hour's procurement, wages or
        // goods in transit can offset a positive receipt; do not repeatedly
        // tax gross turnover just because shifts and deliveries are lumpy.
        let operating=ledger.beforeTax
        let credit=lossCarry ?? 0
        let net=operating-credit
        if rate>=0 {
            let cap=Int64(max(1,site.jobs))*11500*90
            lossCarry=min(cap,max(0,-net))
        }
        let base=rate>=0 ? max(0,net):max(ledger.payroll/2,operating)
        ledger.tax=base*Int64(rate)/100
        ledger.closing=ledger.opening+ledger.sales-ledger.expense-ledger.tax+ledger.investment
        // Owners can withdraw retained earnings only above a funded reserve.
        // This is a capital outflow, not a municipal tax or a cost of goods.
        if c.actual,solvent,ledger.investment==0,c.hour%24==site.id%24 {
            let reserve=max(Int64(2_400_000),Int64(site.jobs)*11_500*18)
            let dividends=max(Int64(0),ledger.closing-reserve)/8
            ledger.investment-=dividends;ledger.closing-=dividends
        }
        control?.record(ledger,product:site.product)
        site.cash=ledger.closing
        let previous=site.level
        let revenue=Double(ledger.profit)
        hourlyProfit=hourlyProfit+(revenue-hourlyProfit)*(review==0 ? 0.18:0.027)
        site.profit=Int64((hourlyProfit*24).rounded())
        let sales=(counter ?? 0)+(dispatched ?? 0)
        let buyers=sales+(missed ?? 0)
        let score=orders+buyers>0 ? Float(fulfilled+sales)/Float(orders+buyers):manufactured>0 ? 0.88:throughput
        throughput=mixF(throughput,min(score,1),0.04)
        guard c.actual,solvent else{return false}
        if review==0 {review=max(1,c.hour)}
        let dailyCost=max(Int64(5000),Int64(site.jobs)*11500)
        var window=staffing ?? StaffingReview(lastHour:c.hour-1)
        let closed=window.record(site,hour:c.hour,profit:ledger.profit,hiring:hiring,
                                 overdrawn:site.cash < -dailyCost*4)
        if window.overdueHours>=720 && site.customization?.protectedLease != true {
            lastRoster=hiring;insolventSince=c.hour;hiring=0;staffing=window
            return false
        }
        if closed {
            struggles=window.lossDays
            window.adjust(&hiring,jobs:site.fixedJobs,dailyCost:dailyCost)
            let margin=Double(site.profit)/Double(dailyCost)
            if site.storefront || site.kind == .hotel || site.kind == .leisure {
                // Cap repricing and approach a viable gross margin over
                // several reviews. Price-sensitive residents can buy less.
                let previous=perUnit ?? (site.storefront ? 1.86:1.69)
                let next=clamp(previous+Float(0.08-margin)*0.13,1.35,2.35)
                perUnit=mixF(previous,next,0.54)
            }
            if site.customization?.levelLock != true && c.hour-review>24*12 {
                if window.monthInSurplus && margin>0.12 && site.cash>dailyCost*8 && site.level<5
                  && site.quality>0.59 && skills>Float(skill)*0.125 && site.reliability>0.85 {
                    site.level+=1;review=c.hour
                } else if struggles>14 && site.level>1 {
                    site.level-=1;review=c.hour
                }
            }
        }
        staffing=window
        return previous != site.level
    }
}
struct BusinessAudit:Codable,Equatable,Sendable {
    var opening:Int64=0,closing:Int64=0,revenue:Int64=0,cost:Int64=0,tax:Int64=0,equity:Int64=0
    var industryPayroll:Int64=0,publicPayroll:Int64=0
    var dividends:Int64?
    var repairBudget:Int64?,repairs:Int64?
    var localSales:Int64=0,domesticPurchases:Int64=0
    var districtSales:[Int:DistrictShopping]?
    var shoppers:Int64=0,retail:Int64=0,outsideShopping:Int64=0,tolls:Int64=0,duty:Int64=0
    var exports:Int64=0,imports:Int64=0,freight:Int64=0
    var deliverySales:Int64?
    var publicContracts:Int64?
    var antitrustFine:Int64?
    var deliveries=0,returned=0,rebooked=0,interrupted=0,lines=0,staff=0,insolvent=0,startups=0
    var altered=false
    var residual:Int64 {closing-opening-revenue+cost+tax-equity}
    var customerResidual:Int64 {shoppers-retail-outsideShopping}
    var domesticResidual:Int64 {localSales-domesticPurchases}
    mutating func add(_ statement:CompanyStatement) {
        opening+=statement.opening;closing+=statement.closing;revenue+=statement.sales
        cost+=statement.expense;tax+=statement.tax;equity+=statement.investment
        industryPayroll+=statement.payroll
        if statement.investment<0 {dividends=(dividends ?? 0)-statement.investment}
        localSales+=statement.local;domesticPurchases+=statement.materials
        exports+=statement.outside;imports+=statement.imports;freight+=statement.shipping
        if let n=statement.antitrustFine {antitrustFine=(antitrustFine ?? 0)+n}
        if let n=statement.repairs {repairs=(repairs ?? 0)+n}
        if let n=statement.publicContracts {publicContracts=(publicContracts ?? 0)+n}
        if let n=statement.deliverySales {deliverySales=(deliverySales ?? 0)+n}
    }
}
struct Quotation:Codable,Equatable,Sendable {
    var price:Int64
    var offered=0,wanted=0,produced=0,sold=0,inbound=0,outbound=0,shortage=0
    var pressure:Float=0
    mutating func close(_ p:Product) {
        let scale=Float(max(1,wanted+offered/3))
        let shortage=Float(wanted-offered/3)/scale
        pressure=mixF(pressure,clamp(shortage,-1,1),0.065)
        let target=Double(p.value)*(1+Double(pressure)*0.32)
        price=max(1,Int64((0.93*Double(price)+0.07*target).rounded()))
    }
}
struct DemandCurve:Codable,Equatable,Sendable {
    var byUse=[Use:Float]()
    var current:Float=0
    var housing:Float=0,retail:Float=0,employment:Float=0
    mutating func update(_ lots:[Lot],books:BusinessAudit,rates:TradeConditions){
        var capacity=0,residents=0,jobs=0,staff=0
        var spaces=[Use:Int](),taken=[Use:Int]()
        for l in lots {
            capacity+=l.housing;residents+=l.residents;jobs+=l.jobs;staff+=l.workers
            spaces[l.kind,default:0]+=max(l.housing,l.jobs);taken[l.kind,default:0]+=max(l.residents,l.workers)
        }
        let vacancies=Float(capacity-residents)/Float(max(1,capacity))
        let filled=Float(staff)/Float(max(1,jobs))
        let workforce=Float(jobs)/Float(max(80,residents))
        let eaten=Float(books.retail)/Float(max(1,books.shoppers))
        let growth=clamp(0.5+(workforce-0.53)*1.5+(0.08-vacancies)*1.8,0.04,1)
        let trade=clamp(0.25+(1-eaten)*0.84-0.22*max(0,0.58-filled),0.04,1)
        let industry=clamp(0.46+(filled-0.73)*1.3+(0.58-workforce)*1.4,0.03,1)
        let quick:Float=byUse.isEmpty ? 1:0.061
        housing=mixF(housing,growth,quick);retail=mixF(retail,trade,quick);employment=mixF(employment,industry,quick)
        for use in Use.allCases where use.category != 3 {
            let occupancy=Float(taken[use] ?? 0)/Float(max(1,spaces[use] ?? 0))
            let group=use.category==0 ? housing:use.category==1 ? retail:employment
            let tax=use.category==0 ? rates.meanTax:Float(rates.tax)
            let elasticity=exp(-0.026*(tax-9))
            let pressure=clamp((group+(occupancy-0.8)*0.24+(spaces[use]==nil ? 0.25:0))*elasticity,0,1)
            byUse[use]=mixF(byUse[use] ?? pressure,pressure,quick)
        }
        current=(housing+retail+employment)/3
    }
}
extension Lot {
    var trading:Bool {kind == .port || (kind.category != 3 && (jobs>0 || enterprise != nil))}
    var isBuffer:Bool {kind == .warehouse || kind == .port}
    var storefront:Bool {kind == .mixed || kind == .retail || kind == .organic || kind == .department}
    var makesOnSite:Bool {industry == .bakery || industry == .autoRepair}
    var provision:Bool {trading && (!storefront || makesOnSite) && !isBuffer}
    /// Production, salvage and spoilage outside TradeBook change assets,
    /// without posting a cash receipt or billing a customer.
    mutating func changeUnsettledStock(_ product:Product,by units:Int) {
        stock[product,default:0]+=units
        pendingStockValue=(pendingStockValue ?? 0)+Int64(units)*product.value
    }
    func carryingValue()->Int64 {
        stock.reduce(Int64.zero){$0+Int64($1.value)*$1.key.value}
    }
}
