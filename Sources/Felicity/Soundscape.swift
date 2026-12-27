import AVFAudio
import simd
import FelicityContracts

/// Filtered noise and individual droplet impulses. Immutable PCM loops, no IO on the render callback.
@MainActor
final class Soundscape {
  private let engine=AVAudioEngine()
  private let space=AVAudioEnvironmentNode()
  private var players=[AVAudioPlayerNode]()
  private var samples=[AVAudioPCMBuffer]()
  private let offline:Bool
  init(offline:Bool=false)throws{
    self.offline=offline
    guard let mono=AVAudioFormat(standardFormatWithSampleRate:48000,channels:1),
          let stereo=AVAudioFormat(standardFormatWithSampleRate:48000,channels:2) else{throw Violation("audioError")}
    engine.attach(space)
    try engine.connectNode(space,to:engine.mainMixerNode,format:stereo)
    space.distanceAttenuationParameters.referenceDistance=13
    space.distanceAttenuationParameters.rolloffFactor=0.72
    space.listenerPosition=AVAudio3DPoint(x:0,y:0,z:0)
    for channel in 0..<9 {
      let node=AVAudioPlayerNode()
      engine.attach(node);try engine.connectNode(node,to:space,format:mono)
      node.renderingAlgorithm = .equalPowerPanning
      let n=AVAudioFrameCount(channel==8 ? 48000*13:48000*4+channel*6779)
      guard let pcm=AVAudioPCMBuffer(pcmFormat:mono,frameCapacity:n),let data=pcm.floatChannelData?[0] else{throw Violation("audioError")}
      pcm.frameLength=n
      var slow:Float=0,mid:Float=0,drip:Float=0,phase:Float=0,bass:Float=0
      for i in 0..<Int(n) {
        let r=hashF(i*79+channel*271)*2-1
        slow+=(r-slow)*0.017;mid+=(r-mid)*0.169
        drip=hashF(i*349+channel*117)>0.9981 ? 1:drip*0.935
        let fade=min(1,Float(min(i,Int(n)-i))/660)
        let gust=0.44+noise(V2(Float(i)/31025,Float(channel)))
        let x:Float
        switch channel{
        case 0:x=slow*gust*0.74
        case 1:x=(r*0.042+drip*mid*0.61)*gust
        case 2:x=(mid-slow)*0.25*gust+slow*0.73
        case 3:x=mid*0.18*gust+slow*0.4
        case 4:x=(mid-slow)*0.18*gust
        case 5:
          // Speech-band murmur with independent, irregular syllable envelopes.
          let syllable=noise(V2(Float(i)/7300,41))
          let emphasis=noise(V2(Float(i)/4150,77))
          x=0.63*(mid-slow)*syllable*emphasis+slow*0.21
        case 6:
          // Continuous emergency siren sweep.
          let frequency:Float=910+340*sin(Float(i)*0.000072)
          phase+=frequency*(2*Float.pi/48000)
          if phase >= 2*Float.pi {phase-=2*Float.pi}
          x=(sin(phase)+0.2*sin(phase*2))*0.11
        case 7:
          let wheel=Float(i%20392)
          let joint=exp(-wheel/670)+exp(-abs(wheel-3720)/540)
          x=slow*0.77+(mid-slow)*(0.11+0.84*joint)
        default:
          bass+=(slow-bass)*0.012
          let time=Float(i)/48000
          let rumble=exp(-abs(time-1.34)*2.6)+exp(-abs(time-2.66)*1.07)*0.67
          x=rumble*(bass*2.1+mid*0.13*gust)

        }
        data[i]=x*fade
      }
      node.volume=0;players.append(node);samples.append(pcm)
    }
    if offline {try engine.enableManualRenderingMode(.offline,format:stereo,maximumFrameCount:4096)}
  }
  func start()throws{
    if engine.isRunning{return}
    engine.prepare();try engine.start()
    for (i,node) in players.enumerated(){
      node.scheduleBuffer(samples[i],at:nil,options:.loops)
      try node.playAudio()
    }
  }
  func stop() {
    for player in players {player.stop()}
    engine.stop()
  }
  func focus(_ city:City,gain:Float){
    let cam=city.rig.camera,eye=cam.eye
    let weather=city.town.environment
    var street:V3?,rail:V3?,response:V3?,voices:V3?
    var nearby=0
    func closest(_ current:V3?,_ next:V3)->V3{
      if let current,distance_squared(current,eye)<distance_squared(next,eye){return current}
      return next
    }
    for m in city.traffic.running {
      let p=m.position
      if m.kind==4 {
        voices=closest(voices,p)
        if distance_squared(p,eye)<6400 {nearby+=1}
      }else if m.roadUser.isRail {
        if m.rate>0.4 {rail=closest(rail,p)}
      }else if m.priorityResponse {response=closest(response,p)}
      else if m.travelsOnRoad && m.kind != 9 {street=closest(street,p)}
    }
    let events=city.town.market.attendance
    var game:V3?
    if events>0,let venue=city.town.market.performance?.venue,
       let lot=city.town.lots.first(where:{$0.id==venue}){
      game=xyz(lot.center,city.land.h(lot.center)+4)
    }
    var shore:V3?
    for j in stride(from:0,to:360,by:30) {
      let a=Float(j)*Float.pi/180
      for distance:Float in [12,36,84,160,280] {
        let p=cam.focus.plane+V2(cos(a),sin(a))*distance
        let d=city.land.depth(p)
        if d>0.4 {
          let q=xyz(p,city.land.h(p)+d)
          if shore==nil || length_squared(q-eye)<length_squared(shore!-eye){shore=q}
          break
        }
      }
    }
    let thunder=weather.state == .thunderstorm || city.town.market.alert?.event == .storm
    let weatherOrigin=city.town.market.alert?.event == .storm ? city.town.market.alert?.point:nil
    let rumble=weatherOrigin.map{xyz($0,city.land.h($0)+18)} ?? (eye+V3(-4,14,-9))
    let locations:[V3?]=[eye+V3(0,4,-8),eye+V3(3,6,4),street,shore,game,voices,response,rail,thunder ? rumble:nil]
    let breeze=0.13+weather.velocity*0.015+max(0,eye.y)/2400
    let levels:[Float]=[breeze,weather.wet*0.67,0.82,0.65,min(1,Float(events)/280),
                        min(0.74,0.32+Float(nearby)*0.035),0.79,0.79,0.95]
    for i in players.indices {
      guard let spot=locations[i] else{players[i].volume=0;continue}
      let dir=spot-eye
      players[i].position=AVAudio3DPoint(x:dot(dir,cam.right),y:dir.y,z:-dot(dir,cam.forward))
      players[i].volume=clamp(gain*levels[i],0,1)
    }
  }
  func renderPeak()throws->Float{
    guard offline,let buffer=AVAudioPCMBuffer(pcmFormat:engine.manualRenderingFormat,frameCapacity:4096) else{throw Violation("audioError")}
    var peak:Float=0
    for _ in 0..<12 {
      let status=try engine.renderOffline(4096,to:buffer)
      if status == .success,let p=buffer.floatChannelData?[0] {
        for i in 0..<Int(buffer.frameLength){peak=max(peak,abs(p[i]))}
      }
    }
    return peak
  }
}
