import Foundation

/// The street integrator advances in physical seconds. These choices only
/// determine how many civil seconds pass in one second of street motion.
/// A minute on the clock, a signal phase and a headway have distinct units.
enum CalendarRate:Int,CaseIterable,Codable,Sendable {
    case growth=120,balanced=30,observing=12,wallTime=1
    var minutesPerDay:Int {1440/rawValue}
    var secondsPerHour:Int {3600/rawValue}
    var name:String {
        switch self {
        case .growth:"calendarGrowth"
        case .balanced:"calendarBalanced"
        case .observing:"calendarObserving"
        case .wallTime:"calendarWall"
        }
    }
    var symbol:String {
        switch self {
        case .growth:"building.2.fill"
        case .balanced:"sun.and.horizon.fill"
        case .observing:"figure.walk"
        case .wallTime:"clock"
        }
    }
}

struct CityCalendar:Codable,Equatable,Sendable {
    static let ticksPerSecond=25
    static let units=3600*ticksPerSecond
    var rate:CalendarRate = .balanced
    /// 1/25 civil second. Keep this remainder on edits, rate changes and reloads.
    var within=0
    var valid:Bool {(0..<Self.units).contains(within)}
    var fraction:Float {Float(within)/Float(Self.units)}
    var minute:Int {within/(60*Self.ticksPerSecond)}
    var second:Int {within/Self.ticksPerSecond%60}
    var ticksToHour:Int {remaining(at:rate.rawValue)}
    func remaining(at stride:Int)->Int {(Self.units-within+stride-1)/stride}
    @discardableResult mutating func advance(_ ticks:Int,at override:Int?=nil)->Bool {
        let stride=override ?? rate.rawValue
        precondition(ticks>=0 && ticks<=remaining(at:stride))
        within+=ticks*stride
        if within<Self.units {return false}
        within-=Self.units
        return true
    }
    /// Sampling rate for the static far shadow cascade. The projection used
    /// to read it must stay identical to the one used to render the depth.
    var shadowStep:Int {within/(30*Self.ticksPerSecond)}
    var shadowFraction:Float {Float(shadowStep)/120}
}

/// This optional clock is for explicitly requested compressed headless
/// regressions only. It never becomes a saved pace or a game preference.
enum AuditTime {
    static func stride(_ calendar:CityCalendar)->Int {
        let batch=ProcessInfo.processInfo.environment["FEL_BATCH_CLOCK"]=="1"
        return batch ? 2400:calendar.rate.rawValue
    }
}

extension City {
    var clockLabel:String {String(format:"%02d:%02d",town.hour%24,calendar.minute)}
    var calendarMinute:Int {town.hour*60+calendar.minute}
}
