// A reproducible policy comparison. Compile against the same testable
// simulator as the export. No simulator logic lives in the web page.
import Foundation
import FelicityContracts
@testable import Felicity

let variants = ["均关闭","仅外地车","仅安检","同时开放"]
let columns = [
    "情景","运行小时","当地整点","人口","在岗总数","市库余额 分","安检岗位","安检在岗","本小时安检工资 分","安排警车","设备日费 分",
    "累计网约完单","累计本地私家车完单","累计外地车辆完单","累计自动驾驶完单","累计网约出租车完单","累计实付 分","累计本地司机净收入 分",
    "累计代扣所得税 分","累计消费税 分","累计外地净收入 分","分账差额 分","本小时呼叫","本小时接单","本小时均价指数","外地在线","本地在线",
    "偏远呼叫","偏远接单","活动接单","公共交通出行"
]

func start(_ original:City, in dir:URL) throws {
    for group in variants.indices {
        var city=original
        if group & 1 != 0 {
            var rate=original.town.cityPolicy.fare
            rate.network.allowOutside=true
            OrdinanceEdit.hire(original.town.cityPolicy.fare,rate).apply(to:&city.town)
        }
        if group & 2 != 0 {
            OrdinanceEdit.security(false,true).apply(to:&city.town)
            let world=try BuiltWorld(city)
            guard city.reconcilePeople(world.streets) else {throw Violation("bad jobs")}
        }
        try WorldFile.write(city,to:dir.appendingPathComponent("start-\(group).fel"),mode:.compact)
    }
}

// The starting city already has receipts from the previous day. Subtract
// those from every cumulative counter, but leave hourly pulses as measured.
func metrics(_ city:City,group:Int,original:City,elapsed:Int) throws -> [Int64] {
    let town=city.town,desk=town.metroWatch(),policy=town.cityPolicy
    try town.validateBoardings()
    guard town.hour==original.town.hour+elapsed,city.people.validReservations,
          city.traffic.running.allSatisfy(\.validLoad),Endurance.employmentMatches(town),
          policy.checkBags==(group & 2 != 0),policy.fare.network.allowOutside==(group & 1 != 0)
    else {throw Violation("unexpected policy, time, manifest or payroll")}
    let meter=city.traffic.cabMeter ?? CabMeter()
    let now=meter.online,then=(original.traffic.cabMeter ?? CabMeter()).online,pulse=meter.pulse
    guard then.valid,now.valid,pulse?.valid != false else{throw Violation("ride books")}
    let state=[group,elapsed,town.hour%24,town.population,town.employed].map(Int64.init)
    let security=[town.balance,Int64(desk.posts),Int64(town.screeners?.filled ?? 0),town.screeners?.payroll ?? 0,
                  Int64(desk.policeCars),desk.equipment]
    let counts=[now.total-then.total,now.owners-then.owners,(now.outside ?? 0)-(then.outside ?? 0),
                now.pods-then.pods,now.taxis-then.taxis]
    guard counts.allSatisfy({$0>=0}),counts[0]==counts.dropFirst().reduce(0,+) else{throw Violation("ride totals")}
    let tax=[now.paid-then.paid,now.driverNet-then.driverNet,now.withheld-then.withheld,
             (now.consumption ?? 0)-(then.consumption ?? 0),(now.exported ?? 0)-(then.exported ?? 0),now.residual]
    let hourly:[Int?]=[pulse?.requests,pulse?.served,pulse?.average,pulse?.visitors,pulse?.local,
                       pulse?.remoteCalls,pulse?.remoteServed,pulse?.events,city.traffic.statistics.transit]
    var row=state+security
    row.append(contentsOf:counts.map(Int64.init))
    row.append(contentsOf:tax)
    row.append(contentsOf:hourly.map{Int64($0 ?? 0)})
    guard row.count==columns.count else{throw Violation("unmatched policy fields")}
    return row
}

func report(_ original:City,in dir:URL,version:String,hours:[Int]) throws {
    guard hours.count==12,hours.last==original.town.hour+24,
          hours.first!>original.town.hour,zip(hours,hours.dropFirst()).allSatisfy({$0<$1}),
          version.allSatisfy({$0.isNumber || $0=="."}) else{throw Violation("invalid preview")}
    var results=[String:[[Int64]]]()
    var csv="\u{feff}"+columns.joined(separator:",")+"\n"
    for (group,name) in variants.enumerated() {
        for hour in hours {
            let file=dir.appendingPathComponent("trial-\(group).h\(hour).fel")
            let sample=try WorldFile.read(file)
            let row=try metrics(sample,group:group,original:original,elapsed:hour-original.town.hour)
            results[name,default:[]].append(row)
            csv+=name+","+row.dropFirst().map(String.init).joined(separator:",")+"\n"
            if hour==hours.last {
                print("\(name) • \(row[11]) trips • \(row[7]) staffed • \(row[21]) cents unaccounted")
            }
        }
    }
    let encoded=String(decoding:try JSONEncoder().encode(results),as:UTF8.self)
    let page=try String(contentsOfFile:"Scripts/council.html.in",encoding:.utf8)
        .replacingOccurrences(of:"__VERSION__",with:version)
        .replacingOccurrences(of:"__PEOPLE__",with:original.town.population.formatted(.number.locale(Locale(identifier:"zh_CN"))))
        .replacingOccurrences(of:"__TRIALS__",with:encoded)
    try csv.write(to:dir.appendingPathComponent("Policy.csv"),atomically:true,encoding:.utf8)
    try page.write(to:dir.appendingPathComponent("Policy.html"),atomically:true,encoding:.utf8)
}

do {
    let args=CommandLine.arguments
    guard args.count==5 else{throw Violation("usage: council prepare|compare directory version hours")}
    let folder=URL(fileURLWithPath:args[2],isDirectory:true)
    let city=try WorldFile.read(folder.appendingPathComponent("Council.fel"))
    guard city.town.hour==54,!city.town.cityPolicy.checkBags,!city.town.cityPolicy.fare.network.allowOutside
        else{throw Violation("expected the unmodified 06:00 council save")}
    switch args[1] {
    case "prepare":try start(city,in:folder)
    case "compare":try report(city,in:folder,version:args[3],hours:args[4].split(separator:",").compactMap{Int($0)})
    default:throw Violation("invalid comparison command")
    }
} catch {
    print("Council experiment failed • \(error)")
    exit(1)
}
