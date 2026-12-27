import QuartzCore
import Foundation

/// The camera follows display time. City time is sampled separately so a
/// rate change can close the previous interval at the old multiplier.
struct PlaybackClock {
    private var last:Double?
    private(set) var pending=0.0

    static func batchSize(_ speed:Float)->Int {speed>=10 ? 3:speed>=5 ? 2:1}

    /// A display sample can interpolate between two successive traffic poses.
    /// End a fast batch at the first 10 Hz update, alternating 3 and 2 ticks
    /// without retaining another full traffic snapshot.
    static func steps(_ speed:Float,trafficResidual:Double)->Int {
        let limit=batchSize(speed)
        guard limit>2 else{return limit}
        let remaining=0.1-trafficResidual-1e-7
        return min(limit,max(1,Int(ceil(remaining/SimulationWorker.quantum))))
    }

    /// Keep the fractional step but exclude paused time and loading screens.
    mutating func rebase(at now:Double?=nil){last=now}

    mutating func sample(at now:Double,speed:Float) {
        guard let start=last else{last=now;return}
        guard now>start else{return}
        let interval=min(0.1,now-start)*Double(speed)
        last=now
        // Carry one complete batch plus a fractional tick, even if playback
        // slows before publication. A single 120 Hz frame earns 83 ms at 10×.
        let carry=4*SimulationWorker.quantum
        pending=min(pending,carry)+interval
    }

    mutating func consume(_ steps:Int)->Bool {
        let span=Double(steps)*SimulationWorker.quantum
        guard steps>0,pending+1e-9>=span else{return false}
        pending=max(0,pending-span)
        return true
    }
}

/// One ordered producer for the actual simulation. Each result is consumed
/// exactly once. The renderer has no mechanism to pause this producer on
/// navigation or to invalidate work because the camera moved.
struct FrameSchedule {
    var ready=[Advance]()
    var generation:UInt64=0
    var version:UInt64=0
    var world:UInt64=0
    var hourCost:Double=0
    private(set) var settlementRate:Float?
    var peakQueue=0
    var boundaryMS:Double=0
    var lateFrames=0
    mutating func invalidate(_ value:UInt64,_ revision:UInt64){
        guard version != value || world != revision else{return}
        generation &+= 1;version=value;world=revision
        settlementRate=nil
        ready.removeAll(keepingCapacity:true)
    }
    mutating func retime(from old:Float,to speed:Float) {
        let limit=PlaybackClock.batchSize(speed)
        guard limit<PlaybackClock.batchSize(old) else{return}
        // Reject a large in-flight job too. Smaller solved steps remain
        // usable until the first oversized result breaks their dependency chain.
        generation &+= 1
        settlementRate=nil
        if let i=ready.firstIndex(where:{$0.waterSteps>limit}) {
            ready.removeSubrange(i...)
        }
    }
    mutating func note(_ result:Advance) {
        if result.report != nil {
            settlementRate=nil
            boundaryMS=result.cpu
            hourCost=max(hourCost*0.87,result.cpu)
        }
        ready.append(result);peakQueue=max(peakQueue,ready.count)
    }
    // Estimate the wall time needed for one S01–S18 pass. A large city's
    // first peak after loading can run for several seconds on a cold graph.
    private func expectedMS(_ residents:Int)->Double {
        let cold=min(3600,Double(residents)*0.00029)
        let initial=min(767,10+Double(residents)*0.00063)
        return max(cold,hourCost>0 ? hourCost:initial)*1.19+43
    }

