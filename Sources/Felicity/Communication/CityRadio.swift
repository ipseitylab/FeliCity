import AVFAudio
import FelicityContracts
import SwiftUI

enum RadioChannel:String,Sendable,CaseIterable {
    case quietRadio,civicRadio,roadRadio,climateRadio,eventsRadio
}

/// Use the last committed hour. A warning, its impact and a follow-up are
/// separate bulletins. A held frame or a change of camera never queues speech.
struct Bulletin:Equatable,Sendable {
    let transcript:String
    let language:String
    let urgent:Bool
    static func make(_ t:Town,channel:RadioChannel,alerts:Bool,words:Words,chinese:Bool)->Self? {
        func say(_ key:String,_ args:[String:MessageValue]=[:])->String {words.text(key,chinese,args)}
        let language=words.active(chinese).locale
        if alerts,let incident=t.market.alert {
            var args:[String:MessageValue]=["event":.text(say(incident.event.rawValue)),
               "east":.integer(Int(incident.point.x)),"south":.integer(Int(incident.point.y))]
            if let hour=incident.impactHour,hour>t.hour {
                args["hours"] = .integer(hour-t.hour)
                return Self(transcript:say("hazardForecast",args),language:language,urgent:true)
            }
            args["safe"] = .integer(incident.evacuated)
            args["injured"] = .integer(incident.injured ?? 0)
            return Self(transcript:say("hazardBulletin",args),language:language,urgent:true)
        }
        let text:String
        switch channel {
        case .quietRadio:return nil
        case .civicRadio:
            text=say("civicBulletin",["residents":.integer(t.population),"jobs":.integer(t.employed),
                                      "flow":.money(t.revenue-t.expenses)])
        case .roadRadio:
            let cases=t.accidents?.filter{!$0.cleared}.count ?? 0
            let lines=t.lines.filter{$0.operating(t.hour)}.count
            text=say("roadBulletin",["routes":.integer(lines),"cases":.integer(cases),
                "closed":.integer(Set(t.incidents.keys).union(t.lift.filter{$0.value}.keys).count+(t.frontageIncidents?.count ?? 0))])
        case .climateRadio:
            let e=t.environment
            text=say("climateBulletin",["sky":.text(say(e.state.rawValue)),
              "degrees":.integer(Int(e.temperature.rounded())),"wind":.integer(Int(e.velocity.rounded()))])
        case .eventsRadio:
            let market=t.market
            if let start=market.festival,start>t.hour,let event=market.performance {
                text=say("ticketBulletin",["event":.text(say(event.kind.rawValue)),"hours":.integer(start-t.hour),
                  "tickets":.integer(max(0,event.capacity-event.attendance-event.reserved.count))])
            }else{
                text=say("visitorBulletin",["guests":.integer(market.guests),"fans":.integer(market.attendance)])
            }
        }
        return Self(transcript:text,language:language,urgent:false)
    }
}
@MainActor final class RadioReceiver {
    private var speaker:AVSpeechSynthesizer?
    private var last:Bulletin?
    private var slot:Int?
    private var channel:RadioChannel?
    private var warning:EmergencyID?
    private var pack:String?
    private struct EmergencyID:Equatable {
        var kind:Hazard
        var location:V2
        var until:Int
        var pending:Bool
    }
    var ducking:Float {speaker?.isSpeaking==true ? last?.urgent==true ? 0.16:0.38:1}
    func stop(){
        speaker?.stopSpeaking(at:.immediate)
        last=nil;slot=nil;warning=nil;pack=nil;channel=nil
    }
    func update(_ s:Studio,force:Bool=false){
        let t=s.city.town,channel=s.radioChannel
        let warning=s.emergencyRadio ? t.market.alert.map{
            EmergencyID(kind:$0.event,location:$0.point,until:$0.until,pending:$0.impactHour != nil)
        }:nil
        let hour=t.hour,slot=warning==nil ? hour/3:hour
        let pack=s.words.active(s.chinese).id
        let changed=self.channel != channel || self.warning != warning || self.pack != pack
        guard s.sound,s.radioVolume>0,s.volume>0 else{if last != nil {stop()};return}
        guard force || changed || self.slot != slot else{return}
        self.channel=channel;self.warning=warning;self.slot=slot;self.pack=pack
        guard let item=s.bulletin else{stop();return}
        if !force && !changed && last==item {return}
        if speaker==nil {speaker=AVSpeechSynthesizer()}
        guard let speaker else{return}
        if speaker.isSpeaking {
            if !force && !changed && !item.urgent {return}
            speaker.stopSpeaking(at:.immediate)
        }
        last=item
        let speech=AVSpeechUtterance(string:String(item.transcript.prefix(600)))
        let locale=item.language=="zh-Hans" ? "zh-CN":item.language=="en" ? "en-US":item.language
        speech.voice=AVSpeechSynthesisVoice(language:locale)
        speech.volume=clamp(s.radioVolume*s.volume,0,1)
        speaker.speak(speech)
    }
}
extension Studio {
    var bulletin:Bulletin? {
        Bulletin.make(city.town,channel:radioChannel,alerts:emergencyRadio,words:words,chinese:chinese)
    }
    func mixSound(_ now:Double){
        guard sound,now>=nextMix else{return}
        nextMix=now+0.1
        radioReceiver.update(self)
        soundscape?.focus(city,gain:volume*radioReceiver.ducking)
    }
}
extension HUD {
    @ViewBuilder var radioControls:some View {
        title("radioTitle","radio")
        Picker(t("radioChannel"),selection:$s.radioChannel) {
            ForEach(RadioChannel.allCases,id:\.self){item in Text(t(item.rawValue)).tag(item)}
        }.labelsHidden()
        feature("radioOverride",$s.emergencyRadio)
        if let bulletin=s.bulletin {
            Text(bulletin.transcript).font(.callout).fixedSize(horizontal:false,vertical:true)
                .foregroundStyle(bulletin.urgent ? .orange:dim)
            if s.sound {
                slider("radioVolume",$s.radioVolume,0...1,0.05,"")
                chip("radioReplay",false){s.radioReceiver.update(s,force:true)}
            }
        }
    }
}
