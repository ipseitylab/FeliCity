import Foundation
import simd
import FelicityContracts

// 32-byte wire records, native little-endian on all supported Macs. No object references.
typealias Resident=SIMD8<Int32>
extension SIMD8 where Scalar==Int32 {
  var years:Int {Int(self[3])/365}
  var home:Int {Int(self[1])}
  var employer:Int {Int(self[2])}
  var number:Int {Int(self[0])}
  var savings:Int64 {Int64(self[4])}
  var degree:Int {Int(self[5])}
  var fitness:Int {Int(self[6])}
}
struct Census:Codable,Sendable,Equatable {
  var serial=0,arrivals=0,births=0,deaths=0,departures=0
  var settlement:Accounts?
  var net:Int {arrivals+births-deaths-departures}
  var dates=0
  var skilled=0,sick=0
  mutating func newPerson(_ home:Int,baby:Bool=false)->Resident {
    serial+=1
    let days=baby ? 0:Int(hashF(serial)*29000)
    let level=min(max(0,days/365-6)/4,Int(hashF(serial*11)*5))
    if baby {births+=1}else{arrivals+=1}
    return Resident(Int32(serial),Int32(home),0,Int32(days),250000,Int32(level),95,0)
  }
  mutating func age(_ p:inout Resident,day:Int,air:Float,care:Float,school:Float,levy:Int)->Bool{
    p[3]+=1
    let n=p.number,draw=hashF(n &* 7919 &+ day &* 1117)
    let stress=max(0,air-0.25)+Float(max(0,p.years-72))*0.03
    let change=draw<0.02+stress*0.24 ? -2:(draw>0.98-care*0.42 ? 1:0)
    p[6]=clamp(p[6]+Int32(change),0,100)
    if p.years>=6 && p.years<27 && p.degree<min(4,(p.years-2)/4) && draw<school*0.0018 {p[5]+=1}
    let pay:Int64=p.employer>0 ? Int64(9400+p.degree*1800):p.years>65 ? 6900:2600
    let price:Int64=p.years<18 ? 2000:5800
    p[4]=Int32(clamping:p.savings+pay-pay*Int64(levy)/100-price)
    p[7]=Int32(day)
    let risk=0.000003+pow(Float(max(0,p.years-52))/49,5)*0.002+(p.fitness<20 ? 0.0009:0)
    if hashF(n &* 3571 &+ day &* 73)<risk || p.years>112 {deaths+=1;return false}
    return true
  }
}
struct Environment:Codable,Sendable,Equatable {
  var fires:Fireground?
  var zone:ClimateZone?
  var saturation,roofSnow,overcast:Float?
  var dryHours:Int?
  var rainfall:Float?
  var climateSeed:UInt32?
  var recharge:Float?
  var catchment:Float?
  var fields:EcoField?
  var windspeed:Float?
  var lockedWeather:WeatherKind?
  var temperature:Float=18,wet:Float=0,snow:Float=0
  var wind=V2(1,0)
  var air=Array(repeating:Float.zero,count:32*32)
  var basins:Aquifers?
  var aquifer:Double=400_000,sewage:Double=0,recycled:Double=0,waste:Double=0
  var heating:Float=0,bandwidth:Float=0,hv:Float=0,lv:Float=0
  var autoClimate=true
  var solarClock=false
  var latitude:Float = -31
  func sun(_ hour:Int,fraction:Float=0)->V4 {
    let lat=latitude*Float.pi/180
    let day=Float((hour/24)%365)+(Float(hour%24)+fraction)/24
    let dec=0.409*sin((day-80)*(2*Float.pi/365))
    let turn=(Float(hour%24-12)+fraction)*Float.pi/12
    let mu=cos(lat)*cos(dec)*cos(turn)+sin(lat)*sin(dec)
    let axis=V3(-sin(turn)*cos(dec),max(0.15,mu),-sin(dec)*cos(lat)+cos(dec)*sin(lat)*cos(turn))
    return V4(normalize(axis),smooth((mu+0.17)/0.43))
  }
  static func key(_ p:V2)->Int {clamp(Int((p.x+1024)/64),0,31)+clamp(Int((p.y+1024)/64),0,31)*32}
  func at(_ p:V2)->Float {fields?.at(p)?.pollution.x ?? (RegionalGrid.inCore(p) ? air[Self.key(p)]:0)}
  mutating func advance(hour:Int,lots:[Lot],population:Int,demand:Float) {
    weather(hour:hour)
    heating=0
    for l in lots where l.active && l.born+3<=hour {
      let level=Double(l.level)
      switch l.kind {
      case .heating:heating+=Float(level)*3000
      default:break
      }
    }

  }
}
