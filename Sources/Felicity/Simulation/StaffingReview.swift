import Foundation

/// Only settled hours are evidence for a staffing decision. Each site closes
/// at its own hour of day so large cities need not change shifts all at once.
struct StaffingReview:Codable,Equatable,Sendable {
    private(set) var lastHour:Int
    private(set) var hours=0,filled=0,offered=0
    private(set) var result:Int64=0
    private(set) var earnings=[Int64]()
    private(set) var growthDays=0,overdueHours=0
    private(set) var shortShift=false

    var valid:Bool {
        (0..<50_000_000).contains(lastHour) && (0..<24).contains(hours)
        && (0...hours*10_000).contains(offered) && (0...offered).contains(filled)
        && (hours>0 || result==0) && earnings.count<=30
        && (0...7).contains(growthDays) && growthDays<=earnings.count
        && earnings.suffix(growthDays).allSatisfy{$0>0}
        && (0...720).contains(overdueHours)
    }
    var lossDays:Int {earnings.reversed().prefix(while:{$0<0}).count}
    // During a credit breach, assess two complete loss-making weeks as
    // well as the ordinary streak. Intermittent invoice days cannot mask
    // a continuing inability to service the line.
    var workout:Bool {
        guard overdueHours>=14*24,earnings.count>=14 else{return false}
        let first=earnings.suffix(14).prefix(7).reduce(Int128(0)){$0+Int128($1)}
        let last=earnings.suffix(7).reduce(Int128(0)){$0+Int128($1)}
        return first<0 && last<0
    }
    var monthInSurplus:Bool {
        earnings.count==30 && earnings.reduce(Int128(0)){$0+Int128($1)}>0
    }

    /// A partial first day (old save or new tenant) cannot certify a streak.
    /// Ignore duplicate samples. A time gap breaks continuity, not the roster.
    mutating func record(_ site:Lot,hour:Int,profit:Int64,hiring:Float,overdrawn:Bool)->Bool {
        guard hour>lastHour else{return false}
        if hour != lastHour+1 {self=Self(lastHour:hour-1,shortShift:shortShift)}
        lastHour=hour
        overdueHours=overdrawn ? min(720,overdueHours+1):0
        let (sum,overflow)=result.addingReportingOverflow(profit)
        if overflow {
            // An extreme imported balance must never wrap into a profit.
            self=Self(lastHour:hour,overdueHours:overdueHours,shortShift:shortShift)
            return false
        }
        result=sum;hours+=1
        let seats=site.roster(hiring)
        offered+=seats
        filled+=min(seats,max(0,site.workers-site.deliveryStaff))
        guard hour%24==site.id%24 || hours>=24 else{return false}
        defer {hours=0;filled=0;offered=0;result=0}
        guard hours==24,hour%24==site.id%24 else{return false}
        if earnings.count==30 {earnings.removeFirst()}
        earnings.append(sum)
        growthDays=sum>0 && offered>0 && filled*5>=offered*4 ? min(7,growthDays+1):0
        return true
    }

    mutating func adjust(_ hiring:inout Float,jobs:Int,dailyCost:Int64) {
        guard let profit=earnings.last else{return}
        if lossDays>=14 || workout {
            // Let a complete shorter working day settle before cutting posts.
            if !shortShift {shortShift=true;return}
            // Loss was incurred at today's roster, not at full capacity.
            // A single delayed invoice cannot warrant cutting more than the
            // recent mean deficit. Preserve at least one operating post.
            let recent=earnings.suffix(7)
            let mean=recent.reduce(Int128(0)){$0+Int128($1)}/Int128(recent.count)
            let deficit=Double(-(workout ? mean:max(Int128(profit),mean)))
            let fraction=Float(deficit/(0.8*Double(max(1,dailyCost))))
            let floor=1/Float(max(1,jobs))
            let cut=min(hiring*0.18,fraction*0.35)
            if cut*Float(jobs)>=0.5,hiring>floor {hiring=max(floor,hiring-cut)}
        } else if growthDays==7 && overdueHours==0 {
            if shortShift {
                // Restore hours only if the last week can fund the extra
                // fifth of full-time payroll at the current roster.
                let margin=earnings.suffix(7).reduce(Int128(0)){$0+Int128($1)}
                guard Double(margin)>=Double(dailyCost)*Double(hiring)*0.2*7 else{return}
                shortShift=false;growthDays=0
            } else if hiring<1 {
                let gain=Float(Double(profit)/Double(max(1,dailyCost)))
                let next=min(mixF(hiring,1,0.18),hiring+gain*0.5)
                // The last fractional post must not remain vacant forever.
                hiring=(1-next)*Float(jobs)<1 ? 1:next
            }
        }
    }
}

extension Lot {
    /// The permanent roster excludes on-demand couriers. Keep one post
    /// available for a small solvent business to earn its way back.
    func roster(_ hiring:Float)->Int {
        let n=fixedJobs
        guard n>0,hiring>0 else{return 0}
        return max(1,Int(Float(n)*hiring))
    }
    var hoursCut:Int {enterprise?.staffing?.shortShift==true ? 20:0}
    var staffedCapacity:Float {Float(workers*(100-hoursCut))/100}
}
