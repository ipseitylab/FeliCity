import Foundation
import FelicityContracts

/// Stream a daily panel, bounded by land-use types, independent of the city
/// population. Money columns are cents. Flows are 24 hourly postings, stock
/// and balance sheet columns are the final observation.
struct IndustrySurvey {
    struct Sector {
        var firms=0,workers=0,positions=0,open=0,loss=0,online=0,wired=0
        var sales:Int64=0,cost:Int64=0,salary:Int64=0,tax:Int64=0,capital:Int64=0
        var cash:Int64=0,profit:Int64=0,retained:Int64=0,entry=0,exit=0,device=0,instances=0
        var stock=0,produced=0,orders=0,executed=0,missing=0
        var over=0,protectedOver=0,short=0,losingWeek=0,units=0
        var debt:Int64=0,excess:Int64=0,interest:Int64=0,rent:Int64=0,inputs:Int64=0,shipping:Int64=0
        var local:Int64=0,retail:Int64=0,outside:Int64=0,dividends:Int64=0,entryCapital:Int64=0,repairs:Int64=0
        mutating func add(_ l:Lot,_ f:Enterprise,hour:Int,close:Bool) {
            let b=f.ledger
            sales+=b.sales;cost+=b.expense;salary+=b.payroll;tax+=b.tax;profit+=b.profit
            capital+=b.investment;retained+=b.closing-b.opening
            if b.investment>0 {entry+=1;entryCapital+=b.investment}
            if b.investment<0 {dividends-=b.investment}
            repairs+=b.repairs ?? 0
            interest+=b.interest;rent+=b.rent;shipping+=b.shipping;inputs+=b.imports+b.materials
            local+=b.local;retail+=b.retail;outside+=b.outside;units+=f.counter ?? 0
            if f.insolventSince==hour {exit+=1}
            produced+=f.manufactured;orders+=f.orders;executed+=f.fulfilled;missing+=f.lostSales
            let service=l.delivery
            instances+=1
            online+=Int((service?.businessAccess ?? 0)*1000)
            wired+=Int((service?.fixedAccess ?? 0)*1000)
            device+=Int((service?.signal ?? 0)*1000)
            if close {
                firms+=1;workers+=l.workers;positions+=l.jobs;open+=f.solvent ? 1:0
                if l.profit<0 {loss+=1}
                cash+=l.cash;stock+=l.inventory
                let borrowed=max(0,-l.cash),limit=max(5_000,Int64(l.jobs)*11_500)*4
                debt+=borrowed
                if borrowed>limit {
                    over+=1;excess+=borrowed-limit
                    if l.customization?.protectedLease==true {protectedOver+=1}
                }
                if let w=f.staffing {
                    if w.shortShift {short+=1}
                    if w.earnings.count>=7,w.earnings.suffix(7).reduce(Int128(0),{$0+Int128($1)})<0 {losingWeek+=1}
                }
            }
        }
        func row(_ day:Int,_ type:Use)->String {
            let n=max(1,instances)
            var fields=[String(day),type.rawValue]
            fields += [firms,workers,positions,open,loss,entry,exit,wired/n,device/n,online/n].map(String.init)
            fields += [sales,cost,salary,tax,capital,profit,retained,cash].map(String.init)
            fields += [stock,produced,orders,executed,missing].map(String.init)
            fields += [over,protectedOver,short,losingWeek,units].map(String.init)
            fields += [debt,excess,interest,rent,inputs,shipping,local,retail,outside,dividends,entryCapital,repairs].map(String.init)
            return fields.joined(separator:",")+"\n"
        }
    }
    static let heading="day,use,firms,workers,positions,solvent,negative,entry,exit,wired_pm,mobile_pm,access_pm,sales,cost,payroll,tax,capital,profit,net,cash,inventory,production,bids,filled,lost,over,protected_over,short,loss7,units,debt,excess,interest,rent,inputs,shipping,local,retail,outside,dividends,entry_capital,repairs\n"
    private var bins=[Use:Sector]()
    private let file:FileHandle?
    init(_ url:URL?) throws {
        if let url {
            try Data(Self.heading.utf8).write(to:url)
            file=try FileHandle(forWritingTo:url)
            try file?.seekToEnd()
        }else{file=nil}
    }
    mutating func post(_ t:Town,hour:Int,inspect:Bool=false)throws {
        guard inspect || file != nil else{return}
        let close=inspect || hour%24==0
        for l in t.lots {
            guard let f=l.enterprise else{continue}
            bins[l.kind,default:Sector()].add(l,f,hour:t.hour,close:close)
        }
        if close {
            var lines=""
            for k in Use.allCases {
                guard let a=bins[k] else{continue}
                guard a.retained==a.sales-a.cost-a.tax+a.capital else{throw Violation("industry ledger \(k) at \(hour)")}
                lines+=a.row(hour/24,k)
            }
            if inspect {print(Self.heading+lines,terminator:"")}
            try file?.write(contentsOf:Data(lines.utf8));bins.removeAll(keepingCapacity:true)
        }
    }
    static func inspect(_ url:URL)throws {
        let c=try WorldFile.read(url)
        var audit=try Self(nil)
        try audit.post(c.town,hour:c.town.hour,inspect:true)
    }
}