    // Keep the ordinary queue small. Only near a long settlement can it
    // borrow a bounded fraction of RAM. Release that allowance under pressure.
    private static let queueBytes=max(96<<20,min(384<<20,Int(ProcessInfo.processInfo.physicalMemory/96)))
    func horizon(_ state:City,speed:Float,underPressure:Bool=false)->Int {
        let perStep=Land.count*16+state.land.outerWater.blocks.count*RegionalWater.count*16 +
            state.traffic.running.count*MemoryLayout<Move>.stride
        let batch=PlaybackClock.batchSize(speed)
        let batchMS=min(100,Double(batch)*SimulationWorker.quantum*1000)
        let expected=expectedMS(state.people.count)
        let need=max(2,Int(ceil(expected*Double(speed)/batchMS)))
        let approaching=state.calendar.ticksToHour<=2*need*batch
        let expand = !underPressure && expected>1000 && approaching
        let budget=expand ? Self.queueBytes:96<<20
        return min(need,expand ? 96:22,max(2,budget/max(1,perStep)))
    }

    // A save may resume too close to the next hour to build the usual lead.
    // Spread the remaining solved ticks over the expected wait. The worker
    // still integrates every fixed step, and the chosen speed is unchanged.
    mutating func beginSettlement(residents:Int) {
        let expected=expectedMS(residents)
        guard expected>1000,!ready.isEmpty else{return}
        let ticks=ready.reduce(0){$0+$1.waterSteps}
        settlementRate=Float(Double(ticks)*SimulationWorker.quantum*1000/expected)
    }
    mutating func endSettlement(){settlementRate=nil}
    func presentationSpeed(_ requested:Float,residents:Int,ticksToHour:Int)->Float {
        if let settlementRate {return min(requested,settlementRate)}
        // At 5× and 10× the consumer can drain every solved batch before
        // the worker even starts the hourly pass. Build a short lead during
        // the final 24 batches, until 12 are ready or the hour is solved.
        // Only pace presentation. The worker continues at the selected rate.
        let batch=PlaybackClock.batchSize(requested)
        let span=24*batch
        guard batch>1,ticksToHour<=span,ready.count<12,ready.last?.report==nil else{return requested}
        let expected=expectedMS(residents)
        guard expected>1000 else{return requested}
        return min(requested,Float(Double(span)*SimulationWorker.quantum*1000/expected))
    }
}

extension Studio {
    /// Start cold route searches when a large world is first presented.
    /// Only immutable street and building snapshots cross the task boundary.
    /// Small towns keep lazy allocation. A replacement cancels pending work.
    func primeCityRoutes() {
        routePreparation?.cancel()
        routePreparation=nil
        guard city.people.count>=100_000,!low,info.pressure=="normal" else{return}
        let graph=built.streets,town=city.town
        routePreparation=Task.detached(priority:.userInitiated){
            graph.mobility.prime(graph,town:town)
        }
    }
    var simulationRunning:Bool {menuPage==nil && !busy && !paused && !showAtlas && !showMaps && exhibit==nil && desk==nil}
    func presentationSpeed(_ selected:Float)->Float {
        timeSteps.presentationSpeed(selected,residents:city.people.count,ticksToHour:city.calendar.ticksToHour)
    }
    func simulate(at now:Double) {
        timeSteps.invalidate(modelEpoch,revision)
        guard simulationRunning else{playback.rebase();return}
        playback.sample(at:now,speed:presentationSpeed(speed))
        let firstTick=city.tick,firstMinute=city.calendar.minute,firstHour=city.town.hour
        while let frame=timeSteps.ready.first,playback.consume(frame.waterSteps) {
            timeSteps.ready.removeFirst()
            let grant=city.town.granted
            let points=city.town.earnedPoints
            var committed=frame.state
            committed.rig=viewRig
            city=committed;waterRevision &+= 1;lastWorkerMS=frame.cpu
            if let report=frame.report {
                latestTiming=report.timings;completedHours+=1
                if grant != city.town.granted {toast("grant")}
                else if city.town.earnedPoints>points && (try? city.town.treasury.sandbox)==false && message.isEmpty {toast("deskPointEarned")}
                if let geometry=frame.geometry {built.geometry=geometry;revision &+= 1;refreshNeeded=true}
            }
            timeSteps.version=modelEpoch;timeSteps.world=revision
        }
        // A batch may cross a refresh boundary without ever landing on its
        // exact tick. Publish the final state to SwiftUI once per draw.
        if city.tick != firstTick {
            let controlRoom=tool == .traffic && fleetPage == .controlRoom && panel && city.tick/6 != firstTick/6
            if controlRoom,director.page.sectionTool {
                // Keep editing the selected strip while both approaches are
                // red. A temporary closure must not select its neighbour.
                alignTrafficSelection()
            }else if controlRoom,let node=signalNode,let src=director.source,!node.inputs.contains(src) {
                director.source=node.inputs.first(where:{$0.road==src.road && $0.lane==src.lane})
                        ?? node.inputs.first(where:{$0.arm==src.arm}) ?? node.inputs.first
                roadID=director.source?.road
            }
            if city.calendar.minute != firstMinute || city.town.hour != firstHour || controlRoom ||
                (tool == .manage && page==1 && transit.draw) {version+=1}
        }
        if playback.pending>=SimulationWorker.quantum && timeSteps.ready.isEmpty {timeSteps.lateFrames+=1}
        produceSteps()
    }

