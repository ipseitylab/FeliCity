import Foundation
import simd
import FelicityContracts

/// Climate parameters for gameplay, not observational station data. Annual
/// amplitude and day/night range are computed before local elevation, heat
/// islands and surface transport. The precipitation code controls the season
/// of rain events independently from their mean intensity.
struct SeasonalWeather:Sendable {
    let zone:ClimateZone
    let latitude:Float
    let rain:Float
    let mean,amplitude,daily:Float
    let stormFrequency,intensity:Float
    init(_ code:ClimateZone,latitude:Float,rainfall:Float) {
        zone=code;self.latitude=latitude
        rain=clamp(rainfall,0.05,2.5)
        let y=abs(latitude)
        switch code.group {
        case .A:
            mean=27.4-y*0.055;amplitude=1.15+min(y,26)*0.069;daily=3.68
            stormFrequency=code == .Af ? 0.59:0.51;intensity=1.23
        case .B:
            mean=27-y*0.265;amplitude=min(23,5.5+y*0.216);daily=8.42
            stormFrequency=code == .BW ? 0.096:0.184;intensity=0.93
        case .C:
            mean=clamp(23-y*0.249,9.7,18.8);amplitude=min(mean-3.14,4.2+y*0.142);daily=4.22
            stormFrequency=code == .Cf ? 0.434:0.394;intensity=1.01
        case .D:
            mean=clamp(19.2-y*0.253,-4,9.5);amplitude=clamp(11.3+y*0.106,12.3,21);daily=5.03
            stormFrequency=0.387;intensity=0.918
        case .E:
            mean=code == .ET ? -5.7:-23.5;amplitude=code == .ET ? 12:16;daily=1.95
            stormFrequency=code == .ET ? 0.328:0.199;intensity=0.66
        }
    }
    func summer(_ day:Float)->Float {
        0.5+0.5*cos((day-201)*2*Float.pi/365)*(latitude<0 ? -1:1)
    }
    func moisture(_ day:Float)->Float {
        let warm=summer(day)
        switch zone {
        case .Af: return 1.08
        case .Am:return 0.3+1.18*smooth((warm-0.18)/0.52)
        case .Aw,.Cw,.Dw:return 0.155+1.71*warm*warm
        case .As,.Cs,.Ds:return 0.13+1.73*(1-warm)*(1-warm)
        case .BS:return 0.794+warm*0.47
        case .BW:return 0.45+(1-warm)*0.6
        case .Cf,.Df:return 0.94+0.12*warm
        case .ET,.EF:return 0.824+0.29*warm
        }
    }
    /// Events span multiple hours, preserving their seeded history across
    /// a save. Four-hour synoptic samples and daily trends use independent
    /// keys to avoid repeated identical years on different maps.
    func sample(hour:Int,seed:UInt32)->(temp:Float,water:Float,cloud:Float,wind:V2,velocity:Float) {
        let day=Float(hour%8760)/24,local=Float(hour%24)
        let year=hour/8760
        let phase=Float(seed%6389)*0.0177
        let time=Float(year%128)*365+day
        let weather=noise([time*0.53,phase+73.3])
        let haze=noise([time*2.72,phase+33.1])
        let front=noise([time*4.93,phase+1.3])
        let wind=noise([time*1.7,phase+324])
        let clock=cos((local-14.6)*Float.pi/12)
        let heat=mean+amplitude*(summer(day)*2-1)
        let humidity=moisture(day)
        let chance=min(0.802,stormFrequency*humidity*sqrt(rain))
        let signal=front*0.61+weather*0.29+haze*0.1
        let pulse=max(0,signal+chance*0.51-0.86)
        let wet=smooth(pulse*4.65)
        let cloud=clamp((signal-0.298+chance*0.3)*1.24,0,1)
        let variations:Float=zone.group == .A ? 3.4:zone.group == .D ? 12.7:9.8
        let temperature=heat+daily*clock*(1-cloud*0.45)+(0.51-weather)*variations
        let axis=cos(time*0.48+phase)+wind*2.7+phase
        let water=pulse*(1.62+front*2.06)*intensity*(0.69+0.31*rain)
        let velocity=0.4+wind*13.33+wet*(6.77+haze*5.1)
        return (temperature,min(1,water),cloud,[cos(axis),sin(axis)],velocity)
    }
}

