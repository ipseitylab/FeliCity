import Foundation
import Testing
@testable import FelicityContracts

@Suite struct MessageTests {
  @Test func typedMessages() throws {
    let english = try Spec.read("en", as: LanguagePack.self)
    let chinese = try Spec.read("zh-Hans", as: LanguagePack.self)
    let catalog = try Catalog(english: english, base: chinese)
    #expect(try catalog.format("city.population", ["count": .integer(0)]) == "暂无居民")
    #expect(try catalog.format("city.population", ["count": .integer(1200)]) == "1,200 位居民")
    #expect(try catalog.format("city.advisor.ready", ["role": .select("engineer")]) == "工程师已就绪。")
    #expect(try catalog.format("city.fiscal.projected", ["net": .money(129_765)]) == "预计每日收支净额 ₣ 1,297.65")
    #expect(try catalog.format("city.save.recovered", ["city": .text("{not an argument}")]) == "已恢复{not an argument}的上一份存档。")
    #expect(throws: Violation.self) { try catalog.format("city.population", ["count": .text("1")]) }
    #expect(throws: Violation.self) { try catalog.format("city.population") }
    #expect(throws: Violation.self) { try catalog.format("city.missing") }
  }

  @Test func grammar() throws {
    let pattern = "{gender, select, female {{n, plural, offset:1 =1 {Just her} one {Her and one friend} other {Her and # friends}}} other {{n, selectordinal, one {#st} two {#nd} few {#rd} other {#th}}}}"
    let message = try CompiledMessage(.init(pattern: pattern, args: ["gender": .select, "n": .integer]), locale: "en")
    #expect(try message.format(["gender": .select("female"), "n": .integer(1)]) == "Just her")
    #expect(try message.format(["gender": .select("female"), "n": .integer(2)]) == "Her and one friend")
    #expect(try message.format(["gender": .select("female"), "n": .integer(5)]) == "Her and 4 friends")
    #expect(try message.format(["gender": .select("other"), "n": .integer(23)]) == "23rd")
    let russian = try CompiledMessage(.init(pattern: "{n,plural,one {житель} few {жителя} other {жителей}}",args:["n":.integer]), locale:"ru")
    #expect(try russian.format(["n": .integer(22)]) == "жителя")
    let probe = try CompiledMessage(.init(pattern:"'{n}' isn't '' { n , number, :: currency/USD} · {n,number,integer}",args:["n":.decimal]),locale:"en-US")
    #expect(try probe.format(["n": .decimal(12.45)]) == "{n} isn't ' $12.45 · 12")
    let choice = try CompiledMessage(.init(pattern: "{n,choice,0#zero|1#one|1<many}",args:["n":.integer]), locale:"en")
    #expect(try choice.format(["n": .integer(7)]) == "many")
    let measurement = try CompiledMessage(.init(pattern:"{m}",args:["m":.length]), locale:"en-US")
    #expect(try measurement.format(["m": .length(1)]).contains("ft"))
    #expect(try measurement.format(["m": .length(1)], imperial:false).contains("m"))
    let stamp = try CompiledMessage(.init(pattern:"{stamp,date,yyyy} {stamp,time,short}",args:["stamp":.date]), locale:"en-US")
    #expect(try stamp.format(["stamp": .date(Date(timeIntervalSince1970: 86400))]).hasPrefix("1970"))
  }

  @Test func rejectsMalformedContent() throws {
    let invalid = [
      "{n,plural, one {one}}", "{n,plural,other {#}", "{n} {unknown}", "{n, select, other {bad}}",
      "{n, number,:: not-a-skeleton}", "'{n}'", "{n, plural, one {{n, date}} other {#}}", "{n,number, {7}}",
    ]
    for pattern in invalid {
      #expect(throws: Violation.self) {
        try CompiledMessage(.init(pattern: pattern, args: ["n":.integer]), locale: "en")
      }
    }
    #expect(throws: Violation.self) { try CompiledMessage(.init(pattern:"ok",args:[:]),locale:"not a tag") }
    let deep = String(repeating:"{n,plural,other {",count:80) + "#" + String(repeating:"}}",count:80)
    #expect(throws: Violation.self) { try CompiledMessage(.init(pattern:deep,args:["n":.integer]),locale:"en") }
  }

  @Test func namespaceOwnership() throws {
    let english = try Spec.read("en", as: LanguagePack.self)
    var registry = LanguageRegistry()
    try registry.register(english: english)
    #expect(throws: Violation.self) { try registry.register(english: english) }
    let bad = Data(#"{"version":1,"id":"example.bad","locale":"fr","direction":"ltr","namespace":"city","messages":{"city.population":{"args":{"count":"integer"},"pattern":"{count,plural,one {a}}"}}}"#.utf8)
    #expect(throws: Violation.self) { try registry.install(bad, namespace:"city") }
    #expect(try registry.format("city.population", ["count":.integer(1)]) == "1 resident")
    #expect(throws: Violation.self) { try registry.format("world.population", ["count":.integer(1)]) }
  }
}
