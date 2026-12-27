import Testing
import FelicityContracts

struct LocalizedTitleTests {
    @Test func regionAndScriptBeforeGenericChinese() {
        let choices = ["en": "Coast", "zh": "港湾", "zh_HANS": "海岸", "zh-Hant": "海濱", "en-GB": "Seafront"]
        func label(_ locale: String) -> String? { LanguagePack.localizedName(choices, locale: locale) }
        #expect(label("zh_TW") == "海濱")
        #expect(label("ZH-HK-u-ca-gregory") == "海濱")
        #expect(label("zh_MO@calendar=chinese") == "海濱")
        #expect(label("zh_CN.UTF-8") == "海岸")
        #expect(label("zh_SG") == "海岸")
        #expect(label("zh_Hans_HK") == "海岸")
        #expect(label("zh-Hant-CN") == "海濱")
        #expect(label("zh") == "港湾")
        #expect(label("en_GB") == "Seafront")
        #expect(label("en_NZ") == "Coast")
        #expect(label("fr-FR") == "Coast")
    }

    @Test func regionOnlyCreatorLabelsRemainUsable() {
        let names = ["en": "Island", "zh-CN": "海岛", "zh_TW": "海島"]
        #expect(LanguagePack.localizedName(names, locale: "zh-Hans-CN") == "海岛")
        #expect(LanguagePack.localizedName(names, locale: "zh_Hant_TW") == "海島")
        #expect(LanguagePack.localizedName(["zh-Hans": "港口", "en": "Port"], locale: "zh_TW") == "港口")
    }
}
