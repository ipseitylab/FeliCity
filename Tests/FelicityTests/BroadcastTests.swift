import Testing
@testable import Felicity

struct BroadcastTests {
    @Test func emergencyPriorityAndLanguage()throws {
        let words=try Words()
        var town=Town()
        func say(_ channel:RadioChannel,_ chinese:Bool=false,_ alerts:Bool=true)->Bulletin?{
            Bulletin.make(town,channel:channel,alerts:alerts,words:words,chinese:chinese)
        }
        #expect(say(.quietRadio)==nil)
        let original=say(.civicRadio)
        town.population=165
        #expect(say(.civicRadio) != original)
        for language in [true,false] {
            for channel in RadioChannel.allCases where channel != .quietRadio {
                let item=try #require(say(channel,language))
                #expect(!item.urgent && !item.transcript.contains("{") && !item.transcript.contains("[world."))
            }
        }
        town.market.alert=Emergency(event:.tsunami,point:[35,85],reach:150,until:42,impactHour:town.hour+1)
        let warning=try #require(say(.quietRadio))
        #expect(warning.urgent && warning.transcript.contains("one hour"))
        #expect(say(.roadRadio)==warning)
        #expect(say(.roadRadio,false,false)?.urgent==false)
        #expect(say(.quietRadio,true,false)==nil)
        town.hour+=1
        let struck=try #require(say(.climateRadio,true))
        #expect(struck.transcript.contains("海啸") && struck.transcript.contains("疏散"))
        #expect(struck.urgent && struck.language=="zh-Hans")
        town.market.alert=nil
        town.market.festival=town.hour+4
        town.market.performance=TicketOffice(kind:.stadiumGame,venue:1,capacity:420,price:30)
        #expect(say(.eventsRadio)?.transcript.contains("420")==true)
        #expect(words.missing.isEmpty)
    }
}
