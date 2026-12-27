import SwiftUI
import simd

struct SignalStrip:View {
    let program:SignalProgram
    let node:Junction
    @ObservedObject var s:Studio
    var body:some View {
        let clock=s.city.traffic.detector(node)
        let active=program.position(at:s.city.traffic.simulationTime,clock:clock)
        let extra=clock.map{Float($0.green)*0.1-Float(program.phases[active.phase].duration)} ?? 0
        let scale=max(1,Float(program.cycle)+extra)
        return VStack(spacing:6){
            HStack {
                Label(s.text(program.actuation==nil ? "cycle":"sensedCycle"),systemImage:"timer")
                    .font(.system(size:11,weight:.medium)).foregroundStyle(dim)
                Text("\(Int(scale.rounded())) s").instrument(12)
                Spacer()
                Circle().fill(active.color.tint).frame(width:7,height:7)
                Text("\(active.phase+1)  ·  \(active.colourSeconds(program)) s").instrument(13,weight:.bold)
            }
            GeometryReader{g in
                let w=g.size.width/CGFloat(scale)
                let spent=program.phases.prefix(active.phase).reduce(0){$0+$1.total}
                HStack(spacing:0) {
                    ForEach(program.phases.indices,id:\.self){i in
                        let a=program.phases[i]
                        let width=Float(a.duration)+(active.phase==i ? extra:0)
                        HStack(spacing:0) {
                            Rectangle().fill(accent.opacity(i==active.phase ? 0.88:0.38)).frame(width:w*CGFloat(max(0,width)))
                            Rectangle().fill(StudioPalette.amber.opacity(0.93)).frame(width:w*CGFloat(a.amber))
                            Rectangle().fill(StudioPalette.coral.opacity(0.8)).frame(width:w*CGFloat(a.clearance))
                        }
                        .contentShape(Rectangle()).onTapGesture{s.director.phase=i}
                    }
                }.frame(height:10).clipShape(Capsule()).offset(y:4)
                Capsule().fill(Color.white).frame(width:2,height:18).offset(x:w*CGFloat(Float(spent)+active.age)-1)
            }.frame(height:18)
        }.padding(10).recess(12)
    }
}

extension HUD {
    @ViewBuilder func detectorPanel(_ node:Junction,_ program:SignalProgram)->some View {
        HStack(spacing:5){
            chip("fixedTiming",program.actuation==nil){s.signalEdit{$0.actuation=nil}}
            chip("demandTiming",program.actuation != nil){
                if program.actuation==nil {s.signalEdit{$0.group=0;$0.actuation=DetectorSettings()}}
            }.disabled(program.group != 0)
        }
        SignalStrip(program:program,node:node,s:s)
        if let settings=program.actuation {
            let clock=s.city.traffic.detector(node)
            HStack {
                GaugeLabel(title:t("detectorQueue"),value:String(clock?.queued ?? 0),icon:"car.fill",color:accent)
                Spacer()
                GaugeLabel(title:t("sensorWait"),value:"\(Int(clock?.oldest ?? 0)) s",icon:"clock",color:StudioPalette.amber)
                Spacer()
                GaugeLabel(title:t("detectorBlocked"),value:String(clock?.blocked ?? 0),icon:"pause.circle",color:StudioPalette.coral)
            }.padding(10).recess(12)
            DisclosureGroup(t("loopPolicy")){
                VStack(spacing:8){
                    numeric("greenFloor",settings.minimum,3...45,unit:" s"){v in s.signalEdit{$0.actuation?.minimum=v}}
                    numeric("greenAdd",settings.extensionLimit,0...60,unit:" s"){v in s.signalEdit{$0.actuation?.extensionLimit=v}}
                    numeric("gapTime",settings.gap,1...10,unit:" s"){v in s.signalEdit{$0.actuation?.gap=v}}
                    numeric("sensorRange",settings.reach,18...160,step:2,unit:" m"){v in s.signalEdit{$0.actuation?.reach=v}}
                    check("busCall",settings.publicPriority){v in s.signalEdit{$0.actuation?.publicPriority=v}}
                    check("urgentCall",settings.rescuePriority){v in s.signalEdit{$0.actuation?.rescuePriority=v}}
                    if let clock {
                        row("greenDecisions","\(clock.released) / \(clock.extended)")
                        row("observedCalls","\(clock.people) / \(clock.buses) / \(clock.rescue)")
                    }
                    Text(t("loopHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                }
            }.font(.callout)
        }else if program.group>0 {
            Text(t("groupTimingTip")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
    }

    @ViewBuilder func wavePanel(_ program:SignalProgram)->some View {
        if program.actuation==nil {
            numeric("greenGroup",program.group,0...128){v in s.signalEdit{$0.group=v}}
            if let wave=s.progression {
                if !wave.stops.isEmpty {
                    HStack {
                        Label(t("progressionTitle"),systemImage:"arrow.triangle.swap").font(.caption)
                        Spacer()
                        Text("\(wave.stops.count)").instrument(12)
                    }.foregroundStyle(accent)
                    ForEach(wave.stops.sorted{abs($0.metres)<abs($1.metres)}.prefix(6)){ stop in
                        HStack {
                            Image(systemName:stop.metres>0 ? "arrow.up.to.line":"arrow.down.to.line")
                            Text(String(format:"%+.0f m",stop.metres))
                            Spacer()
                            Text(String(format:"%+.1f s",stop.seconds))
                            Image(systemName:"chevron.right").foregroundStyle(dim)
                            Text("\(stop.schedule.offset) s").foregroundStyle(accent)
                        }.instrument(11,weight:.medium)
                    }
                    Text(t("progressionHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                }
                if wave.excluded>0 {row("waveSkipped","\(wave.excluded)",StudioPalette.amber)}
            }
            chip("wave",false){s.syncCorridor()}.disabled(program.group==0)
        }
    }
}
