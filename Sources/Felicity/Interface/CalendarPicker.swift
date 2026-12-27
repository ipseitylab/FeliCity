import SwiftUI

extension Studio {
    func setCalendar(_ rate:CalendarRate) {
        guard rate != city.calendar.rate,!busy else{return}
        playback.rebase(at:CACurrentMediaTime())
        city.calendar.rate=rate
        timeSteps.invalidate(modelEpoch,revision)
        dirty=true
        version &+= 1
    }
    func calendarCard(_ rate:CalendarRate)->GameOption {
        let tint:Color=switch rate {
        case .growth:StudioPalette.amber
        case .balanced:accent
        case .observing:StudioPalette.sky
        case .wallTime:StudioPalette.meadow
        }
        let badge=rate.minutesPerDay<60 ? "\(rate.minutesPerDay) "+text("calendarMinute"):
                                            "\(rate.minutesPerDay/60) "+text("calendarHour")
        return GameOption(text(rate.name),rate.symbol,text(rate.name+"Help"),hue:tint,badge:badge)
    }
    func chooseCalendar() {
        presentOptions(text("calendarTitle"),hint:text("calendarHint"),Binding(get:{self.city.calendar.rate},
                       set:{[weak self] v in self?.setCalendar(v)}),CalendarRate.allCases,calendarCard)
    }
}

struct ClockFace:View {
    @ObservedObject var s:Studio
    var body:some View {
        let env=s.city.town.environment
        let symbol=env.state.symbol(env.sun(s.city.town.hour,fraction:s.city.calendar.fraction).w>0.1)
        HStack(spacing:7) {
            Button{s.changeTool(.camera)}label:{
                Image(systemName:symbol).font(.system(size:22,weight:.medium))
                    .symbolRenderingMode(.multicolor).frame(width:28,height:35)
            }.buttonStyle(.plain).help(s.text("solarClock"))
            Button{s.chooseCalendar()}label:{
                VStack(alignment:.leading,spacing:2){
                    HStack(spacing:3) {
                        Text(s.city.clockLabel).instrument(14,weight:.bold).monospacedDigit()
                        Image(systemName:"chevron.down").font(.system(size:8,weight:.bold)).foregroundStyle(dim)
                    }
                    Text("\(Int(env.temperature.rounded()))°  ·  "+s.text("dayShort")+" \(s.city.town.day+1)")
                        .instrument(10,weight:.medium).foregroundStyle(dim)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(s.text("calendarTitle"))
                .accessibilityValue(s.city.clockLabel+" · "+s.text(s.city.calendar.rate.name))
                .help(s.text("calendarTitle")+" · "+s.calendarCard(s.city.calendar.rate).badge)
        }
    }
}
