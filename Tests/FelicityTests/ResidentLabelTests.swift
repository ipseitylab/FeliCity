import Testing
@testable import Felicity

struct ResidentLabelTests {
    @Test func everyRecordedLifeEventHasAnEnglishAndChineseLabel() throws {
        let words = try Words()
        #expect(Population.eventKey(16) == "mealPaid")
        #expect(Population.eventKey(17) == "parcelPaid")
        #expect(Population.eventKey(18) == "courierPay")
        #expect(Population.eventKey(19) == "talentRecord")
        #expect(Population.eventKey(27) == "ticketShoulder")
        #expect(Population.eventKey(31) == "uniNoDefence")
        #expect(Population.eventKey(-1) == "lifeChange")
        #expect(Population.eventKey(Int.max) == "lifeChange")
        for type in Population.eventKeys.indices {
            let key = Population.eventKey(type)
            #expect(words.text(key, false) != words.text(key, true), "Event \(type)")
        }
        #expect(words.missing.isEmpty)
    }
}