    /// Build only as far as the next economic boundary. A genuine player
    /// edit replaces the source snapshot and invalidates dependent results.
    private func produceSteps() {
        guard !solving,simulationRunning,
              timeSteps.ready.last?.report==nil else{return}
        let rate=speed,count=timeSteps.horizon(city,speed:speed,underPressure:low || info.pressure != "normal")
        guard timeSteps.ready.count<count else{return}
        solving=true
        let ticket=timeSteps.generation
        Task {
            defer{timeSteps.endSettlement();solving=false}
            do {
                while simulationRunning,speed==rate,
                      ticket==timeSteps.generation,modelEpoch==timeSteps.version,revision==timeSteps.world,
                      timeSteps.ready.count<count,timeSteps.ready.last?.report==nil {
                    let base=timeSteps.ready.last?.state ?? city
                    let steps=min(PlaybackClock.steps(rate,trafficResidual:base.traffic.residual ?? 0),base.calendar.ticksToHour)
                    if steps==base.calendar.ticksToHour {timeSteps.beginSettlement(residents:base.people.count)}
                    let result=try await worker.process(city:base,world:built,steps:steps)
                    guard simulationRunning else{return}
                    guard ticket==timeSteps.generation,modelEpoch==timeSteps.version,revision==timeSteps.world,
                          (timeSteps.ready.last?.state.tick ?? city.tick)==base.tick else {
                        skippedEpochs+=1
                        return
                    }
                    timeSteps.note(result)
                }
            }catch{
                if ticket==timeSteps.generation && modelEpoch==timeSteps.version && revision==timeSteps.world {
                    FileHandle.standardError.write(Data("Simulation \(error)\n".utf8))
                    paused=true;toast(local(error,"gpu"))
                }
            }
        }
    }

    /// Smooth movement between the two solved 10 Hz poses at display
    /// cadence. Only the frame copy receives the fractional presentation
    /// time. Simulator state and saves remain on the actual fixed step.
    var displayTraffic:Traffic {
        var shown=city.traffic
        guard !busy,modelEpoch==timeSteps.version,revision==timeSteps.world else{return shown}
        let sub=(shown.residual ?? 0)+playback.pending
        if sub>=0.1,let next=timeSteps.ready.first,next.report==nil,
           next.state.traffic.simulationTime>shown.simulationTime,
           next.state.traffic.simulationTime-shown.simulationTime<0.101 {
            shown=next.state.traffic
            shown.residual=min(0.1,sub-0.1)
        }else{shown.residual=min(0.1,sub)}
        return shown
    }
    var displayCity:City {
        var result=city
        result.traffic=displayTraffic
        if result.traffic.simulationTime>city.traffic.simulationTime,let next=timeSteps.ready.first {
            result.town.rules=next.state.town.rules
            result.town.harbor=next.state.town.harbor
        }
        return result
    }
}
