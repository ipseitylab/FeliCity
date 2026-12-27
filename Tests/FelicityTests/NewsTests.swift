import Testing
import Foundation
@testable import Felicity

struct NewsTests {
    @Test func urgentPostsAreGroupedAndCleared() throws {
        var city = try City.alder()
        let residents = city.town.lots.indices.filter { city.town.lots[$0].residents > 0 }
        for i in residents { city.town.lots[i].delivery = Availability(electric: 1, water: 1) }
        let homes = Array(residents.prefix(2))
        for i in homes { city.town.lots[i].delivery?.electric = 0 }
        city.town.hour = 13
        city.publishNews()
        let post = try #require(city.town.bulletins?.active.first { $0.topic == .supplyPower })
        let total = homes.reduce(0) { $0 + city.town.lots[$1].residents }
        #expect(post.value == Int64(total) && post.point != nil)
        let speaker = try #require(post.resident)
        let row = try #require(city.people.find(speaker))
        #expect(city.people[row].home == post.building)
        city.town.hour += 1
        city.publishNews()
        #expect(city.town.bulletins?.posts.filter { $0.topic == .supplyPower }.count == 1)
        for i in homes { city.town.lots[i].delivery?.electric = 1 }
        city.town.hour += 1
        city.publishNews()
        let report = try #require(city.town.bulletins)
        #expect(report.active.allSatisfy { $0.topic != .supplyPower })
        #expect(report.posts.first { $0.topic == .supplyPower }?.resolved == true)
        #expect(report.valid)
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: path) }
        try WorldFile.write(city, to: path)
        let reopened = try WorldFile.read(path)
        #expect(reopened.town.bulletins == report)
    }

    @Test func newsHistoryIsBoundedAndLocalized() throws {
        var board = CityBulletins()
        for h in 0..<2400 {
            board.record([CityPost(hour: h, topic: .publicOpening)], hour: h)
        }
        #expect(board.posts.count == CityBulletins.limit && board.posts.first?.hour == 2399)
        #expect(board.valid)
        board.posts.append(CityPost(hour: 2400, topic: .publicShow))
        #expect(!board.valid)
        let labels = try Words()
        for topic in CityTopic.allCases {
            let chinese = labels.text(topic.label, true)
            let english = labels.text(topic.label, false)
            #expect(!chinese.isEmpty && chinese != english)
        }
        #expect(labels.missing.isEmpty)
    }
}
