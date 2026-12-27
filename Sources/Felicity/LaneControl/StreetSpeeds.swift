import SwiftUI

/// A view of the displayed simulation snapshot. Count physical street users
/// only, with a separate moving average so a red light cannot be mistaken
/// for a low cruise speed. Never sample parked vehicles or scheduled dwell.
struct StreetSpeeds {
    struct Sample {
        var moving=0,waiting=0
        var sum:Float=0
        var mean:Float? {moving>0 ? sum/Float(moving):nil}
        var count:Int {moving+waiting}
        mutating func add(_ speed:Float) {
            if speed<0.3 {waiting+=1}
            else {moving+=1;sum+=speed}
        }
    }
    var motors=Sample()
    var modes=[RoadUser:Sample]()

    init(_ vehicles:borrowing [Move]) {
        for i in vehicles.indices {
            let m=vehicles[i]
            guard m.kind<=2 || m.kind==4 || m.kind==9,!m.roadUser.isRail,
                  (m.driver?.dwell ?? 0)<=0,m.activeAccess()==nil else{continue}
            var user=m.roadUser
            if m.kind==9 {user = .cyclist}
            else if m.driver?.cab != nil && user != .rideHail {user = .taxiCab}
            if m.kind<=2 {motors.add(m.rate)}
            modes[user,default:Sample()].add(m.rate)
        }
    }
}

extension HUD {
    @ViewBuilder func streetSpeeds(_ traffic:Traffic)->some View {
        let report=StreetSpeeds(traffic.running)
        let unit=s.director.speedUnit
        title("streetSpeeds","speedometer")
        row("motorMean",report.motors.mean.map{unit.reading($0)+" "+unit.symbol} ?? "—",accent)
        numeric("speedBiasShare",traffic.preferences.speedBiasShare,0...100,step:5,unit:"%"){
            s.editTrafficOptions(\.speedBiasShare,$0)
        }.help(t("speedBiasHelp"))
        if !report.modes.isEmpty {
            DisclosureGroup {
                Grid(alignment:.trailing,horizontalSpacing:11,verticalSpacing:7){
                    GridRow {
                        Text(t("paceMode")).frame(maxWidth:.infinity,alignment:.leading)
                        Text(t("paceCount"))
                        Text(t("paceStopped"))
                        Text(unit.symbol)
                    }.foregroundStyle(dim)
                    ForEach(RoadUser.allCases,id:\.self){user in
                        if let sample=report.modes[user] {
                            GridRow {
                                Text(t(user.rawValue)).frame(maxWidth:.infinity,alignment:.leading)
                                Text(String(sample.count))
                                Text(String(sample.waiting))
                                Text(sample.mean.map(unit.reading) ?? "—").foregroundStyle(accent)
                            }
                        }
                    }
                }.instrument(11).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75).padding(.top,6)
                Text(t("paceSampleHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }label:{
                Text(t("paceBreakdown")).instrument(12)
            }.tint(accent)
        }
        Divider()
    }
}
