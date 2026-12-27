import Foundation
import CivicCore
import FelicityContracts
import simd

/// Fractional cents from hourly posting. Assistance pays for the founding
/// regime, so its fractions must never be billed to the city's own account.
struct PostingRemainder:Sendable,Codable,Equatable {
    static let basis:Int64=365*10_000
    var revenue:Int64=0
    var expenses:Int64=0
    var valid:Bool {(0..<24).contains(revenue) && (0..<24*Self.basis).contains(expenses)}

    // Daily expenses already contain the whole-cent part of daily interest.
    // Carry only its remainder. Dividing the daily rate first keeps even
    // the largest supported commitment within Int64.
    mutating func post(income:Int64,cost:Int64,interest:Int64)->(Int64,Int64) {
        let credit=income+revenue
        let debit=(cost%24)*Self.basis+interest%Self.basis+expenses
        revenue=credit%24
        expenses=debit%(24*Self.basis)
        return (credit/24,cost/24+debit/(24*Self.basis))
    }
}

struct TreasuryAudit:Sendable,Codable,Equatable {
    var opening:Int64=0,revenue:Int64=0,expenses:Int64=0,grant:Int64=0,transfer:Int64=0,closing:Int64=0
    var maintenanceSavings:Int64?
    var operating:PostingRemainder?,assisted:PostingRemainder?
    var net:Int64{revenue-expenses}
    var residual:Int64{closing-opening-net-transfer-grant}
}
struct CivicJournal:Sendable {
    var upkeep:Int64=0,corporate:Int64=0,tickets:Int64=0,extra:Int64=0
    var payroll:Int64=0,householdTax:Int64=0,assistance:Int64=0,collections:Int64=0
    var competitionFines:Int64=0,maintenanceSavings:Int64=0
    var landings=[Int:AirLease]()
    var newStructures=false
    var completed=CityGrowth()
}

/// Offers and both fractional credits belong to a single commuting area.
private struct HiringPlan {
    var residents=0,workforce=0
    var jobs=0,fieldJobs=0
    var regular=0,field=0
    var ordinaryCredit=0,driverCredit=0

    mutating func include(_ lot:Lot,residents:Int,workforce:Int) {
        self.residents+=residents
        self.workforce+=workforce
        jobs+=lot.availableJobs
        fieldJobs+=lot.vacanciesOnShift
    }
    mutating func prepare(supply:Int)->Int {
        let employed=min(supply,jobs)
        // Give backlog hires priority while retaining a viable base shift.
        let weight=max(1,jobs+fieldJobs)
        field=min(fieldJobs,(employed*2*fieldJobs+weight-1)/weight)
        regular=employed-field
        return employed
    }
    mutating func offer(_ lot:inout Lot) {
        let extra=lot.vacanciesOnShift
        let regularJobs=max(1,jobs-fieldJobs)
        ordinaryCredit+=(lot.availableJobs-extra)*regular
        let base=ordinaryCredit/regularJobs
        ordinaryCredit%=regularJobs
        lot.workers=base
        if extra>0 {
            driverCredit+=extra*field
            lot.localTeam?.regularOffer=base
            lot.workers+=driverCredit/fieldJobs
            driverCredit%=fieldJobs
        } else if lot.localTeam?.regularOffer != nil {
            lot.localTeam?.regularOffer=nil
        }
    }
}

extension Town {
    func jobComponents(_ streets:StreetGraph)->Set<Int> {
        var workplaces=Set<Int>()
        for l in lots where l.born+3<=hour && l.availableJobs>0 {
            if let component=streets.component[l.road],component>0 {workplaces.insert(component)}
        }
        return workplaces
    }

