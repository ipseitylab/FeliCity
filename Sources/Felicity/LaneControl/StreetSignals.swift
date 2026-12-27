import Foundation
import simd
import SwiftUI

enum CorridorLights:String,CaseIterable,Sendable {
    case junctionAuto,junctionForced,junctionUnlit
}

extension Control {
    var lightMode:CorridorLights {
        get {darkCorridor==true ? .junctionUnlit:signal ? .junctionForced:.junctionAuto}
        set {darkCorridor=newValue == .junctionUnlit ? true:nil;signal=newValue == .junctionForced}
    }
}

extension Junction {
    /// An at-grade meeting of motor approaches needs a controller even on
    /// an empty map. Use the union of legal tidal paths, so reversing a lane
    /// cannot strand traffic on an approach without a phase.
    mutating func prepareSignals(){
        guard paved,!isCircle,returnPoint==nil,arms.count<=12 else{return}
        let hasTidal=arms.contains(where:{$0.style.laneControl?.values.contains(where:{$0.tidal != nil})==true})
        var incoming=0,protected=Set<ArmID>()
        for i in arms.indices {
            let bank=LampLayout(self,arms[i])
            if !bank.movements.isEmpty {incoming+=1}
            if bank.split {protected.insert(arms[i].id)}
            arms[i].lampLayout=hasTidal ? nil:bank
        }
        guard incoming>=2 else{return}
        let automatic:SignalProgram
        if let advance=managedPocket {
            automatic=SignalProgram.protectedTurns(arms,advance:advance,bays:resolvedPockets)
        }else{
            let width=span*2
            let duration=clamp(32+Int(width*0.84)+max(0,arms.count-4)*9,36,104)
            let principal=arms.min{
                if $0.style.half != $1.style.half {return $0.style.half>$1.style.half}
                return $0.id<$1.id
            }!
            let distance=dot(center.plane,principal.outward*Float(principal.along))
            let pace=Float(principal.style.kind == .avenue ? 14:11)
            automatic=SignalProgram.street(arms,split:protected,duration:duration,offset:-Int(distance/pace)%duration)
        }
        streetProgram=automatic
        // Retain the user's phase timings and closed movements on all surviving
        // arms. Never leave a newly connected fourth arm permanently at red.
        guard var design=active,var manual=design.signal,manual.enabled else{return}
        let current=Set(arms.map(\.id))
        let prior=Set(design.signalArms ?? manual.phases.flatMap{$0.heads.map(\.arm)})
        guard prior != current else{return}
        manual.timedRightArms=manual.rightTimings.filter{current.contains($0)}
        let fresh=current.subtracting(prior)
        for k in manual.phases.indices {manual.phases[k].heads.removeAll{!current.contains($0.arm)}}
        for id in fresh.sorted() {
            guard let arm=arms.first(where:{$0.id==id}) else{continue}
            let opposite=arms.filter{$0.id != id && dot($0.outward,arm.outward) < -0.86}
                .min{dot($0.outward,arm.outward)<dot($1.outward,arm.outward)}
            if let other=opposite,manual.phases.contains(where:{$0.heads.contains(where:{$0.arm==other.id && !$0.green.isEmpty})}) {
                for i in manual.phases.indices {
                    if var head=manual.phases[i].heads.first(where:{$0.arm==other.id}) {
                        head.arm=id;head.laneGreens=nil
                        manual.phases[i].heads.append(head)
                    }
                }
            } else if manual.phases.count<12 {
                manual.phases.append(SignalPhase(duration:12,heads:[SignalHead(arm:id)]))
            } else {
                // At the phase count limit, use a compatible existing
                // movement if possible. The arbiter still protects conflicts.
                if let j=manual.phases.indices.min(by:{manual.phases[$0].heads.count<manual.phases[$1].heads.count}) {
                    manual.phases[j].heads.append(SignalHead(arm:id))
                }
            }
        }
        if manual.valid {
            design.signal=manual;design.signalArms=current.sorted()
            design.roads=Set(arms.map(\.road)).sorted();active=design
        }
    }
}

extension HUD {
    var corridorLightPicker:some View {
        Picker(t("signal"),selection:streetRule(\.lightMode)){
            ForEach(CorridorLights.allCases,id:\.self){k in Text(t(k.rawValue)).tag(k)}
        }.pickerStyle(.segmented)
        .help(t("lightChoiceHint"))
    }
}