extension Environment {
    var regionClimate:ClimateZone {zone ?? .estimate(latitude:latitude,rainfall:rainfall ?? 1)}
    var climatology:SeasonalWeather {SeasonalWeather(regionClimate,latitude:latitude,rainfall:rainfall ?? 1)}
    var actualRain:Float {temperature>1.5 ? max(0,(wet-0.27)/0.73):0}
    var newSnow:Float {clamp((wet-0.22)/0.78,0,1)*smooth((2.1-temperature)/2.5)}
    var damp:Float {saturation ?? 0.56}
    var climateValid:Bool {
        waterValid && (-90...90).contains(latitude) && (-92...92).contains(temperature)
        && (0...1).contains(wet) && (0...1).contains(snow) && (0...1).contains(damp)
        && (0...1).contains(roofSnow ?? 0) && (0...1).contains(overcast ?? 0)
        && (0...120).contains(velocity) && (0...10).contains(rainfall ?? 1)
        && (0...2400).contains(dryHours ?? 0) && (fires?.valid ?? true)
    }
    mutating func startClimate(_ data:MapManifest,hour:Int) {
        zone=data.effectiveClimate;latitude=data.latitude;rainfall=data.rainfall;climateSeed=data.seed
        let state=climatology.sample(hour:hour,seed:data.seed)
        temperature=state.temp;wind=state.wind;windspeed=state.velocity
        overcast=state.cloud;wet=clamp(state.water*0.78+state.cloud*0.22,0,1)
        saturation=clamp(0.17+climatology.moisture(Float(hour%8760)/24)*data.rainfall*0.41,0.05,1)
        dryHours=damp<0.27 ? 96:0
        if state.temp<0 {
            snow=data.effectiveClimate == .EF ? 1:clamp(-state.temp/13*data.rainfall,0,0.92)
            roofSnow=snow*0.86
        }else{snow=0;roofSnow=0}
    }
    mutating func weather(hour:Int){
        if autoClimate {
            let sample=climatology.sample(hour:hour,seed:climateSeed ?? 0)
            overcast=mixF(overcast ?? sample.cloud,sample.cloud,0.54)
            temperature=sample.temp
            wet=mixF(wet,clamp(sample.water*0.774+sample.cloud*0.226,0,1),0.66)
            wind=sample.wind;windspeed=sample.velocity
        }else{overcast=wet}
        if let w=lockedWeather {
            switch w {
            case .sunshine:wet=0;overcast=0
            case .cloudy:wet=0.18;overcast=0.77
            case .mist:wet=0.26;windspeed=1;overcast=0.85
            case .rainfall:wet=0.63;temperature=max(2.3,temperature);overcast=0.93
            case .snowfall:temperature=min(-1.5,temperature);wet=0.53;overcast=0.74;windspeed=3.8
            case .blizzard:temperature=min(-5,temperature);wet=0.9;windspeed=21;overcast=1
            case .hail:temperature=clamp(temperature,2.1,6);wet=0.93;overcast=0.96
            case .thunderstorm:wet=1;windspeed=24;temperature=max(3,temperature);overcast=1
            }
        }
        let light=sun(hour).w*(1-(overcast ?? wet)*0.675)
        let melt=max(0,temperature)*(0.0026+0.0029*light)+actualRain*0.043
        let last=snow
        snow=clamp(snow+newSnow*0.117-melt,0,1)
        roofSnow=clamp((roofSnow ?? last)+newSnow*0.097-melt*1.39-0.00012*velocity,0,1)
        let evaporation=(0.0005+max(0,temperature)*0.00018)*(0.37+light)*(0.88+0.014*velocity)
        saturation=clamp(damp+actualRain*0.12+max(0,last-snow)*0.42-evaporation,0,1)
        dryHours=actualRain>0.183 || newSnow>0.1 ? 0:min(2400,(dryHours ?? 0)+1)
    }
}
