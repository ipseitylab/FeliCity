import Testing
import simd
import Foundation
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct ClimateTests {
    struct Year {
        var wet=0,snow=0,deep=0
        var water:Float=0,winter:Float=0,summer:Float=0
        var minT:Float=100,maxT:Float = -100
    }
    func sample(_ zone:ClimateZone,_ latitude:Float=31,rain:Float=1) ->Year {
        var w=Environment(),record=Year()
        let map=MapManifest("test",names:["en":"Test"],form:.valley,seed:3046,latitude:latitude,rainfall:rain,climate:zone)
        w.startClimate(map,hour:0)
        for hour in 0..<8760 {
            w.weather(hour:hour)
            let precip=w.actualRain+w.newSnow
            if precip>0.07 {record.wet+=1}
            if w.newSnow>0.01 {record.snow+=1}
            if w.snow>=0.6 {record.deep+=1}
            record.water+=precip
            if hour/24<78 || hour/24>320 {record.winter+=precip}
            if (135..<258).contains(hour/24) {record.summer+=precip}
            record.minT=min(w.temperature,record.minT)
            record.maxT=max(w.temperature,record.maxT)
        }
        print("Year \(zone.rawValue) latitude \(latitude) wet \(record.wet) snow \(record.snow) ground \(record.deep) total \(record.water) Jan \(record.winter) Jul \(record.summer) °C \(record.minT)..\(record.maxT)")
        return record
    }
    @Test func climatesDifferAndInvertAcrossEquator() throws {
        let wet=sample(.Af,8),dry=sample(.BW,8)
        #expect(wet.water>dry.water*5 && wet.wet>800 && dry.wet<300)
        #expect(wet.snow==0)
        let monsoon=sample(.Am,17),savanna=sample(.Aw,12),steppe=sample(.BS,31)
        #expect(monsoon.summer>monsoon.winter*4 && savanna.summer>savanna.winter*5)
        #expect(steppe.water>dry.water)
        let cool=sample(.Cf,43)
        let north=sample(.Cs,33),south=sample(.Cs,-33),east=sample(.Cw,32)
        #expect(north.winter>north.summer*3 && south.summer>south.winter*3)
        #expect(east.summer>east.winter*3 && cool.summer>10 && cool.winter>10)
        let cold=sample(.Df,56),tundra=sample(.ET,68),cap=sample(.EF,74)
        #expect(cold.snow>32 && cold.deep>96 && cold.maxT>14)
        #expect(cap.deep>tundra.deep && tundra.deep>cold.deep && cap.maxT<1)
    }
    @Test func climateChoicesRestoreTheMapAndRespectItsHemisphere()throws {
        let maps=try MapCatalogue.bundled()
        #expect(ClimateZone.allCases.count==14)
        for source in maps {
            for zone in ClimateZone.allCases {
                let choice=source.profile(for:zone)
                #expect(choice.latitude.sign==source.latitude.sign && abs(choice.latitude)<=75)
                #expect(choice.rain>0 && choice.rain<=2)
                if zone != source.effectiveClimate {
                    #expect(choice.latitude != source.latitude || choice.rain != source.rainfall)
                }
            }
            for zone in maps {
                let selected=source.profile(for:zone.climate)
                #expect(abs(selected.latitude)==abs(zone.latitude))
                #expect(selected.latitude.sign==source.latitude.sign)
                #expect(selected.rain==zone.rainfall)
            }
            let automatic=source.profile(for:nil)
            #expect(automatic.latitude==source.latitude && automatic.rain==source.rainfall)
        }
    }
    @Test func importedSheetAndFrozenWeatherRoundTrip()throws {
        let data=try MapCatalogue.bundled()
        #expect(Set(data.map(\.effectiveClimate)).count==data.count)
        #expect(Set(data.map{$0.effectiveClimate.group})==Set(ClimateZone.Group.allCases))
        let arctic=try #require(data.first{$0.effectiveClimate == .ET})
        var c=try CityGenerator.layout(MapProject(arctic)).city
        #expect(c.town.environment.regionClimate == .ET)

        #expect(c.land.h(arctic.start)>0 && c.land.territory.allows(arctic.start))
        let doc=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:doc)}
        c.town.environment.lockedWeather = .blizzard
        c.town.environment.weather(hour:13)
        try WorldFile.write(c,to:doc)
        var loaded=try WorldFile.read(doc)
        #expect(loaded.town.environment==c.town.environment)
        loaded.town.environment.lockedWeather=nil
        c.town.environment.lockedWeather=nil
        for i in 14..<211 {c.town.environment.weather(hour:i);loaded.town.environment.weather(hour:i)}
        #expect(loaded.town.environment==c.town.environment)
        var map=arctic
        map.climate=nil
        let legacy=try MapManifest.decode(map.json())
        #expect(legacy.climate==nil && legacy.effectiveClimate == .ET)
        for code in ClimateZone.allCases {
            map.climate=code
            #expect(try MapManifest.decode(map.json()).climate==code)
        }
    }
    @Test func snowAndThawHaveIndependentRoofs() {
        var w=Environment()
        w.lockedWeather = .snowfall
        for i in 0..<15 {w.weather(hour:i)}
        let original=w.snow
        #expect(original>0.31 && w.roofSnow!>0.21)
        w.autoClimate=false;w.temperature=11;w.lockedWeather = .sunshine
        w.weather(hour:25)
        #expect(w.snow<original && w.roofSnow!<w.snow)
        for i in 26..<67 {w.weather(hour:i)}
        #expect(w.snow==0 && w.roofSnow==0)
    }
}
