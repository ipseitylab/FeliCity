import Foundation
import MetalKit
import simd
import FelicityContracts

@MainActor enum ClimateInspection {
    static func run(_ device:MTLDevice,args:[String]) throws {
        let lens=try FieldCamera(device,args)
        var c=try GalleryVerification.sample()
        let w=try BuiltWorld(c)
        c.town.environment.solarClock=false
        let street=Camera(focus:[-346,12,-57],yaw:-0.662,pitch:0.232,range:84)
        let survey=Camera(focus:[-298,17,-101],yaw:-0.41,pitch:0.46,range:248)
        let approach=Camera(focus:[-358,12,-49],yaw:-0.14,pitch:0.162,range:49)
        let stages:[(String,ClimateZone,Int,WeatherKind,Int,Float)]=[
            ("spring",.Df,132,.sunshine,6,0.79),("rain",.Am,188,.thunderstorm,5,1),
            ("drought",.BW,216,.sunshine,72,0.02),("autumn",.Df,264,.sunshine,7,0.51),
            ("flurries",.Df,345,.snowfall,12,0.41),("blizzard",.Df,350,.blizzard,20,0.41),
            ("winter",.Df,17,.sunshine,7,0.37),("thaw",.Df,106,.sunshine,3,0.44)]
        for (stage,zone,day,mode,hours,damp) in stages {
            var env=Environment()
            env.latitude=zone == .Am ? 11:53
            env.zone=zone;env.climateSeed=1193;env.lockedWeather=mode;env.saturation=damp
            env.snow=stage=="winter" ? 0.97:stage=="thaw" ? 0.48:0
            env.roofSnow=env.snow
            c.town.hour=day*24+13
            for h in (c.town.hour-hours)..<c.town.hour {env.weather(hour:h)}
            c.town.environment=env
            print(stage,zone.rawValue,"°C",env.temperature,"roof",env.roofSnow ?? 0,"snow",env.snow,"new",env.newSnow)
            try lens.take(stage,c,w,street)
            try lens.take("city-"+stage,c,w,survey)
            try lens.take("road-"+stage,c,w,approach)
        }
    }
}