    mutating func occupancy(_ book:inout CivicJournal,streets:StreetGraph?=nil,people:Population?=nil)throws {
        var municipalUpkeep:Int64=0,discount:Float=0,hallOperating=false
        var arrivals=ArrivalDesk(self)
        var residentCount=0,avg:Float=0
        var hiring=[Int:HiringPlan]()
        var indexed=people != nil && workingAge != nil
        let fiscal=fiscalPolicy ?? FiscalPolicy()
        let policy=cityPolicy.talent
        let environmental=EnvironmentalPolicy(self)
        // Earlier departments post this hour's orders at a daily rate.
        // Reserve the net outlay before offering grants. Only close() pays it.
        let committed=max(0,book.extra-book.collections)/24
        var intake=TalentReport(),cash:Int64=unlimited ? 900_000_000_000:max(0,balance-committed)
        var room=max(0,Population.limit-population)
        // The employment matcher in Residents.cpp hires within a connected
        // street component. Utility tunnels do not connect labour markets.
        let workplaces=streets.map(jobComponents) ?? []
        func component(_ road:Int)->Int {streets.map{$0.component[road] ?? 0} ?? 1}
        for i in lots.indices {
            let l=lots[i]
            let area=component(l.road)
            let factor=l.kind.category==3 ? (fiscal.service[l.kind] ?? budget):100
            let upkeep=(l.operatingCost+(l.campus?.cost ?? 0))*Int64(factor)*Int64(l.kind.category==3 ? districts[l.district].service:100)/10000
            book.upkeep+=upkeep
            if l.kind.category==3 {municipalUpkeep+=upkeep}
            if l.kind == .cityHall {hallOperating=l.governmentOutput(hour,budget:factor)>0}
            if l.kind == .financeBureau {discount=l.governmentOutput(hour,budget:factor)}
            if l.born+3<=hour {
                book.upkeep+=environmental.dailyCost(l)
                if l.active {book.completed.include(l)}
            }
            if l.born+3==hour {book.newStructures=true}
            // Preserve any pre-existing leases in an older residence hall.
            // Free beds are assigned by the registrar, never offered to
            // ordinary households or an arriving flight at the same time.
            let before=residentCount
            if l.wing?.unit == .residenceHall {
                lots[i].tenancy = l.sharing == 0 ? nil : CoTenancy(slots:l.sharing,sponsored:0,incentive:0)
                residentCount += l.residents
                avg += l.quality * Float(l.residents)
            } else if l.housing>0 {
                let jobsNearby=streets==nil || workplaces.contains(area)
                housingDecision(i,policy:policy,room:&room,cash:&cash,result:&intake,canCommute:jobsNearby)
                if arrivals.waiting>0,lots[i].residents>=l.residents,
                   let rental=arrivals.rent(&lots[i],room:&room,streets:streets) {
                    book.landings[l.id]=rental
                }
                residentCount+=lots[i].residents
                avg+=l.quality*Float(lots[i].residents)
            }
            var workers=0
            if indexed,let people,l.residents>0 {
                workers=Int(fel_roll_workforce(people.pointerView,Int32(l.id)))
                if workers<0 {indexed=false}
            }
            hiring[area,default:HiringPlan()].include(l,residents:residentCount-before,workforce:workers)
        }
        // Joint procurement applies only to the operating costs of public sites.
        if hallOperating && discount>0 {
            book.maintenanceSavings=Int64(Double(municipalUpkeep)*Double(discount)/100)
            book.upkeep-=book.maintenanceSavings
        }
        book.upkeep+=metroWatch().equipment
        arrivals.close(&self)
        if policy != .standardGrowth || attraction != nil {
            intake.total=(attraction?.total ?? 0)+intake.expense
            attraction=intake;book.extra+=intake.expense*24
        }
        guard residentCount<=Population.limit else{throw Violation("capacity")}
        // A standalone planning pass has no register yet. Once attached, use
        // real working-age residents and remove owner-operators on the road.
        // The resident simulation still has to accept each individual offer.
        let supply=workingAge.map{max(0,min(residentCount,$0)-(ownerDrivers ?? 0))} ?? residentCount*58/100
        employed=0
        var credit=0
        for area in hiring.keys.sorted() where area>0 {
            let plan=hiring[area]!
            let local:Int
            if hiring.count==1 {
                local=supply
            } else if indexed {
                local=min(plan.residents,plan.workforce)
            } else {
                // A town without an address index only has a citywide count.
                // Apportion it by residents in stable order across reloads.
                credit+=plan.residents*supply
                local=credit/max(1,residentCount)
                credit%=max(1,residentCount)
            }
            employed+=hiring[area]!.prepare(supply:local)
        }
        happiness=avg/max(1,Float(residentCount))
        population=residentCount
        let wages=Int64(employed)*13000
        for i in lots.indices {
            let l=lots[i]
            if l.housing>0 {
                book.householdTax+=wages*Int64(l.residents)*Int64(districts[l.district].tax)/Int64(max(1,population))/100
            }
            hiring[component(l.road)]!.offer(&lots[i])
        }
    }
    mutating func businesses(_ book:inout CivicJournal,graph:StreetGraph,individuals:Bool=false,surface:SurfaceAtlas=SurfaceAtlas(),source:UInt32?=nil) {
        var terms=TradeConditions(graph,self,households:individuals)
        terms.deposits=surface
        if let source {terms.geology=ResourceSurvey(seed:source,painted:surface)}
        let links=exchange.clear(&lots,graph:graph,conditions:terms)
        if gateways != nil {gateways=links}
        guard let report=exchange.posted else{return}
        book.upkeep+=(report.publicContracts ?? 0)*24
        book.payroll=report.publicPayroll*24
        book.competitionFines=report.antitrustFine ?? 0
        book.collections+=(report.tolls+report.duty)*24
        book.corporate=report.tax*24
        if report.altered {book.newStructures=true}
    }
    mutating func close(_ book:CivicJournal,households:Accounts?=nil,land:Land,travel:Int64=0)throws{
        var bank=try treasury
        let limit=Int64.max/8,daily=Int64.max/256
        guard (0...1_000_000_000_000).contains(debt),
              (0...Population.limit).contains(population),(0...Population.limit).contains(employed),
              [revenue,expenses,ema,book.maintenanceSavings].allSatisfy({(0...daily).contains($0)}),
              closing?.operating?.valid != false,closing?.assisted?.valid != false
        else{throw Violation("treasuryAudit")}
        func checked(_ value:Int128,range:ClosedRange<Int64>)throws->Int64 {
            guard let v=Int64(exactly:value),range.contains(v) else{throw Violation("treasuryAudit")}
            return v
        }
        // Stage all arithmetic and journal changes before publishing anything.
        // A failed posting can then be retried without charging or losing fees.
        var nextEnforcement=enforcement
        let taxes=households.map{Int128($0.tax)*24} ?? Int128(book.householdTax)
        let relief=households.map{Int128($0.benefits)*24/10} ?? 0
        let wages=Int128(employed)*13_000
        let nextHousehold=households.map{Int128($0.closing)-Int128(travel)} ??
            (Int128(household)+(wages-taxes-Int128(population)*5_800)/24)
        let cash=try checked(nextHousehold,range: -limit...limit)
        let fines=Int128(nextEnforcement?.close() ?? 0)+Int128(book.competitionFines)
        let services=(Int128(book.tickets)+Int128(reports?.fees ?? 0))*24+Int128(book.collections)
        let streams=try RevenueBreakdown(
            households:checked(taxes,range: -limit...limit),
            enterprises:checked(Int128(book.corporate),range: -limit...limit),
            roads:checked(Int128(roadIncome)*24,range: -limit...limit),
            fines:checked(fines*24,range: -limit...limit),
            services:checked(services,range: -limit...limit))
        let income=streams.total
        var cost=Int128(metro?.upkeep ?? 0)
        for line in lines where line.operating(hour) {
            let hourly=line.dispatches.map{Int128($0.expense)} ?? Int128(line.vehicles)*Int128(line.operatingUnits)*47
            cost+=hourly*24
        }
        let interest=debt*Int64(creditTerms)
        cost+=Int128(interest/PostingRemainder.basis)+Int128(networkUpkeep)
        cost+=(Int128(market.rideCost)+Int128(healthFund?.publicCost(hour) ?? 0)+Int128(reports?.paid ?? 0))*24
        cost+=Int128(book.upkeep)+Int128(book.payroll)+Int128(book.extra)+relief
        cost+=Int128(watch?.local(nil).daily ?? 0)+Int128(cycleReport?.total.daily ?? 0)+Int128(max(0,-income))
        let nextExpenses=try checked(cost,range:0...daily)
        let nextRevenue=try checked(Int128(max(0,income)),range:0...daily)
        let nextEMA=ema==0 ? nextExpenses:(ema*167+nextExpenses)/168
        var audit=TreasuryAudit(opening:bank.cash,maintenanceSavings:book.maintenanceSavings,
                                operating:closing?.operating,assisted:closing?.assisted)
        let account=bank.regime == .accountable
        var carry=(account ? audit.operating:audit.assisted) ?? PostingRemainder()
        (audit.revenue,audit.expenses)=carry.post(income:nextRevenue,cost:nextExpenses,interest:interest)
        if account {audit.operating=carry} else {audit.assisted=carry}
        let bill=try bank.close(population:population,revenue:audit.revenue,expenses:audit.expenses,
                                dailyEMA:nextEMA,dailyCommitments:nextExpenses)
        audit.grant=bill.grant
        audit.transfer=bill.foundingTransfer
        audit.closing=bill.closingCash
        guard (-limit...limit).contains(audit.opening),(-limit...limit).contains(audit.closing),
              audit.residual==0 else{throw Violation("treasuryAudit")}
        household=cash;enforcement=nextEnforcement;roadIncome=0;accounts=streams
        revenue=nextRevenue;expenses=nextExpenses;ema=nextEMA
        closing=audit;funds=bank.encode()
        settleGrowth(book.completed)
        if bill.grant>0 {granted=bill.grant}
        if hour%24==0 {
            history.append(LedgerPoint(people:population,revenue:revenue,expenses:expenses))
            if history.count>720 {history.removeFirst()}
        }
    }
    /// Municipal settlement without an attached resident archive. Used for scenario
    /// construction, the first employment plan and the standalone planning tests.
    mutating func step(_ graph:StreetGraph,land:Land)throws {
        hour+=1
        environment.advance(hour:hour,lots:lots,population:population,demand:demand)
        try environment.transport(lots,land:land,graph:graph,hour:hour,traffic:fieldTraffic ?? [:],fire:market.alert,policy:EnvironmentalPolicy(self))
        try assess(graph,land:land)
        var book=CivicJournal()
        advanceSpecialties(graph,&book)
        try occupancy(&book)
        recordOutlook(graph,advance:true)
        serviceBikes()
        surveyStreets(graph,beginHour:true)
        book.tickets=venueTickets()
        portOperations(land:land,book:&book)
        businesses(&book,graph:graph,surface:land.region.surface)
        try close(book,land:land)
    }
}
